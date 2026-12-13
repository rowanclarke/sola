import 'dart:typed_data';

import 'package:rust/rust.dart' as rust;
import 'package:sola/domain/rendering/page_render_config.dart';
import 'package:sola/domain/services/renderer_service.dart' show registerDefaultStyles;

class RenderInput {
  final Uint8List bookBytes;
  final Uint8List fontBytes;
  final PageRenderConfig config;

  RenderInput({
    required this.bookBytes,
    required this.fontBytes,
    required this.config,
  });
}

class RenderOutput {
  final Uint8List pages;

  /// Offset table over [pages], so a reader can pull one page off disk.
  final Uint8List pageOffsets;
  final Uint8List indices;
  final Uint8List verses;
  final Uint8List verseRanges;

  RenderOutput({
    required this.pages,
    required this.pageOffsets,
    required this.indices,
    required this.verses,
    required this.verseRanges,
  });
}

RenderOutput renderInBackground(RenderInput input) {
  print(
    '[Isolate] Rendering ${input.config.pageSize.width.toInt()}x'
    '${input.config.pageSize.height.toInt()} '
    'in ${input.config.columns} column(s)',
  );
  final renderer = rust.getRenderer();
  rust.registerFontFamily(
    renderer,
    input.config.style.fontFamily,
    input.fontBytes,
  );
  registerDefaultStyles(renderer);

  final book = rust.getArchivedBook(input.bookBytes);
  print('[Isolate] Layout starting...');
  final painter = rust.layout(
      renderer,
      book,
      rust.Dimensions(
      input.config.pageSize.width,
      input.config.pageSize.height,
      headerHeight: input.config.headerHeight,
      dropCapPadding: input.config.dropCapPadding,
      columns: input.config.columns,
      gutter: input.config.gutter,
    ),
  );
  print('[Isolate] Serializing pages/indices/verses...');

  final pages = rust.serializePages(painter);
  final output = RenderOutput(
    pages: pages.pages,
    pageOffsets: pages.offsets,
    indices: rust.serializeIndices(painter),
    verses: rust.serializeVerses(painter),
    verseRanges: rust.serializeVerseRanges(painter),
  );
  print('[Isolate] Render complete');
  return output;
}

class SerializeInput {
  final Map<String, String> usfmFiles;

  SerializeInput({required this.usfmFiles});
}

class SerializeOutput {
  final Map<String, Uint8List> serializedBooks;

  SerializeOutput({required this.serializedBooks});
}

SerializeOutput serializeInBackground(SerializeInput input) {
  print('[Isolate] Serializing ${input.usfmFiles.length} USFM files...');
  final result = <String, Uint8List>{};
  for (final entry in input.usfmFiles.entries) {
    final bytes = rust.serializeUsfm(entry.value);
    final book = rust.getArchivedBook(bytes);
    final id = rust.getBookIdentifier(book);
    result[id] = bytes;
    print('[Isolate] Serialized: $id');
  }
  print('[Isolate] Serialization complete: ${result.length} books');
  return SerializeOutput(serializedBooks: result);
}
