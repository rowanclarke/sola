import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sola/domain/rendering/page_render_config.dart';

void main() {
  test('cacheKey includes render-affecting values', () {
    const style = ReaderRenderStyle(
      cacheKey: 'style-test',
      fontFamily: 'TestFont',
      fontAsset: 'assets/test.ttf',
    );
    const config = PageRenderConfig(
      pageSize: Size(420, 720),
      columns: 2,
      gutter: 16,
      padding: Offset(12, 24),
      headerHeight: 144,
      dropCapPadding: 20,
      style: style,
    );

    expect(config.cacheKey, '420-720-c2-g16-p12x24-h144-d20-style-test');
  });

  test('cacheKey changes when columns change', () {
    const oneColumn = PageRenderConfig(
      pageSize: Size(420, 720),
      columns: 1,
      gutter: 0,
      headerHeight: 144,
      dropCapPadding: 20,
    );
    const twoColumn = PageRenderConfig(
      pageSize: Size(420, 720),
      columns: 2,
      gutter: 16,
      headerHeight: 144,
      dropCapPadding: 20,
    );

    expect(oneColumn.cacheKey, isNot(twoColumn.cacheKey));
  });

  test('cacheKey changes when padding changes', () {
    const unpadded = PageRenderConfig(
      pageSize: Size(420, 720),
      columns: 2,
      gutter: 16,
      headerHeight: 144,
      dropCapPadding: 20,
    );
    const padded = PageRenderConfig(
      pageSize: Size(420, 720),
      columns: 2,
      gutter: 16,
      padding: Offset(12, 12),
      headerHeight: 144,
      dropCapPadding: 20,
    );

    expect(unpadded.cacheKey, isNot(padded.cacheKey));
  });

  test('cacheKey changes when style changes', () {
    const config = PageRenderConfig(
      pageSize: Size(420, 720),
      columns: 2,
      gutter: 16,
      headerHeight: 144,
      dropCapPadding: 20,
    );
    const otherStyle = PageRenderConfig(
      pageSize: Size(420, 720),
      columns: 2,
      gutter: 16,
      headerHeight: 144,
      dropCapPadding: 20,
      style: ReaderRenderStyle(
        cacheKey: 'style-other',
        fontFamily: 'Other',
        fontAsset: 'assets/other.ttf',
      ),
    );

    expect(config.cacheKey, isNot(otherStyle.cacheKey));
  });
}
