import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sola/domain/layout/reader_layout.dart';
import 'package:sola/domain/layout/reader_layout_engine.dart';
import 'package:sola/domain/layout/reader_viewport.dart';

void main() {
  const engine = ReaderLayoutEngine();

  ReaderViewport viewport(Size size) => ReaderViewport(
    displaySize: size,
    contentSize: size,
    safePadding: EdgeInsets.zero,
  );

  test('wide viewport chooses two-page layout', () {
    final layout = engine.choose(viewport: viewport(const Size(1200, 700)));

    expect(layout.mode, ReaderLayoutMode.twoPage);
    expect(layout.visiblePageCount, 2);
    expect(layout.renderConfig.columns, 2);
    expect(layout.pageSize.width, greaterThan(1));
    expect(layout.pageSize.height, greaterThan(1));
  });

  test('portrait viewport chooses one-page layout', () {
    final layout = engine.choose(viewport: viewport(const Size(700, 1000)));

    expect(layout.mode, ReaderLayoutMode.onePage);
    expect(layout.visiblePageCount, 1);
    expect(layout.renderConfig.columns, 2);
    expect(layout.pageSize, layout.displaySize);
  });

  test('tall viewport chooses half-page layout', () {
    final layout = engine.choose(viewport: viewport(const Size(420, 1100)));

    expect(layout.mode, ReaderLayoutMode.halfPage);
    expect(layout.visiblePageCount, 1);
    expect(layout.renderConfig.columns, 1);
    expect(layout.renderConfig.gutter, 0);
  });

  test('two-page mode renders the same two-column pages as one-page mode', () {
    final onePage = engine.choose(viewport: viewport(const Size(700, 1000)));
    final twoPage = engine.choose(viewport: viewport(const Size(1400, 1000)));

    expect(onePage.renderConfig.columns, 2);
    expect(twoPage.renderConfig.columns, 2);
    expect(twoPage.visiblePageCount, 2);
  });

  test('hysteresis keeps current mode near a boundary', () {
    final layout = engine.choose(
      viewport: viewport(const Size(930, 1000)),
      currentMode: ReaderLayoutMode.onePage,
    );

    expect(layout.mode, ReaderLayoutMode.onePage);
  });

  test('tiny viewport still produces positive sizes', () {
    final layout = engine.choose(viewport: viewport(const Size(1, 1)));

    expect(layout.displaySize.width, greaterThan(0));
    expect(layout.displaySize.height, greaterThan(0));
    expect(layout.pageSize.width, greaterThan(0));
    expect(layout.pageSize.height, greaterThan(0));
  });
}
