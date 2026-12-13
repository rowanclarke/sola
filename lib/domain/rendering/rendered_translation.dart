import 'dart:typed_data';

import 'page_render_config.dart';

class RenderedTranslation {
  final String translationId;
  final PageRenderConfig config;
  final List<RenderedBookInfo> books;

  const RenderedTranslation({
    required this.translationId,
    required this.config,
    required this.books,
  });

  List<String> get bookIds => [for (final book in books) book.bookId];

  Map<String, RenderedBookInfo> get byBookId => {
    for (final book in books) book.bookId: book,
  };
}

class RenderedBookInfo {
  final String bookId;
  final String title;
  final int pageCount;
  final List<String> verseRanges;
  final Uint8List indicesBytes;

  const RenderedBookInfo({
    required this.bookId,
    required this.title,
    required this.pageCount,
    required this.verseRanges,
    required this.indicesBytes,
  });
}
