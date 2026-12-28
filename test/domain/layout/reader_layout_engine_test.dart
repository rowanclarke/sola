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
    expect(layout.imagePadding, const Offset(28, 28));
    expect(layout.pageSize, layout.displaySize);
    expect(layout.pageSize, const Size(644, 944));
  });

  test('tall viewport chooses half-page layout', () {
    final layout = engine.choose(viewport: viewport(const Size(420, 1100)));

    expect(layout.mode, ReaderLayoutMode.halfPage);
    expect(layout.visiblePageCount, 1);
    expect(layout.renderConfig.columns, 1);
    expect(layout.renderConfig.gutter, 0);
  });

  test('render config includes reader padding', () {
    final layout = engine.choose(viewport: viewport(const Size(1000, 500)));

    expect(layout.imagePadding, const Offset(20, 20));
    expect(layout.renderConfig.padding.dx, closeTo(18.4, 0.0001));
    expect(layout.renderConfig.padding.dy, closeTo(18.4, 0.0001));
    expect(layout.pageSize, const Size(480, 460));
  });

  test('two-page mode requests the same page render as one-page mode', () {
    const displaySize = Size(1400, 1000);
    final onePage = engine.choose(
      viewport: const ReaderViewport(
        displaySize: displaySize,
        contentSize: Size(700, 1000),
        safePadding: EdgeInsets.zero,
      ),
    );
    final twoPage = engine.choose(
      viewport: const ReaderViewport(
        displaySize: displaySize,
        contentSize: displaySize,
        safePadding: EdgeInsets.zero,
      ),
    );

    expect(onePage.mode, ReaderLayoutMode.onePage);
    expect(twoPage.mode, ReaderLayoutMode.twoPage);
    expect(onePage.renderConfig.columns, 2);
    expect(twoPage.renderConfig.columns, 2);
    expect(twoPage.renderConfig.cacheKey, onePage.renderConfig.cacheKey);
    expect(twoPage.pageSize, onePage.pageSize);
    expect(twoPage.visiblePageCount, 2);
    expect(twoPage.displaySize.width, twoPage.pageSize.width * 2);
    expect(twoPage.displaySize.height, twoPage.pageSize.height);
  });

  test('half-page mode requests a half-page render', () {
    final halfPage = engine.choose(viewport: viewport(const Size(420, 1100)));
    final onePage = engine.choose(
      viewport: const ReaderViewport(
        displaySize: Size(420, 1100),
        contentSize: Size(840, 1100),
        safePadding: EdgeInsets.zero,
      ),
    );

    expect(halfPage.mode, ReaderLayoutMode.halfPage);
    expect(onePage.mode, ReaderLayoutMode.onePage);
    expect(halfPage.renderConfig.columns, 1);
    expect(
      halfPage.renderConfig.cacheKey,
      isNot(onePage.renderConfig.cacheKey),
    );
  });

  test('resize keeps render dimensions and changes only visual scale', () {
    final full = engine.choose(viewport: viewport(const Size(1200, 700)));
    final resized = engine.choose(
      viewport: const ReaderViewport(
        displaySize: Size(1200, 700),
        contentSize: Size(1080, 630),
        safePadding: EdgeInsets.zero,
      ),
      currentMode: full.mode,
    );

    expect(resized.mode, full.mode);
    expect(resized.pageSize, full.pageSize);
    expect(resized.renderConfig.cacheKey, full.renderConfig.cacheKey);
    expect(resized.scale, closeTo(0.9, 0.0001));
    expect(
      resized.displaySize.width,
      closeTo(full.displaySize.width * 0.9, 0.1),
    );
    expect(
      resized.displaySize.height,
      closeTo(full.displaySize.height * 0.9, 0.1),
    );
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
