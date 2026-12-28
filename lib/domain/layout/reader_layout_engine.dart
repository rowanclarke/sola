import 'dart:math' as math;
import 'dart:ui';

import 'package:sola/domain/layout/reader_layout.dart';
import 'package:sola/domain/layout/reader_viewport.dart';
import 'package:sola/domain/rendering/page_render_config.dart';

class ReaderLayoutEngine {
  static const double imagePadFraction = 0.04;
  static const double renderPadFraction = 0.04;
  static const double minScale = 0.9;
  static const double hysteresis = 0.02;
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
    final referenceBounds = _safeDisplaySize(viewport);
    final referenceImagePadding = _paddingFor(
      referenceBounds,
      imagePadFraction,
    );
    final referenceImageSize = _inset(referenceBounds, referenceImagePadding);
    final renderPadding = _paddingFor(referenceImageSize, renderPadFraction);
    final reference = _ReferenceDimensions(referenceImageSize);
    final imagePadding = _paddingFor(viewport.contentSize, imagePadFraction);
    final available = Size(
      math.max(1, viewport.contentSize.width - 2 * imagePadding.dx),
      math.max(1, viewport.contentSize.height - 2 * imagePadding.dy),
    );
    final fit = _chooseFit(reference, available, currentMode);
    final scale = math.min(1.0, fit.scale);
    final renderPageMode = fit.mode == ReaderLayoutMode.halfPage
        ? ReaderLayoutMode.halfPage
        : ReaderLayoutMode.onePage;
    final visiblePageCount = fit.mode == ReaderLayoutMode.twoPage ? 2 : 1;
    final pageSize = reference.full(renderPageMode);
    final displaySize = Size(
      pageSize.width * visiblePageCount * scale,
      pageSize.height * scale,
    );
    final columns = renderPageMode == ReaderLayoutMode.halfPage ? 1 : 2;
    final gutter = columns == 1 ? 0.0 : columnGutter;

    return ReaderLayout(
      mode: fit.mode,
      visiblePageCount: visiblePageCount,
      imagePadding: imagePadding,
      displaySize: displaySize,
      pageSize: pageSize,
      renderConfig: PageRenderConfig(
        pageSize: pageSize,
        columns: columns,
        gutter: gutter,
        padding: renderPadding,
        headerHeight: pageSize.height / 5,
        dropCapPadding: 20,
        style: style,
      ),
      scale: scale,
    );
  }

  Size _safeDisplaySize(ReaderViewport viewport) {
    final screen = viewport.orientedDisplaySize;
    final availableWidth = screen.width - viewport.safePadding.horizontal;
    final availableHeight = screen.height - viewport.safePadding.vertical;
    return Size(math.max(1, availableWidth), math.max(1, availableHeight));
  }

  Size _inset(Size size, Offset padding) {
    return Size(
      math.max(1, size.width - 2 * padding.dx),
      math.max(1, size.height - 2 * padding.dy),
    );
  }

  Offset _paddingFor(Size size, double fraction) {
    final pad = fraction * math.min(size.width, size.height);
    return Offset(pad, pad);
  }

  _LayoutFit _chooseFit(
    _ReferenceDimensions reference,
    Size available,
    ReaderLayoutMode? currentMode,
  ) {
    final fits = [for (final mode in _modes) _fit(mode, reference, available)];
    final ok = fits.where((fit) => fit.scale >= minScale - _epsilon).toList();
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
    final full = reference.full(mode);
    final scale = math.min(
      available.width / full.width,
      available.height / full.height,
    );
    return _LayoutFit(mode: mode, scale: scale);
  }
}

class _ReferenceDimensions {
  final Size size;
  late final double basePagesAcross;
  late final double pageWidth;

  _ReferenceDimensions(this.size) {
    final aspect = size.height / size.width;
    basePagesAcross = aspect < 1 ? 2 : (aspect < 2 ? 1 : 0.5);
    pageWidth = math.max(1, size.width / basePagesAcross);
  }

  Size full(ReaderLayoutMode mode) =>
      Size(mode.pagesAcross * pageWidth, size.height);
}

class _LayoutFit {
  final ReaderLayoutMode mode;
  final double scale;

  const _LayoutFit({required this.mode, required this.scale});
}
