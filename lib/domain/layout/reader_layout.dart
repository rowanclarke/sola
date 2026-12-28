import 'dart:ui';

import 'package:sola/domain/rendering/page_render_config.dart';

enum ReaderLayoutMode {
  halfPage('half-page', 0.5),
  onePage('one-page', 1),
  twoPage('two-page', 2);

  final String label;

  /// How many rendered pages the mode's display area spans horizontally.
  final double pagesAcross;

  const ReaderLayoutMode(this.label, this.pagesAcross);
}

class ReaderLayout {
  final ReaderLayoutMode mode;
  final int visiblePageCount;
  final Offset imagePadding;
  final Size displaySize;
  final Size pageSize;
  final PageRenderConfig renderConfig;
  final double scale;

  const ReaderLayout({
    required this.mode,
    required this.visiblePageCount,
    required this.imagePadding,
    required this.displaySize,
    required this.pageSize,
    required this.renderConfig,
    required this.scale,
  });
}
