import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/painting.dart' show TextDecoration, TextStyle;

import 'types.dart';

/// Web bindings for the Sola renderer.
///
/// Mirrors `native.dart` exactly, so `rust.dart` picks either at compile time
/// without a call site changing. `wasm-bindgen` does the marshalling, so this
/// is a thin translation of handle types rather than the malloc/out-param
/// bookkeeping the C ABI needs.
///
/// The module is loaded by `web/index.html` and parked on `globalThis`;
/// [ensureInitialized] waits for that before anything calls into it.

@JS('solaRustReady')
external JSPromise<JSAny?> get _ready;

var _initialized = false;

/// Waits for the wasm module to finish instantiating.
Future<void> ensureInitialized() async {
  if (_initialized) return;
  await _ready.toDart;
  _initialized = true;
}

@JS('solaRust.WasmRenderer')
extension type _WasmRenderer._(JSObject _) implements JSObject {
  external factory _WasmRenderer();

  external void register_style(
    int style,
    String fontFamily,
    double fontSize,
    double height,
    double letterSpacing,
    double wordSpacing,
    bool underline,
  );

  external JSUint8Array collect_runs(JSUint8Array book, _WasmDimensions dim);
  external void set_width_table(JSUint8Array runs, JSFloat32Array widths);
  external _WasmLayout layout(JSUint8Array book, _WasmDimensions dim);
}

@JS('solaRust.WasmDimensions')
extension type _WasmDimensions._(JSObject _) implements JSObject {
  external factory _WasmDimensions(
    double width,
    double height,
    double headerHeight,
    double dropCapPadding,
    int columns,
    double gutter,
  );
}

@JS()
extension type _WasmLayout._(JSObject _) implements JSObject {
  external JSUint8Array get pages;
  external JSUint8Array get page_offsets;
  external JSUint8Array get indices;
  external JSUint8Array get verses;
  external JSUint8Array get verse_ranges;
}

@JS('solaRust.serialize_usfm_wasm')
external JSUint8Array _serializeUsfm(String usfm);

@JS('solaRust.book_identifier_wasm')
external String _bookIdentifier(JSUint8Array book);

@JS('solaRust.indices_book_title_wasm')
external String _indicesBookTitle(JSUint8Array indices);

@JS('solaRust.page_fragments_wasm')
external JSUint8Array _pageFragments(JSUint8Array page);

_WasmDimensions _dims(Dimensions dim) => _WasmDimensions(
  dim.width,
  dim.height,
  dim.headerHeight,
  dim.dropCapPadding,
  dim.columns,
  dim.gutter,
);

// ---------------------------------------------------------------------------
// The shared API
// ---------------------------------------------------------------------------

RendererHandle getRenderer() => RendererHandle(_WasmRenderer());

/// Nothing to do: the renderer does not shape text, so it needs no font.
void registerFontFamily(
  RendererHandle renderer,
  String family,
  Uint8List bytes,
) {}

void registerStyle(
  RendererHandle renderer,
  Style style,
  TextStyle textStyle,
) {
  (renderer.raw as _WasmRenderer).register_style(
    style.value,
    textStyle.fontFamily!,
    textStyle.fontSize!,
    textStyle.height!,
    textStyle.letterSpacing!,
    textStyle.wordSpacing!,
    textStyle.decoration == TextDecoration.underline,
  );
}

Uint8List serializeUsfm(String usfm) => _serializeUsfm(usfm).toDart;

/// The book stays as bytes.
///
/// On native this returns a pointer into an rkyv archive that has to outlive
/// every use of it. `rkyv::access` is zero-copy either way, so on web the
/// handle just carries the bytes and the borrow happens inside each call.
BookHandle getArchivedBook(Uint8List book) => BookHandle(book);

String getBookIdentifier(BookHandle book) =>
    _bookIdentifier((book.raw as Uint8List).toJS);

Uint8List collectRuns(
  RendererHandle renderer,
  BookHandle book,
  Dimensions dim,
) => (renderer.raw as _WasmRenderer)
    .collect_runs((book.raw as Uint8List).toJS, _dims(dim))
    .toDart;

void setWidthTable(
  RendererHandle renderer,
  Uint8List runs,
  Float32List widths,
) => (renderer.raw as _WasmRenderer).set_width_table(runs.toJS, widths.toJS);

LayoutHandle layout(
  RendererHandle renderer,
  BookHandle book,
  Dimensions dim,
) => LayoutHandle(
  (renderer.raw as _WasmRenderer)
      .layout((book.raw as Uint8List).toJS, _dims(dim)),
);

({Uint8List pages, Uint8List offsets}) serializePages(LayoutHandle painter) {
  final result = painter.raw as _WasmLayout;
  return (pages: result.pages.toDart, offsets: result.page_offsets.toDart);
}

List<PageFragment> pageFragments(Uint8List page) =>
    decodePageBlob(_pageFragments(page.toJS).toDart);

Uint8List serializeIndices(LayoutHandle painter) =>
    (painter.raw as _WasmLayout).indices.toDart;

Uint8List serializeVerses(LayoutHandle painter) =>
    (painter.raw as _WasmLayout).verses.toDart;

Uint8List serializeVerseRanges(LayoutHandle painter) =>
    (painter.raw as _WasmLayout).verse_ranges.toDart;

String indicesBookTitle(Uint8List indices) => _indicesBookTitle(indices.toJS);

// --- Search tier: not offered on web. Its Rust half does not build for wasm
// --- at all (rayon, memmap2, an 85 MB ONNX model).

Never _noSearch() =>
    throw UnsupportedError('semantic search is not available on web');

SearchEngineHandle loadSearchEngine(
  Uint8List model,
  Uint8List tokenizer,
  String hnswDir,
  String hnswBasename,
  Uint8List idx,
) => _noSearch();

({List<int> ids, List<double> distances}) search(
  SearchEngineHandle engine,
  String query,
  int topK,
  int ef,
) => _noSearch();

Index getSearchResult(
  SearchEngineHandle engine,
  RefIndexHandle refIndex,
  int id,
) => _noSearch();

class ReferenceIndex {
  static ReferenceIndex build(List<Uint8List> perBookIndices) => _noSearch();

  RefIndexHandle get handle => _noSearch();

  List<Index> lookup(String query, {int limit = 5}) => _noSearch();

  void dispose() {}
}
