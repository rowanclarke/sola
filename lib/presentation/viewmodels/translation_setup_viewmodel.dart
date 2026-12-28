import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:sola/core/models/language_tag.dart';
import 'package:sola/core/models/translation.dart';
import 'package:sola/data/repositories/bible_repository.dart';
import 'package:sola/data/repositories/language_repository.dart';
import 'package:sola/data/repositories/library_repository.dart';
import 'package:sola/data/repositories/session_repository.dart';

enum DownloadState { idle, downloading, serializing, ready }

enum FilterTagState { enabled, disabled, exclusive }

class TranslationSetupViewModel extends ChangeNotifier {
  final LanguageRepository _languageRepository;
  final LibraryRepository _libraryRepository;
  final SessionRepository _sessionRepository;
  final BibleRepository _bibleRepository;

  String? _selectedLanguageCode;
  LanguageInfo? _selectedLanguageInfo;
  String _detectedLanguageCode = '';
  LanguageInfo? _detectedLanguageInfo;

  String _languageQuery = '';
  List<LanguageInfo> _filteredLanguages = [];
  List<LanguageInfo> _allLanguages = [];

  List<Translation> _filteredTranslations = [];
  List<Translation> _allTranslationsForLanguage = [];
  String _translationQuery = '';
  final Map<BibleCollection, FilterTagState> _collectionFilters = {
    BibleCollection.ot: FilterTagState.enabled,
    BibleCollection.nt: FilterTagState.enabled,
    BibleCollection.dc: FilterTagState.exclusive,
  };
  Translation? _selectedTranslation;
  final Map<String, DownloadState> _downloadStates = {};
  final Map<String, double> _downloadProgress = {};
  CancelToken? _cancelToken;
  Completer<void>? _cancelSerialization;
  String? _downloadingId;

  bool _isLoading = false;
  bool _initialized = false;

  TranslationSetupViewModel({
    required LanguageRepository languageRepository,
    required LibraryRepository libraryRepository,
    required SessionRepository sessionRepository,
    required BibleRepository bibleRepository,
  }) : _languageRepository = languageRepository,
       _libraryRepository = libraryRepository,
       _sessionRepository = sessionRepository,
       _bibleRepository = bibleRepository;

  String? get selectedLanguageCode => _selectedLanguageCode;
  LanguageInfo? get selectedLanguageInfo => _selectedLanguageInfo;
  String get detectedLanguageCode => _detectedLanguageCode;
  LanguageInfo? get detectedLanguageInfo => _detectedLanguageInfo;
  String get languageQuery => _languageQuery;
  List<LanguageInfo> get filteredLanguages => _filteredLanguages;
  List<Translation> get filteredTranslations => _filteredTranslations;
  String get translationQuery => _translationQuery;
  Map<BibleCollection, FilterTagState> get collectionFilters =>
      _collectionFilters;
  Translation? get selectedTranslation => _selectedTranslation;
  bool get isLoading => _isLoading;

  DownloadState getDownloadState(String translationId) {
    return _downloadStates[translationId] ?? DownloadState.idle;
  }

  double getDownloadProgress(String translationId) {
    return _downloadProgress[translationId] ?? 0.0;
  }

  Future<void> ensureInitialized() async {
    if (_initialized) return;

    _isLoading = true;
    notifyListeners();

    // Detect device language
    final locale = PlatformDispatcher.instance.locale;
    _detectedLanguageCode = locale.toLanguageTag();
    debugPrint(
      '[TranslationSetupVM] Detected device language: $_detectedLanguageCode',
    );

    // Load all languages
    _allLanguages = await _languageRepository.getLanguagesWithTranslations();
    _filteredLanguages = _allLanguages;

    // Find info for detected language
    _detectedLanguageInfo = await _languageRepository.getLanguageInfo(
      _detectedLanguageCode,
    );

    // Restore from persisted session if available
    final session = _sessionRepository.currentSession;
    if (session.currentLanguageCode != null) {
      _selectedLanguageCode = session.currentLanguageCode;
      _selectedLanguageInfo = await _languageRepository.getLanguageInfo(
        session.currentLanguageCode!,
      );
    } else if (_detectedLanguageInfo != null &&
        _detectedLanguageInfo!.translationCount > 0) {
      // Auto-select detected language if it has translations
      _selectedLanguageCode = _detectedLanguageCode;
      _selectedLanguageInfo = _detectedLanguageInfo;
    }

    // Restore selected translation from session
    if (session.currentTranslationId != null && _selectedLanguageCode != null) {
      final translations = await _languageRepository.findTranslations(
        LanguageTag.parse(_selectedLanguageCode!),
      );
      _selectedTranslation = translations
          .where((t) => t.id == session.currentTranslationId)
          .firstOrNull;
    }

    _initialized = true;
    _isLoading = false;
    notifyListeners();
  }

  Future<void> selectLanguage(String bcp47) async {
    _selectedLanguageCode = bcp47;
    _selectedLanguageInfo = await _languageRepository.getLanguageInfo(bcp47);
    notifyListeners();
  }

  Future<void> goToTranslationStep() async {
    _selectedLanguageCode ??=
        _sessionRepository.currentSession.currentLanguageCode;
    _selectedLanguageCode ??= PlatformDispatcher.instance.locale
        .toLanguageTag();
    if (_selectedLanguageCode == null) return;

    _translationQuery = '';
    final tag = LanguageTag.parse(_selectedLanguageCode!);
    final available = await _libraryRepository.getAvailableTranslations();
    _allTranslationsForLanguage = available
        .where((t) => tag.matches(t.languageTag))
        .toList();
    if (_allTranslationsForLanguage.isEmpty && tag.region != null) {
      final baseTag = LanguageTag.parse(tag.language);
      _selectedLanguageCode = tag.language;
      _allTranslationsForLanguage = available
          .where((t) => baseTag.matches(t.languageTag))
          .toList();
    }
    _applyTranslationFilters();
    _selectedTranslation = null;

    // Disk is the durable state: complete serialization is ready; anything
    // partial retries from the available list.
    for (final t in await _libraryRepository.getSerializedTranslations()) {
      _downloadStates[t.id] = DownloadState.ready;
    }

    // Persist language selection
    if (_sessionRepository.currentSession.currentLanguageCode !=
        _selectedLanguageCode) {
      await _sessionRepository.setCurrentLanguage(_selectedLanguageCode!);
    }

    notifyListeners();
  }

  Future<void> finishTranslationSelection() async {
    if (_selectedTranslation == null) return;
    await _sessionRepository.setCurrentTranslation(_selectedTranslation!.id);

    notifyListeners();
  }

  Future<void> searchLanguages(String query) async {
    _languageQuery = query;
    _filteredLanguages = await _languageRepository.search(query);
    notifyListeners();
  }

  void searchTranslations(String query) {
    _translationQuery = query;
    _applyTranslationFilters();
    notifyListeners();
  }

  void cycleCollectionFilter(BibleCollection collection) {
    _collectionFilters[collection] = switch (_collectionFilters[collection]!) {
      FilterTagState.enabled => FilterTagState.disabled,
      FilterTagState.disabled => FilterTagState.exclusive,
      FilterTagState.exclusive => FilterTagState.enabled,
    };
    _applyTranslationFilters();
    notifyListeners();
  }

  void _applyTranslationFilters() {
    final q = _translationQuery.toLowerCase();
    _filteredTranslations = _allTranslationsForLanguage.where((t) {
      final matchesSearch =
          q.isEmpty ||
          t.title.toLowerCase().contains(q) ||
          t.id.toLowerCase().contains(q) ||
          t.description.toLowerCase().contains(q);
      if (!matchesSearch) return false;

      for (final entry in _collectionFilters.entries) {
        if (!_matchesCollectionFilter(t, entry.key, entry.value)) return false;
      }
      return true;
    }).toList();
  }

  bool _matchesCollectionFilter(
    Translation translation,
    BibleCollection collection,
    FilterTagState state,
  ) {
    final availability = translation.collectionAvailability(collection);
    return switch (state) {
      FilterTagState.enabled => availability == CollectionAvailability.complete,
      FilterTagState.disabled => true,
      FilterTagState.exclusive => availability == CollectionAvailability.none,
    };
  }

  Future<void> selectTranslation(Translation translation) async {
    if (getDownloadState(translation.id) != DownloadState.ready) return;
    _selectedTranslation = translation;
    notifyListeners();
  }

  Future<bool> downloadTranslation(Translation translation) async {
    if (_downloadStates[translation.id] == DownloadState.ready) {
      await selectTranslation(translation);
      return true;
    }

    _downloadingId = translation.id;
    _cancelToken?.cancel();
    _cancelToken = CancelToken();
    _downloadStates[translation.id] = DownloadState.downloading;
    _downloadProgress[translation.id] = 0.0;
    notifyListeners();

    try {
      if (!await _bibleRepository.hasPendingDownloadedTranslation(
        translation.id,
      )) {
        await _libraryRepository.downloadTranslation(
          translation.id,
          cancelToken: _cancelToken,
          onProgress: (progress) {
            _downloadProgress[translation.id] = progress;
            notifyListeners();
          },
        );
      }
      _cancelToken = null;
      _cancelSerialization = Completer<void>();
      _downloadStates[translation.id] = DownloadState.serializing;
      _downloadProgress[translation.id] = 0.0;
      notifyListeners();

      await _bibleRepository.serializeTranslation(
        translation.id,
        cancelSignal: _cancelSerialization,
        onProgress: (progress) {
          _downloadProgress[translation.id] = progress;
          notifyListeners();
        },
      );
      _libraryRepository.invalidateCache();
      _downloadStates[translation.id] = DownloadState.ready;
      _downloadProgress.remove(translation.id);
      _selectedTranslation = translation;
      _downloadingId = null;
      _cancelToken = null;
      _cancelSerialization = null;
      debugPrint('[TranslationSetupVM] Downloaded ${translation.id}');
      notifyListeners();
      return true;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        debugPrint(
          '[TranslationSetupVM] Download cancelled: ${translation.id}',
        );
      } else {
        debugPrint('[TranslationSetupVM] Download error: $e');
      }
      _downloadStates[translation.id] = DownloadState.idle;
      _downloadProgress.remove(translation.id);
      _downloadingId = null;
      _cancelToken = null;
      _cancelSerialization = null;
    } on SerializationCancelled {
      _libraryRepository.invalidateCache();
      debugPrint(
        '[TranslationSetupVM] Serialization cancelled: ${translation.id}',
      );
      _downloadStates[translation.id] = DownloadState.idle;
      _downloadProgress.remove(translation.id);
      _downloadingId = null;
      _cancelToken = null;
      _cancelSerialization = null;
    } catch (e) {
      _libraryRepository.invalidateCache();
      _downloadStates[translation.id] = DownloadState.idle;
      _downloadProgress.remove(translation.id);
      _downloadingId = null;
      _cancelToken = null;
      _cancelSerialization = null;
      debugPrint('[TranslationSetupVM] Download error: $e');
    }

    notifyListeners();
    return false;
  }

  void cancelTranslation() {
    if (_downloadingId != null) {
      final id = _downloadingId!;
      _cancelToken?.cancel();
      if (_cancelSerialization?.isCompleted == false) {
        _cancelSerialization!.complete();
      }
      _downloadStates[id] = DownloadState.idle;
      _downloadProgress.remove(id);
      _downloadingId = null;
      _cancelToken = null;
      notifyListeners();
    }
  }
}
