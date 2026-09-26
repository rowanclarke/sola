import 'dart:convert';
import 'dart:typed_data';

import 'dart:ui' show Color;
import 'package:flutter/painting.dart'
    show FontWeight, TextBaseline, TextDecoration, TextStyle;

/// Style ids, shared with `Style` in `rust/src/painter.rs` and `rust/src/rust.h`.
///
/// Hand-written rather than re-exported from the generated FFI bindings: that
/// file imports `dart:ffi` and so cannot exist on web, but these ids cross the
/// wire on every platform. The values must stay in step with the Rust enum.
enum Style {
  VERSE(0),
  NORMAL(1),
  HEADER(2),
  CHAPTER(3),
  WORD(4),
  CALLER(9),
  FOOTNOTE(10),
  CROSSREF(11);

  final int value;
  const Style(this.value);

  static Style fromValue(int value) =>
      values.firstWhere((s) => s.value == value,
          orElse: () => throw ArgumentError('unknown style id: $value'));
}

/// An opaque reference to something living on the Rust side.
///
/// Wraps a raw pointer on native and a JS object on web, so no call site
/// outside this package names either.
class RendererHandle {
  final Object raw;
  const RendererHandle(this.raw);
}

class BookHandle {
  final Object raw;
  const BookHandle(this.raw);
}

class LayoutHandle {
  final Object raw;
  const LayoutHandle(this.raw);
}

class SearchEngineHandle {
  final Object raw;
  const SearchEngineHandle(this.raw);
}

class RefIndexHandle {
  final Object raw;
  const RefIndexHandle(this.raw);
}

class Dimensions {
  final double width;
  final double height;
  final double headerHeight;
  final double dropCapPadding;

  /// Number of equal-width body columns per page. Footnotes still pool into a
  /// single page-wide block at the foot, whichever column raised them.
  final int columns;

  /// Horizontal space between adjacent columns. Ignored when [columns] is 1.
  final double gutter;

  Dimensions(
    this.width,
    this.height, {
    required this.headerHeight,
    required this.dropCapPadding,
    this.columns = 1,
    this.gutter = 0,
  });
}

/// A fragment's box, copied out of native memory.
///
/// [Text] has to be free of pointers into the archive it came from: the page
/// buffer is released as soon as a page is materialized.
class TextRect {
  final double top;
  final double left;
  final double width;
  final double height;

  const TextRect(this.top, this.left, this.width, this.height);
}

class Text {
  final String text;
  final TextRect rect;
  final TextStyle style;

  Text(this.text, this.rect, this.style);
}

/// One fragment of a rendered page, with its style left unresolved.
///
/// The renderer no longer hands back a ready-made [TextStyle]: that carried a
/// pointer into renderer memory, which nothing freed and which cannot exist on
/// wasm. The caller resolves [style] against the same table it registered, and
/// adds [wordSpacing] to that style's own.
class PageFragment {
  final String text;
  final TextRect rect;
  final Style style;

  /// Per-fragment adjustment, on top of the style's own word spacing. This is
  /// how justified lines are stretched.
  final double wordSpacing;

  PageFragment(this.text, this.rect, this.style, this.wordSpacing);
}

/// Decodes the blob written by `page_blob` in `rust/src/lib.rs`.
///
/// Deliberately free of `dart:ffi`: the wasm path decodes these same bytes.
List<PageFragment> decodePageBlob(Uint8List blob) {
  final data = ByteData.sublistView(blob);
  var at = 0;
  int u32() {
    final v = data.getUint32(at, Endian.little);
    at += 4;
    return v;
  }

  double f32() {
    final v = data.getFloat32(at, Endian.little);
    at += 4;
    return v;
  }

  final count = u32();
  return List.generate(count, (_) {
    final style = Style.fromValue(data.getInt32(at, Endian.little));
    at += 4;
    final rect = TextRect(f32(), f32(), f32(), f32());
    final wordSpacing = f32();
    final length = u32();
    final text = utf8.decode(Uint8List.sublistView(blob, at, at + length));
    at += length;
    return PageFragment(text, rect, style, wordSpacing);
  });
}

class Index {
  final int page;
  final String book;
  final String header;
  final int? chapter;
  final int? verse;

  Index(this.page, this.book, this.header, [this.chapter, this.verse]);
}

/// One run of text needing measurement, already split into the pieces the
/// layout will position.
///
/// [text] is the pieces concatenated -- measure that as a single paragraph and
/// return one width per piece, in order, or shaping context is lost.
class MeasureRun {
  final Style style;
  final List<String> pieces;
  final String text;

  MeasureRun(this.style, this.pieces) : text = pieces.join();
}

/// Decodes the blob written by `encode_runs` in `rust/src/painter/measure.rs`.
///
/// Deliberately free of `dart:ffi`: the wasm path decodes these same bytes.
List<MeasureRun> decodeRunsBlob(Uint8List blob) {
  final data = ByteData.sublistView(blob);
  var at = 0;
  int u32() {
    final v = data.getUint32(at, Endian.little);
    at += 4;
    return v;
  }

  final runCount = u32();
  return List.generate(runCount, (_) {
    final style = Style.fromValue(data.getInt32(at, Endian.little));
    at += 4;
    final pieceCount = u32();
    final pieces = List.generate(pieceCount, (_) {
      final length = u32();
      final piece = utf8.decode(Uint8List.sublistView(blob, at, at + length));
      at += length;
      return piece;
    });
    return MeasureRun(style, pieces);
  });
}
