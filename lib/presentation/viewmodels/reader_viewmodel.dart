import 'package:flutter/foundation.dart';
import 'package:sola/data/repositories/renderer_repository.dart';
import 'package:sola/data/repositories/session_repository.dart';
import 'package:sola/domain/rendering/page_render_config.dart';
import 'package:sola/domain/rendering/rendered_translation.dart';
import 'package:sola/domain/services/book_pages.dart';

class ReaderViewModel extends ChangeNotifier {
  final RendererRepository _rendererRepository;
  final SessionRepository _sessionRepository;

  BookPages? _book;
  int _currentPageIndex = 0;
  bool _isLoading = false;
  bool _isRendering = false;
  String? _backgroundStatus;
  double? _backgroundProgress;
  String? _currentCacheKey;
  PageRenderConfig? _lastConfig;
  String? _error;
  RenderedTranslation? _renderedTranslation;

  ReaderViewModel({
    required RendererRepository rendererRepository,
    required SessionRepository sessionRepository,
  }) : _rendererRepository = rendererRepository,
       _sessionRepository = sessionRepository;

  /// The open book, or null before the first load. Pages come off it one at a
  /// time; nothing here holds the whole book.
  BookPages? get book => _book;
  int get pageCount => _book?.pageCount ?? 0;
  int get currentPageIndex => _currentPageIndex;
  bool get isLoading => _isLoading;
  bool get isRendering => _isRendering;
  String? get backgroundStatus => _backgroundStatus;
  double? get backgroundProgress => _backgroundProgress;
  String? get error => _error;
  RenderedTranslation? get renderedTranslation => _renderedTranslation;
  String? get loadedKey => _currentCacheKey;
  String? get renderedKey => _renderedTranslation == null
      ? null
      : '${_renderedTranslation!.translationId}/${_renderedTranslation!.config.cacheKey}';
  String? get currentTranslationId =>
      _sessionRepository.currentSession.currentTranslationId;
  bool get hasSession {
    final session = _sessionRepository.currentSession;
    return session.currentTranslationId != null &&
        session.currentBookId != null;
  }

  String get currentBookId =>
      _sessionRepository.currentSession.currentBookId ?? 'GEN';

  Future<void> loadPages(PageRenderConfig config) async {
    _lastConfig = config;

    final translationId =
        _sessionRepository.currentSession.currentTranslationId;
    final bookId = _sessionRepository.currentSession.currentBookId;
    if (translationId == null || bookId == null) {
      debugPrint('[ReaderVM] No translation or book selected, skipping load');
      return;
    }

    final cacheKey = '$translationId/$bookId-${config.cacheKey}';
    if (cacheKey == _currentCacheKey) {
      debugPrint('[ReaderVM] Cache hit for $cacheKey, skipping load');
      return;
    }

    debugPrint(
      '[ReaderVM] Loading pages: translation=$translationId book=$bookId '
      'config=${config.cacheKey}',
    );
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final book = await _rendererRepository.openBook(
        translationId: translationId,
        bookId: bookId,
        config: config,
      );

      _currentCacheKey = cacheKey;
      final savedPage =
          _sessionRepository.currentSession.currentPageNumber ?? 0;
      _currentPageIndex = book.pageCount == 0
          ? 0
          : savedPage.clamp(0, book.pageCount - 1);
      // Only the page being opened and the two either side of it are read;
      // the rest of the book stays on disk until it is swiped to.
      book.warm(_currentPageIndex);
      _book = book;
      debugPrint(
        '[ReaderVM] Opened book of ${book.pageCount} pages, '
        'starting at page $_currentPageIndex',
      );
    } catch (e) {
      debugPrint('[ReaderVM] Error loading pages: $e');
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<RenderedTranslation?> loadAll(PageRenderConfig config) async {
    final translationId =
        _sessionRepository.currentSession.currentTranslationId;
    if (translationId == null) {
      debugPrint('[ReaderVM] No translation selected, skipping load');
      return null;
    }
    _isRendering = true;
    _backgroundStatus = 'Rendering';
    _backgroundProgress = 0;
    notifyListeners();
    try {
      final result = await _rendererRepository.renderAll(
        translationId: translationId,
        config: config,
        onProgress: (progress) {
          _backgroundProgress = progress;
          notifyListeners();
        },
      );
      _renderedTranslation = result;
      return result;
    } catch (e) {
      debugPrint('[ReaderVM] Error loading pages: $e');
      _error = e.toString();
      return null;
    } finally {
      _isRendering = false;
      _backgroundStatus = null;
      _backgroundProgress = null;
      notifyListeners();
    }
  }

  /// Points the reader at another translation, keeping the book open where the
  /// new translation has it.
  ///
  /// Only the session and the caches are touched here; the caller runs the load
  /// afterwards, since rendering a translation also feeds the scrubber and the
  /// search index.
  Future<void> prepareTranslationSwitch(String translationId) async {
    final books = await _rendererRepository.availableBooks(translationId);
    final bookId = books.contains(currentBookId)
        ? currentBookId
        : (books.isNotEmpty ? books.first : 'GEN');
    if (bookId != currentBookId) {
      debugPrint(
        '[ReaderVM] $currentBookId is not in $translationId, opening $bookId',
      );
    }

    await _sessionRepository.switchTranslation(translationId, bookId: bookId);

    // Drop the old book before closing it, so no page slot is still holding one
    // when its file handle goes.
    _currentCacheKey = null;
    _currentPageIndex = 0;
    _renderedTranslation = null;
    _book = null;
    _backgroundStatus = null;
    _backgroundProgress = null;
    _error = null;
    notifyListeners();

    // Whatever is still open belongs to the translation being left.
    await _rendererRepository.invalidateCache();
  }

  Future<void> setPage(int index) async {
    _currentPageIndex = index;
    _book?.prefetchAround(index);
    await _sessionRepository.setCurrentPage(index);
    notifyListeners();
  }

  Future<void> navigateTo(String bookId, int pageNumber) async {
    debugPrint('[ReaderVM] navigateTo: book=$bookId page=$pageNumber');
    final currentBookId = _sessionRepository.currentSession.currentBookId;

    await _sessionRepository.setCurrentBook(bookId);
    await _sessionRepository.setCurrentPage(pageNumber);

    if (bookId != currentBookId) {
      _currentCacheKey = null;
      final config = _lastConfig;
      if (config != null) await loadPages(config);
    } else {
      _currentPageIndex = pageCount == 0
          ? 0
          : pageNumber.clamp(0, pageCount - 1);
      // A jump lands somewhere the reader has not been: read the target and
      // its neighbours so the swipe away from it is ready too.
      _book?.warm(_currentPageIndex);
      notifyListeners();
    }
  }
}
