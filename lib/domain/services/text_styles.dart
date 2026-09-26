import 'dart:ui' show Color;

import 'package:flutter/painting.dart'
    show FontWeight, TextBaseline, TextDecoration, TextStyle;
import 'package:rust/rust.dart' as rust;

/// The styles the renderer is registered with.
///
/// This is the source of truth. Everything else here is derived from it, and
/// the fingerprint of these values is what a cached width table is keyed by.
const defaultStyles = [
  (rust.Style.NORMAL, TextStyle(fontFamily: 'AveriaSerifLibre', fontSize: 16, height: 1.5, letterSpacing: 0, wordSpacing: 0)),
  (rust.Style.HEADER, TextStyle(fontFamily: 'AveriaSerifLibre', fontSize: 24, height: 1.0, letterSpacing: 0, wordSpacing: 0)),
  (rust.Style.VERSE, TextStyle(fontFamily: 'AveriaSerifLibre', fontSize: 10, height: 1.0, letterSpacing: 0, wordSpacing: 0)),
  (rust.Style.CHAPTER, TextStyle(fontFamily: 'AveriaSerifLibre', fontSize: 48, height: 1.0, letterSpacing: 0, wordSpacing: 0)),
  (rust.Style.WORD, TextStyle(fontFamily: 'AveriaSerifLibre', fontSize: 16, height: 1.5, letterSpacing: 0, wordSpacing: 0, decoration: TextDecoration.underline)),
  (rust.Style.CALLER, TextStyle(fontFamily: 'AveriaSerifLibre', fontSize: 10, height: 1.0, letterSpacing: 0, wordSpacing: 0)),
  (rust.Style.FOOTNOTE, TextStyle(fontFamily: 'AveriaSerifLibre', fontSize: 12, height: 1.5, letterSpacing: 0, wordSpacing: 0)),
  (rust.Style.CROSSREF, TextStyle(fontFamily: 'AveriaSerifLibre', fontSize: 12, height: 1.5, letterSpacing: 0, wordSpacing: 0)),
];

/// How each style is *measured*.
///
/// Deliberately not [paintedStyles]. The Rust renderer shaped through
/// `Renderer::get_style`, which set only family, size, height and letter/word
/// spacing -- no weight and no decoration. Measuring at `w700` instead would
/// shift every advance width and move line breaks, so this reproduces that
/// exact set. The 0.010px agreement with `skia-safe` was measured against
/// precisely these fields.
final Map<rust.Style, TextStyle> measuredStyles = {
  for (final (style, base) in defaultStyles)
    style: TextStyle(
      fontFamily: base.fontFamily,
      fontSize: base.fontSize,
      height: base.height,
      letterSpacing: base.letterSpacing,
      wordSpacing: base.wordSpacing,
    ),
};

/// How each style is *painted*.
///
/// The renderer used to hand back a resolved style with every fragment, built
/// from the C struct it was registered with. That round trip dropped everything
/// the struct has no field for and added these back on the way out, so the
/// painted style was never quite the one in [defaultStyles]. Now that styles
/// are resolved here, that has to be reproduced exactly -- the weight in
/// particular, which nothing in [defaultStyles] sets.
final Map<rust.Style, TextStyle> paintedStyles = {
  for (final (style, base) in defaultStyles)
    style: TextStyle(
      fontFamily: base.fontFamily,
      fontSize: base.fontSize,
      fontWeight: FontWeight.w700,
      height: base.height,
      letterSpacing: base.letterSpacing,
      wordSpacing: base.wordSpacing,
      textBaseline: TextBaseline.alphabetic,
      decoration: base.decoration == TextDecoration.underline
          ? TextDecoration.underline
          : null,
      // Deliberately no colour: the reader supplies it per theme.
      decorationColor: base.decoration == TextDecoration.underline
          ? const Color(0xFF71717A)
          : null,
    ),
};
