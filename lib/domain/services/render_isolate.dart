import 'dart:isolate';
import 'dart:typed_data';

import 'package:rust/rust.dart' as rust;
import 'package:sola/domain/rendering/page_render_config.dart';
import 'package:sola/domain/services/renderer_service.dart'
    show registerDefaultStyles;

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
    'with padding ${input.config.padding.dx.toInt()}x'
    '${input.config.padding.dy.toInt()} in ${input.config.columns} column(s)',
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
      paddingX: input.config.padding.dx,
      paddingY: input.config.padding.dy,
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

void renderBookInBackground(List<Object?> input) {
  final sendPort = input[0] as SendPort;
  final renderInput = input[1] as RenderInput;
  try {
    sendPort.send(['ok', renderInBackground(renderInput)]);
  } catch (e, stack) {
    sendPort.send(['error', e.toString(), stack.toString()]);
  }
}

class SerializeBookOutput {
  final String id;
  final Uint8List bytes;

  SerializeBookOutput({required this.id, required this.bytes});
}

void serializeBookInBackground(List<Object?> input) {
  final sendPort = input[0] as SendPort;
  final usfm = input[1] as String;
  try {
    final bytes = rust.serializeUsfm(usfm);
    final book = rust.getArchivedBook(bytes);
    final id = rust.getBookIdentifier(book);
    sendPort.send(['ok', id, bytes]);
  } catch (e, stack) {
    sendPort.send(['error', e.toString(), stack.toString()]);
  }
}
