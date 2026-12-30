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
import '../widgets/palette_context_menu.dart';
import '../widgets/reader_top_panel.dart';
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
  String? _pendingLoadKey;
  final ReaderLayoutEngine _layoutEngine = const ReaderLayoutEngine();

  final GlobalKey<ReaderTopPanelState> _topPanelKey = GlobalKey();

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

  void _triggerLoad(PageRenderConfig config, ReaderViewModel readerVm) {
    final translationId = readerVm.currentTranslationId;
    if (translationId == null) return;

    final loadKey =
        '$translationId/${readerVm.currentBookId}-${config.cacheKey}';
    final renderKey = '$translationId/${config.cacheKey}';
    if (_pendingLoadKey == loadKey) return;
    if (readerVm.isLoading) return;
    if (readerVm.loadedKey == loadKey &&
        readerVm.renderedKey == renderKey &&
        readerVm.book != null) {
      return;
    }
    _pendingLoadKey = loadKey;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _runLoad(config, loadKey),
    );
  }

  /// Brings up everything that depends on the current translation, in the order
  /// the screen needs it.
  Future<void> _runLoad(PageRenderConfig config, String loadKey) async {
    try {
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
    } finally {
      if (_pendingLoadKey == loadKey) _pendingLoadKey = null;
    }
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
                  PaletteContextMenu(
                    center: 0,
                    actions: [
                      [
                        PaletteAction(
                          icon: Icons.search,
                          label: 'Search',
                          disabledWhen: () => !searchVm.isModelReady,
                          onSelected: () =>
                              _topPanelKey.currentState?.openSearch(),
                        ),
                      ],
                      [
                        PaletteAction(
                          icon: Icons.settings,
                          label: 'Settings',
                          onSelected: () => context.goToSettings(),
                        ),
                      ],
                    ],
                    child: _buildReaderContent(readerVm, searchVm),
                  ),
                  if (readerVm.backgroundStatus != null)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: _BackgroundStatusTag(
                        label: readerVm.backgroundStatus!,
                        progress: readerVm.backgroundProgress,
                      ),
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

        if (!readerVm.hasSession) {
          return ErrorWidget(
            text: 'No session found',
            action: ElevatedButton(
              onPressed: context.goToTranslation,
              child: const Text('Go to translation'),
            ),
          );
        }

        _triggerLoad(layout.renderConfig, readerVm);

        if (readerVm.error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                readerVm.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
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
            initialPage: _controllerPageFor(
              layout.mode,
              readerVm.currentPageIndex,
            ),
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

        return _buildPages(layout, book, readerVm);
      },
    );
  }

  ReaderLayout _layoutFor(BuildContext context, Size contentSize) {
    final media = MediaQuery.of(context);
    return _layoutEngine.choose(
      viewport: ReaderViewport(
        displaySize: media.size,
        contentSize: contentSize,
        safePadding: media.viewPadding,
        followsOrientation:
            defaultTargetPlatform == TargetPlatform.android ||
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
    final child = layout.mode == ReaderLayoutMode.twoPage
        ? TwoPageReader(
            pageViewKey: _pageViewKey,
            controller: _pageController,
            book: book,
            pageSize: layout.pageSize,
            pageScale: layout.scale,
            onPageChanged: readerVm.setPage,
          )
        : SinglePageReader(
            pageViewKey: _pageViewKey,
            controller: _pageController,
            book: book,
            pageSize: layout.pageSize,
            pageScale: layout.scale,
            onPageChanged: readerVm.setPage,
          );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: layout.imagePadding.dx,
        vertical: layout.imagePadding.dy,
      ),
      child: child,
    );
  }
}

class _BackgroundStatusTag extends StatelessWidget {
  final String label;
  final double? progress;

  const _BackgroundStatusTag({required this.label, this.progress});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = progress?.clamp(0.0, 1.0).toDouble();
    return IgnorePointer(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            if (value != null)
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: value,
                  child: Container(color: scheme.primary.withAlpha(31)),
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                border: Border.all(color: scheme.primary),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(label, style: TextStyle(color: scheme.primary)),
            ),
          ],
        ),
      ),
    );
  }
}

class ErrorWidget extends StatelessWidget {
  final String text;
  final Widget? action;

  const ErrorWidget({super.key, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.warning_amber_rounded, size: 48),
          const SizedBox(height: 12),
          Text(
            text,
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}
