import 'package:flutter/foundation.dart';
import 'package:sola/core/models/language_tag.dart';
import 'package:sola/core/models/translation.dart';
import 'package:sola/data/repositories/language_display_name_repository.dart';
import 'package:sola/data/repositories/library_repository.dart';

class LanguageInfo {
  final String languageCode;
  final String baseLanguageCode;
  final String description;
  final String nativeName;
  final String? dialectName;
  final int translationCount;

  const LanguageInfo({
    required this.languageCode,
    required this.baseLanguageCode,
    required this.description,
    required this.nativeName,
    this.dialectName,
    required this.translationCount,
  });
}

class LanguageFilterOption {
  final String language;
  final String label;
  final int translationCount;

  const LanguageFilterOption({
    required this.language,
    required this.label,
    required this.translationCount,
  });
}

class DialectFilterOption {
  final String? region;
  final String label;
  final int translationCount;

  const DialectFilterOption({
    required this.region,
    required this.label,
    required this.translationCount,
  });
}

class ScriptFilterOption {
  final String? script;
  final String label;
  final int translationCount;

  const ScriptFilterOption({
    required this.script,
    required this.label,
    required this.translationCount,
  });
}

class LanguageRepository {
  final LibraryRepository _libraryRepository;
  final LanguageDisplayNameRepository _displayNames;

  List<LanguageInfo>? _languagesWithTranslations;
  List<Translation>? _allTranslations;

  LanguageRepository({
    required LibraryRepository libraryRepository,
    required LanguageDisplayNameRepository displayNames,
  }) : _libraryRepository = libraryRepository,
       _displayNames = displayNames;

  Future<void> _ensureLoaded() async {
    if (_languagesWithTranslations != null) {
      return;
    }

    _allTranslations = await _libraryRepository.getAvailableTranslations();

    final translationsByGroup = <String, List<Translation>>{};
    for (final t in _allTranslations!) {
      final tag = t.languageTag;
      final key = tag.region != null
          ? '${tag.language}-${tag.region}'
          : tag.language;
      (translationsByGroup[key] ??= []).add(t);
    }

    final languages = <LanguageInfo>[];
    for (final entry in translationsByGroup.entries) {
      final groupCode = entry.key;
      final translations = entry.value;
      final baseLang = translations.first.languageTag.language;
      final description = await _displayNames.languageName(
        baseLang,
        fallback: translations.first.langEn,
      );
      final nativeName = translations.first.lang;

      final firstTag = translations.first.languageTag;
      final dialectName = await _displayNames.localeName(
        firstTag.language,
        region: firstTag.region,
        script: firstTag.script,
        fallback: firstTag.displayName(description),
      );

      languages.add(
        LanguageInfo(
          languageCode: groupCode,
          baseLanguageCode: baseLang,
          description: description,
          nativeName: nativeName,
          dialectName: dialectName != description ? dialectName : null,
          translationCount: translations.length,
        ),
      );
    }
    _languagesWithTranslations = languages
      ..sort((a, b) => b.translationCount.compareTo(a.translationCount));

    debugPrint(
      '[LanguageRepo] Built ${_languagesWithTranslations!.length} language groups',
    );
  }

  Future<List<LanguageInfo>> getLanguagesWithTranslations() async {
    await _ensureLoaded();
    return _languagesWithTranslations!;
  }

  Future<List<LanguageInfo>> search(String query) async {
    await _ensureLoaded();
    if (query.isEmpty) return _languagesWithTranslations!;

    final q = query.toLowerCase();

    final results = _languagesWithTranslations!.where((lang) {
      return lang.description.toLowerCase().contains(q) ||
          lang.nativeName.toLowerCase().contains(q) ||
          lang.languageCode.toLowerCase().contains(q) ||
          (lang.dialectName?.toLowerCase().contains(q) ?? false);
    }).toList();

    return results;
  }

  Future<List<Translation>> findTranslations(LanguageTag tag) async {
    await _ensureLoaded();
    return _allTranslations!.where((t) => tag.matches(t.languageTag)).toList();
  }

  Future<List<LanguageFilterOption>> getLanguageFilterOptions() async {
    await _ensureLoaded();
    final counts = <String, int>{};
    final fallbackNames = <String, String>{};
    for (final translation in _allTranslations!) {
      final language = translation.languageTag.language;
      counts[language] = (counts[language] ?? 0) + 1;
      fallbackNames[language] ??= translation.langEn;
    }

    final options = <LanguageFilterOption>[];
    for (final entry in counts.entries) {
      final language = entry.key;
      options.add(
        LanguageFilterOption(
          language: language,
          label: await _displayNames.languageName(
            language,
            fallback: fallbackNames[language],
          ),
          translationCount: entry.value,
        ),
      );
    }
    return options..sort((a, b) => a.label.compareTo(b.label));
  }

  Future<List<DialectFilterOption>> getDialectFilterOptions(
    String language,
  ) async {
    await _ensureLoaded();
    var total = 0;
    final counts = <String, int>{};
    for (final translation in _allTranslations!) {
      final tag = translation.languageTag;
      if (tag.language != language) continue;
      total++;
      if (tag.region != null) {
        counts[tag.region!] = (counts[tag.region!] ?? 0) + 1;
      }
    }

    final languageName = await _displayNames.languageName(language);
    final options = <DialectFilterOption>[
      DialectFilterOption(
        region: null,
        label: 'Any dialect',
        translationCount: total,
      ),
    ];
    for (final entry in counts.entries) {
      final region = entry.key;
      options.add(
        DialectFilterOption(
          region: region,
          label: await _displayNames.localeName(
            language,
            region: region,
            fallback:
                '$languageName (${await _displayNames.regionName(region)})',
          ),
          translationCount: entry.value,
        ),
      );
    }
    return options..sort((a, b) {
      if (a.region == null) return -1;
      if (b.region == null) return 1;
      return a.label.compareTo(b.label);
    });
  }

  Future<List<ScriptFilterOption>> getScriptFilterOptions(
    String language, {
    String? region,
  }) async {
    await _ensureLoaded();
    var total = 0;
    final counts = <String, int>{};
    for (final translation in _allTranslations!) {
      final tag = translation.languageTag;
      if (tag.language != language) continue;
      if (region != null && tag.region != region) continue;
      total++;
      if (tag.script != null) {
        counts[tag.script!] = (counts[tag.script!] ?? 0) + 1;
      }
    }

    final options = <ScriptFilterOption>[
      ScriptFilterOption(
        script: null,
        label: 'Any script',
        translationCount: total,
      ),
    ];
    for (final entry in counts.entries) {
      options.add(
        ScriptFilterOption(
          script: entry.key,
          label: await _displayNames.scriptName(entry.key),
          translationCount: entry.value,
        ),
      );
    }
    return options..sort((a, b) {
      if (a.script == null) return -1;
      if (b.script == null) return 1;
      return a.label.compareTo(b.label);
    });
  }

  Future<LanguageInfo?> getLanguageInfo(String languageCode) async {
    await _ensureLoaded();
    return _languagesWithTranslations?.firstWhere(
      (l) => l.languageCode == languageCode,
      orElse: () {
        final baseLang = LanguageTag.parse(languageCode).language;
        return LanguageInfo(
          languageCode: languageCode,
          baseLanguageCode: baseLang,
          description: languageCode,
          nativeName: languageCode,
          translationCount: 0,
        );
      },
    );
  }
}
