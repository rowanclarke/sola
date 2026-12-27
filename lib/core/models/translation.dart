import 'package:sola/core/models/language_tag.dart';

enum BibleCollection { ot, nt, dc }

enum CollectionAvailability { complete, partial, none }

class Translation {
  final String id;
  final String title;
  final String lang;
  final String langEn;
  final String description;
  final String domain;
  final String copyright;
  final String contents;
  final String bcp47;
  final int size;
  final LanguageTag languageTag;

  const Translation({
    required this.id,
    required this.title,
    required this.lang,
    required this.langEn,
    this.description = '',
    this.domain = '',
    this.copyright = '',
    this.contents = '',
    this.bcp47 = '',
    this.size = 0,
    required this.languageTag,
  });

  factory Translation.fromJson(Map<String, dynamic> json) {
    final bcp47 = json['bcp47'] as String? ?? '';
    return Translation(
      id: json['id'] as String,
      title: json['title'] as String,
      lang: json['lang'] as String? ?? '',
      langEn: json['lang_en'] as String? ?? '',
      description: json['description'] as String? ?? '',
      domain: json['domain'] as String? ?? '',
      copyright: json['copyright'] as String? ?? '',
      contents: json['contents'] as String? ?? '',
      bcp47: bcp47,
      size: json['size'] as int? ?? 0,
      languageTag: LanguageTag.parse(bcp47),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'lang': lang,
      'lang_en': langEn,
      'description': description,
      'domain': domain,
      'copyright': copyright,
      'contents': contents,
      'bcp47': bcp47,
      'size': size,
    };
  }

  CollectionAvailability collectionAvailability(BibleCollection collection) {
    final books = switch (collection) {
      BibleCollection.ot => _otBooks,
      BibleCollection.nt => _ntBooks,
      BibleCollection.dc => _dcBooks,
    };
    final present = _presentBooks();
    if (books.every(present.contains)) return CollectionAvailability.complete;
    if (books.any(present.contains)) return CollectionAvailability.partial;
    return CollectionAvailability.none;
  }

  Set<String> _presentBooks() {
    final present = <String>{};
    final matches = RegExp(
      r'[0-9A-Z]{3}(?:-[0-9A-Z]{3})?',
    ).allMatches(contents.toUpperCase());
    for (final match in matches) {
      final parts = match.group(0)!.split('-');
      final start = _bookOrder.indexOf(parts.first);
      final end = _bookOrder.indexOf(parts.last);
      if (start < 0 || end < 0) continue;
      present.addAll(
        _bookOrder.sublist(
          start < end ? start : end,
          (start > end ? start : end) + 1,
        ),
      );
    }
    return present;
  }

  static String downloadUrl(String id) =>
      'https://translations.sola-9ee.workers.dev/download?id=$id';

  // shortcut: copied from assets/versification.json, load the asset if it stops being stable.
  static const _otBooks = [
    'GEN',
    'EXO',
    'LEV',
    'NUM',
    'DEU',
    'JOS',
    'JDG',
    'RUT',
    '1SA',
    '2SA',
    '1KI',
    '2KI',
    '1CH',
    '2CH',
    'EZR',
    'NEH',
    'EST',
    'JOB',
    'PSA',
    'PRO',
    'ECC',
    'SNG',
    'ISA',
    'JER',
    'LAM',
    'EZK',
    'DAN',
    'HOS',
    'JOL',
    'AMO',
    'OBA',
    'JON',
    'MIC',
    'NAM',
    'HAB',
    'ZEP',
    'HAG',
    'ZEC',
    'MAL',
  ];

  static const _dcBooks = [
    'TOB',
    'JDT',
    'ESG',
    'WIS',
    'SIR',
    'BAR',
    '1MA',
    '2MA',
    '1ES',
    'MAN',
    'PS2',
    '3MA',
    '2ES',
    '4MA',
    'DAG',
  ];

  static const _ntBooks = [
    'MAT',
    'MRK',
    'LUK',
    'JHN',
    'ACT',
    'ROM',
    '1CO',
    '2CO',
    'GAL',
    'EPH',
    'PHP',
    'COL',
    '1TH',
    '2TH',
    '1TI',
    '2TI',
    'TIT',
    'PHM',
    'HEB',
    'JAS',
    '1PE',
    '2PE',
    '1JN',
    '2JN',
    '3JN',
    'JUD',
    'REV',
  ];

  static const _bookOrder = [..._otBooks, ..._dcBooks, ..._ntBooks];
}
