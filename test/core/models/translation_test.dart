import 'package:flutter_test/flutter_test.dart';
import 'package:sola/core/models/language_tag.dart';
import 'package:sola/core/models/translation.dart';

void main() {
  const base = Translation(
    id: 'test',
    title: 'Test',
    lang: 'English',
    langEn: 'English',
    languageTag: LanguageTag(language: 'en'),
  );

  test('detects complete collection ranges from contents', () {
    const translation = Translation(
      id: 'test',
      title: 'Test',
      lang: 'English',
      langEn: 'English',
      contents: 'GEN-MAL MAT-REV',
      languageTag: LanguageTag(language: 'en'),
    );

    expect(
      translation.collectionAvailability(BibleCollection.ot),
      CollectionAvailability.complete,
    );
    expect(
      translation.collectionAvailability(BibleCollection.nt),
      CollectionAvailability.complete,
    );
    expect(
      translation.collectionAvailability(BibleCollection.dc),
      CollectionAvailability.none,
    );
  });

  test('detects partial and missing collections from contents', () {
    const translation = Translation(
      id: 'test',
      title: 'Test',
      lang: 'English',
      langEn: 'English',
      contents: 'GEN EXO MAT',
      languageTag: LanguageTag(language: 'en'),
    );

    expect(
      translation.collectionAvailability(BibleCollection.ot),
      CollectionAvailability.partial,
    );
    expect(
      translation.collectionAvailability(BibleCollection.nt),
      CollectionAvailability.partial,
    );
    expect(
      translation.collectionAvailability(BibleCollection.dc),
      CollectionAvailability.none,
    );
  });

  test('missing contents means no collection', () {
    expect(
      base.collectionAvailability(BibleCollection.ot),
      CollectionAvailability.none,
    );
  });
}
