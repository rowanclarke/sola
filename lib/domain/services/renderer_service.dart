import 'package:flutter/foundation.dart';
import 'dart:typed_data';

import 'package:rust/rust.dart' as rust;

import 'text_styles.dart';

void registerDefaultStyles(rust.RendererHandle renderer) {
  for (final (style, textStyle) in defaultStyles) {
    rust.registerStyle(renderer, style, textStyle);
  }
}

/// Turns rendered bytes back into something paintable.
///
/// Holds no Rust handle: materializing a page and reading a book title are both
/// pure functions of the bytes. Laying out is the render worker's job, and it
/// owns its own renderer.
class RendererService {
  /// Materializes one page from its own segment of a book's `pages` file.
  List<rust.Text> pageFromBytes(Uint8List bytes) {
    return rust.pageFragments(bytes).map((fragment) {
      final base = paintedStyles[fragment.style]!;
      return rust.Text(
        fragment.text,
        fragment.rect,
        fragment.wordSpacing == 0
            ? base
            : base.copyWith(
                wordSpacing: (base.wordSpacing ?? 0) + fragment.wordSpacing,
              ),
      );
    }).toList();
  }

  String getBookTitle(Uint8List indicesBytes) {
    return rust.indicesBookTitle(indicesBytes);
  }
}
