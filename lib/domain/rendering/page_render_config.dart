import 'dart:ui';

class ReaderRenderStyle {
  final String cacheKey;
  final String fontFamily;
  final String fontAsset;

  const ReaderRenderStyle({
    required this.cacheKey,
    required this.fontFamily,
    required this.fontAsset,
  });

  static const defaultStyle = ReaderRenderStyle(
    cacheKey: 'style-default-v1',
    fontFamily: 'AveriaSerifLibre',
    fontAsset: 'assets/fonts/AveriaSerifLibre-Regular.ttf',
  );
}

class PageRenderConfig {
  final Size pageSize;
  final int columns;
  final double gutter;
  final Offset padding;
  final double headerHeight;
  final double dropCapPadding;
  final ReaderRenderStyle style;

  const PageRenderConfig({
    required this.pageSize,
    required this.columns,
    required this.gutter,
    this.padding = Offset.zero,
    required this.headerHeight,
    required this.dropCapPadding,
    this.style = ReaderRenderStyle.defaultStyle,
  });

  factory PageRenderConfig.currentReader(double width, double height) {
    return PageRenderConfig(
      pageSize: Size(width, height),
      columns: 2,
      gutter: 16,
      padding: Offset.zero,
      headerHeight: height / 5,
      dropCapPadding: 20,
    );
  }

  String get cacheKey => [
    pageSize.width.toInt(),
    pageSize.height.toInt(),
    'c$columns',
    'g${gutter.toInt()}',
    'p${padding.dx.toInt()}x${padding.dy.toInt()}',
    'h${headerHeight.toInt()}',
    'd${dropCapPadding.toInt()}',
    style.cacheKey,
  ].join('-');
}
