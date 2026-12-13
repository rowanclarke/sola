import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';

import '../../domain/layout/reader_layout.dart';
import '../../domain/layout/reader_layout_engine.dart';
import '../../domain/layout/reader_viewport.dart';
import '../../domain/rendering/page_render_config.dart';
import '../../domain/services/book_pages.dart';
import '../../app/app_routes.dart';
import '../viewmodels/reader_viewmodel.dart';
import '../viewmodels/search_viewmodel.dart';
import '../viewmodels/translations_viewmodel.dart';
import '../widgets/reader_top_panel.dart';
import '../widgets/scrubber_widget.dart';
import '../widgets/single_page_reader.dart';
import '../widgets/two_page_reader.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  PageController _pageController = PageController();
  BookPages? _lastBook;
  ReaderLayoutMode? _lastLayoutMode;
  Key _pageViewKey = UniqueKey();
  PageRenderConfig? _lastConfig;
  final ReaderLayoutEngine _layoutEngine = const ReaderLayoutEngine();

  final GlobalKey<ReaderTopPanelState> _topPanelKey = GlobalKey();

  // Swipe-down search gesture state (full-page)
  Offset? _startPosition;
  bool _isVerticalDrag = false;
  bool _hasDecidedDirection = false;
  double _dragOffset = 0;
  static const _directionThreshold = 10.0;
  static const _verticalBias = 1.3;

  @override
  void initState() {
    super.initState();
    // The switcher chip needs to know what is downloaded before it can offer
    // anything; nothing else on this screen waits for it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<TranslationsViewModel>().load();
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _triggerLoad(PageRenderConfig config) {
    if (_lastConfig?.cacheKey == config.cacheKey) return;
    _lastConfig = config;
    WidgetsBinding.instance.addPostFrameCallback((_) => _runLoad(config));
  }

  /// Brings up everything that depends on the current translation, in the order
  /// the screen needs it.
  Future<void> _runLoad(PageRenderConfig config) async {
    if (!mounted) return;
    final readerVm = context.read<ReaderViewModel>();
    // The book being read comes first: it is all the reader needs to paint.
    // Page counts for the rest of the translation are only wanted by the
    // scrubber, and search only afterwards, so both run behind the reader.
    await readerVm.loadPages(config);
    if (!mounted) return;
    final renderedTranslation = await readerVm.loadAll(config);
    if (!mounted || renderedTranslation == null) return;
    context.read<SearchViewModel>().initSearch(
      renderedTranslation: renderedTranslation,
    );
  }

  Future<void> _switchTranslation(String translationId) async {
    final config = _lastConfig;
    if (config == null) return;
    await context.read<ReaderViewModel>().prepareTranslationSwitch(
      translationId,
    );
    if (!mounted) return;
    // The chip reads the session, which has just moved under it.
    context.read<TranslationsViewModel>().refresh();
    await _runLoad(config);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Consumer2<ReaderViewModel, SearchViewModel>(
          builder: (context, readerVm, searchVm, _) {
            return GestureDetector(
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              behavior: HitTestBehavior.translucent,
              child: Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  // Base layer: reader content + scrubber below the panel
                  Column(
                    children: [
                      SizedBox(height: ReaderTopPanelState.panelHeight),
                      Expanded(
                        child: _buildReaderContent(readerVm, searchVm),
                      ),
                      ScrubberWidget(
                        currentGlobalPage: readerVm.currentGlobalPage,
                        bookData: readerVm.bookData,
                        onNavigate: (bookId, localPage) {
                          readerVm.navigateTo(bookId, localPage);
                        },
                      ),
                    ],
                  ),
                  // Top layer: panel paints last so pull-down overflow
                  // is visible above the reader content.
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: ReaderTopPanel(
                      key: _topPanelKey,
                      searchViewModel: searchVm,
                      onResultTap: (bookId, page) {
                        readerVm.navigateTo(bookId, page);
                      },
                      onSettingsTap: () => context.goToSettings(),
                      onTranslationSelected: _switchTranslation,
                      onManageTranslations: () =>
                          context.goToManageTranslations(),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildReaderContent(
    ReaderViewModel readerVm,
    SearchViewModel searchVm,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = _layoutFor(context, constraints.biggest);

        _triggerLoad(layout.renderConfig);

        if (readerVm.error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                readerVm.error!,
                style: const TextStyle(color: Colors.red),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        final book = readerVm.book;
        if (book == null || book.pageCount == 0) {
          // Only the book being read has to be laid out before anything shows;
          // the rest of the translation renders behind the reader.
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('Rendering'),
              ],
            ),
          );
        }

        if (readerVm.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }

        // Detect if a different book was opened
        if (!identical(book, _lastBook) || layout.mode != _lastLayoutMode) {
          _lastBook = book;
          _lastLayoutMode = layout.mode;
          _pageController.dispose();
          _pageController = PageController(
            initialPage: _controllerPageFor(layout.mode, readerVm.currentPageIndex),
          );
          _pageViewKey = UniqueKey();
        }

        // Handle same-book page jump (navigateTo or search result tap)
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_pageController.hasClients) return;
          final controllerPage = _controllerPageFor(
            layout.mode,
            readerVm.currentPageIndex,
          );
          if (_pageController.page?.round() != controllerPage) {
            _pageController.jumpToPage(controllerPage);
          }
        });

        // Listener wraps the PageView to detect full-page vertical drags
        return Listener(
          onPointerDown: (event) {
            _startPosition = event.position;
            _isVerticalDrag = false;
            _hasDecidedDirection = false;
            _dragOffset = 0;
          },
          onPointerMove: (event) {
            if (_startPosition == null) return;
            if (_hasDecidedDirection) {
              if (_isVerticalDrag) {
                _dragOffset += event.delta.dy;
                _topPanelKey.currentState?.handleDragUpdate(_dragOffset);
              }
              return;
            }
            final delta = event.position - _startPosition!;
            if (delta.distance < _directionThreshold) return;

            _hasDecidedDirection = true;
            _isVerticalDrag =
                (delta.dy.abs() * _verticalBias) > delta.dx.abs() &&
                    delta.dy > 0;
            if (_isVerticalDrag) {
              setState(() {});
            }
          },
          onPointerUp: (_) {
            if (_isVerticalDrag) {
              _topPanelKey.currentState?.handleDragEnd();
            }
            _startPosition = null;
            _isVerticalDrag = false;
            _hasDecidedDirection = false;
            _dragOffset = 0;
            setState(() {});
          },
          child: AbsorbPointer(
            absorbing: _isVerticalDrag,
            child: _buildPages(layout, book, readerVm),
          ),
        );
      },
    );
  }

  ReaderLayout _layoutFor(BuildContext context, Size contentSize) {
    final view = View.of(context);
    final media = MediaQuery.of(context);
    return _layoutEngine.choose(
      viewport: ReaderViewport(
        displaySize: view.display.size,
        contentSize: contentSize,
        safePadding: media.viewPadding,
        followsOrientation: defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS,
      ),
      currentMode: _lastLayoutMode,
    );
  }

  int _controllerPageFor(ReaderLayoutMode mode, int pageIndex) {
    return mode == ReaderLayoutMode.twoPage ? pageIndex ~/ 2 : pageIndex;
  }

  Widget _buildPages(
    ReaderLayout layout,
    BookPages book,
    ReaderViewModel readerVm,
  ) {
    const padding = EdgeInsets.zero;
    if (layout.mode == ReaderLayoutMode.twoPage) {
      return TwoPageReader(
        pageViewKey: _pageViewKey,
        controller: _pageController,
        book: book,
        pageSize: layout.pageSize,
        pageGap: ReaderLayoutEngine.pageGap,
        pagePadding: padding,
        onPageChanged: readerVm.setPage,
      );
    }
    return SinglePageReader(
      pageViewKey: _pageViewKey,
      controller: _pageController,
      book: book,
      pageSize: layout.pageSize,
      pagePadding: padding,
      onPageChanged: readerVm.setPage,
    );
  }
}
