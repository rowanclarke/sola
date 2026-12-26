import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sola/core/models/model_info.dart';
import 'package:sola/core/models/search_info.dart';
import 'package:sola/core/models/search_result.dart';
import 'package:sola/data/repositories/search_repository.dart';
import 'package:sola/data/repositories/session_repository.dart';
import 'package:sola/domain/rendering/rendered_translation.dart';

class SearchViewModel extends ChangeNotifier {
  final SearchRepository _searchRepository;
  final SessionRepository _sessionRepository;

  List<SearchResult> _results = [];
  String? _error;
  bool _isModelLoading = false;
  bool _isModelReady = false;
  String? _loadedTranslationId;
  String? _loadedRenderKey;

  // Debounced search state
  Timer? _debounceTimer;
  bool _isSearching = false;
  int _queryVersion = 0;
  int _loadVersion = 0;

  static const _debounceDuration = Duration(milliseconds: 400);

  /// How many rows the results panel shows.
  static const int maxResults = 5;

  SearchViewModel({
    required SearchRepository searchRepository,
    required SessionRepository sessionRepository,
  }) : _searchRepository = searchRepository,
       _sessionRepository = sessionRepository;

  List<SearchResult> get results => _results;
  String? get error => _error;
  bool get isModelLoading => _isModelLoading;
  bool get isModelReady => _isModelReady;
  bool get isSearching => _isSearching;

  void invalidate() {
    _debounceTimer?.cancel();
    _queryVersion++;
    _loadVersion++;
    _searchRepository.dispose();
    _results = [];
    _error = null;
    _isModelLoading = false;
    _isModelReady = false;
    _isSearching = false;
    _loadedTranslationId = null;
    _loadedRenderKey = null;
    notifyListeners();
  }

  Future<void> initSearch({
    required RenderedTranslation renderedTranslation,
  }) async {
    if (_isModelLoading) return;

    final currentTranslationId =
        _sessionRepository.currentSession.currentTranslationId;
    final renderKey = renderedTranslation.config.cacheKey;
    final loadVersion = _loadVersion;

    // Skip if already loaded for this exact rendered translation.
    if (_isModelReady &&
        _loadedTranslationId == currentTranslationId &&
        _loadedRenderKey == renderKey) {
      debugPrint(
        '[SearchVM] Search already loaded for $currentTranslationId/$renderKey',
      );
      return;
    }

    // Reset stale state from previous translation
    if (_isModelReady) {
      debugPrint(
        '[SearchVM] Translation changed '
        '($_loadedTranslationId → $currentTranslationId), reloading',
      );
      _searchRepository.dispose();
    }
    _isModelReady = false;
    _isModelLoading = true;
    _results = [];
    _error = null;
    debugPrint('[SearchVM] Initializing search for $currentTranslationId...');
    notifyListeners();

    try {
      await _searchRepository.init(
        model: ModelInfo.defaultModel,
        searchInfo: SearchInfo.defaultSearch,
        renderedTranslation: renderedTranslation,
      );
      if (loadVersion != _loadVersion) return;
      _isModelReady = true;
      _loadedTranslationId = currentTranslationId;
      _loadedRenderKey = renderKey;
      debugPrint('[SearchVM] Search ready for $currentTranslationId');
    } catch (e) {
      if (loadVersion != _loadVersion) return;
      debugPrint('[SearchVM] Search init error: $e');
      _error = 'Failed to initialize search: $e';
      _loadedTranslationId = null;
      _loadedRenderKey = null;
    } finally {
      if (loadVersion == _loadVersion) {
        _isModelLoading = false;
        notifyListeners();
      }
    }
  }

  void clearSearch() {
    _queryVersion++;
    _results = [];
    _error = null;
    _isSearching = false;
    notifyListeners();
  }

  /// Answers from the reference index immediately, and only falls back to the
  /// (debounced, off-isolate) semantic search when the query names no book.
  void onQueryChanged(String query) {
    _debounceTimer?.cancel();

    if (query.trim().isEmpty) {
      clearSearch();
      return;
    }

    final version = ++_queryVersion;
    _error = null;

    final matches = _searchRepository.lookupReference(query, limit: maxResults);
    if (matches.isNotEmpty) {
      debugPrint('[SearchVM] "$query" → ${matches.length} reference matches');
      _results = [
        for (final index in matches) SearchResult(index: index, distance: 0),
      ];
      _isSearching = false;
      notifyListeners();
      return;
    }

    if (!SearchRepository.enableSemanticSearch) {
      _results = [];
      _isSearching = false;
      notifyListeners();
      return;
    }

    // Not a reference. Hold the previous rows off the screen and wait for the
    // typing to settle before paying for an embedding.
    _results = [];
    _isSearching = true;
    notifyListeners();
    _debounceTimer = Timer(
      _debounceDuration,
      () => _executeSemanticSearch(query, version),
    );
  }

  Future<void> _executeSemanticSearch(String query, int version) async {
    if (version != _queryVersion) return;

    if (!_isModelReady) {
      debugPrint('[SearchVM] Semantic search attempted but model not ready');
      _error = _isModelLoading
          ? 'Search model is still loading. Please try again shortly.'
          : 'Search model failed to load.';
      _isSearching = false;
      notifyListeners();
      return;
    }

    debugPrint('[SearchVM] Searching: "$query"');
    try {
      final searchResults = await _searchRepository.search(query);
      if (version != _queryVersion) {
        debugPrint('[SearchVM] Stale result for "$query", ignoring');
        return;
      }
      _results = searchResults;
      if (_results.isNotEmpty) {
        final first = _results[0].index;
        debugPrint(
          '[SearchVM] ${_results.length} results, first: book=${first.book} '
          'ch=${first.chapter}:${first.verse} page=${first.page}',
        );
      }
    } catch (e) {
      if (version != _queryVersion) return;
      debugPrint('[SearchVM] Search error: $e');
      _error = e.toString();
      _results = [];
    } finally {
      if (version == _queryVersion) {
        _isSearching = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }
}
