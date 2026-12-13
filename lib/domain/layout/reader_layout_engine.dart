import 'dart:math' as math;
import 'dart:ui';

import 'package:sola/domain/layout/reader_layout.dart';
import 'package:sola/domain/layout/reader_viewport.dart';
import 'package:sola/domain/rendering/page_render_config.dart';

class ReaderLayoutEngine {
  static const double padFraction = 0.04;
  static const double minScale = 0.9;
  static const double hysteresis = 0.02;
  static const double pageGap = 16;
  static const double columnGutter = 16;
  static const double _epsilon = 1e-6;

  static const _modes = [
    ReaderLayoutMode.twoPage,
    ReaderLayoutMode.onePage,
    ReaderLayoutMode.halfPage,
  ];

  const ReaderLayoutEngine();

  ReaderLayout choose({
    required ReaderViewport viewport,
    ReaderLayoutMode? currentMode,
    ReaderRenderStyle style = ReaderRenderStyle.defaultStyle,
  }) {
    final reference = _referenceDimensions(viewport);
    final available = _availableContent(viewport.contentSize);
    final fit = _chooseFit(reference, available, currentMode);
    final displaySize = fit.scale > 1 ? reference.full(fit.mode) : fit.size;
    final visiblePageCount = fit.mode == ReaderLayoutMode.twoPage ? 2 : 1;
    final pageSize = fit.mode == ReaderLayoutMode.twoPage
        ? Size(
            math.max(1, (displaySize.width - pageGap) / 2),
            displaySize.height,
          )
        : displaySize;
    final columns = fit.mode == ReaderLayoutMode.halfPage ? 1 : 2;
    final gutter = columns == 1 ? 0.0 : columnGutter;

    return ReaderLayout(
      mode: fit.mode,
      visiblePageCount: visiblePageCount,
      displaySize: displaySize,
      pageSize: pageSize,
      renderConfig: PageRenderConfig(
        pageSize: pageSize,
        columns: columns,
        gutter: gutter,
        headerHeight: pageSize.height / 5,
        dropCapPadding: 20,
        style: style,
      ),
      scale: fit.scale,
    );
  }

  _ReferenceDimensions _referenceDimensions(ReaderViewport viewport) {
    final screen = viewport.orientedDisplaySize;
    final availableWidth = screen.width - viewport.safePadding.horizontal;
    final availableHeight = screen.height - viewport.safePadding.vertical;
    final pad = padFraction * math.min(availableWidth, availableHeight);
    return _ReferenceDimensions(
      Size(
        math.max(1, availableWidth - 2 * pad),
        math.max(1, availableHeight - 2 * pad),
      ),
    );
  }

  Size _availableContent(Size contentSize) {
    final pad = padFraction * math.min(contentSize.width, contentSize.height);
    return Size(
      math.max(1, contentSize.width - 2 * pad),
      math.max(1, contentSize.height - 2 * pad),
    );
  }

  _LayoutFit _chooseFit(
    _ReferenceDimensions reference,
    Size available,
    ReaderLayoutMode? currentMode,
  ) {
    final fits = [
      for (final mode in _modes) _fit(mode, reference, available),
    ];
    final ok = fits.where((fit) => fit.scale > minScale).toList();
    final best = ok.isNotEmpty
        ? ok.reduce((a, b) => b.scale < a.scale - _epsilon ? b : a)
        : fits.reduce((a, b) => b.scale > a.scale + _epsilon ? b : a);

    if (currentMode == null || best.mode == currentMode) return best;

    final current = fits.firstWhere((fit) => fit.mode == currentMode);
    final tie = (best.scale - current.scale).abs() <= _epsilon;
    final stillGood = current.scale > minScale - hysteresis;
    final notClearlyWorse = best.scale >= current.scale - hysteresis;
    return !tie && stillGood && notClearlyWorse ? current : best;
  }

  _LayoutFit _fit(
    ReaderLayoutMode mode,
    _ReferenceDimensions reference,
    Size available,
  ) {
    final heightIfWidthFilled =
        available.width / mode.pagesAcross * reference.pageRatio;
    final widthIfHeightFilled =
        available.height / reference.pageRatio * mode.pagesAcross;
    final size = heightIfWidthFilled <= available.height
        ? Size(available.width, heightIfWidthFilled)
        : Size(widthIfHeightFilled, available.height);
    return _LayoutFit(
      mode: mode,
      size: size,
      scale: size.width / reference.full(mode).width,
    );
  }
}

class _ReferenceDimensions {
  final Size size;
  late final double basePagesAcross;
  late final double pageRatio;

  _ReferenceDimensions(this.size) {
    final aspect = size.height / size.width;
    basePagesAcross = aspect < 1 ? 2 : (aspect < 2 ? 1 : 0.5);
    pageRatio = aspect * basePagesAcross;
  }

  double get pageWidth => size.width / basePagesAcross;

  Size full(ReaderLayoutMode mode) =>
      Size(mode.pagesAcross * pageWidth, size.height);
}

class _LayoutFit {
  final ReaderLayoutMode mode;
  final Size size;
  final double scale;

  const _LayoutFit({
    required this.mode,
    required this.size,
    required this.scale,
  });
}
