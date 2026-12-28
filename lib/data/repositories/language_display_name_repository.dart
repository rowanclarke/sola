import 'package:sola/domain/services/file_service.dart';

class LanguageDisplayNameRepository {
  final FileService _fileService;

  Map<String, String>? _languages;
  Map<String, String>? _locales;
  Map<String, String>? _regions;
  Map<String, String>? _scripts;

  LanguageDisplayNameRepository({required FileService fileService})
    : _fileService = fileService;

  Future<void> _ensureLoaded() async {
    if (_languages != null) return;

    final data =
        await _fileService.deserializeAsset(
              'assets/language_display_names_en.json',
            )
            as Map<String, dynamic>;

    _languages = _stringMap(data['languages']);
    _locales = _stringMap(data['locales']);
    _regions = _stringMap(data['regions']);
    _scripts = _stringMap(data['scripts']);
  }

  Future<String> languageName(String code, {String? fallback}) async {
    await _ensureLoaded();
    return _languages![code] ?? fallback ?? code;
  }

  Future<String> localeName(
    String language, {
    String? region,
    String? script,
    String? fallback,
  }) async {
    await _ensureLoaded();

    final code = [
      language,
      if (script != null) script,
      if (region != null) region,
    ].join('-');
    final regionCode = region == null ? null : '$language-$region';
    final scriptCode = script == null ? null : '$language-$script';

    return _locales![code] ??
        (regionCode == null ? null : _locales![regionCode]) ??
        (scriptCode == null ? null : _locales![scriptCode]) ??
        fallback ??
        code;
  }

  Future<String> regionName(String code, {String? fallback}) async {
    await _ensureLoaded();
    return _regions![code] ?? fallback ?? code;
  }

  Future<String> scriptName(String code, {String? fallback}) async {
    await _ensureLoaded();
    return _scripts![code] ?? fallback ?? code;
  }

  static Map<String, String> _stringMap(Object? value) {
    return (value as Map<String, dynamic>).map(
      (key, value) => MapEntry(key, value as String),
    );
  }
}
