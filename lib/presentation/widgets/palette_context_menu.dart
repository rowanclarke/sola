import 'package:flutter/material.dart';

class PaletteAction {
  final IconData icon;
  final String label;
  final VoidCallback onSelected;
  final bool Function()? disabledWhen;

  const PaletteAction({
    required this.icon,
    required this.label,
    required this.onSelected,
    this.disabledWhen,
  });

  bool get isDisabled => disabledWhen?.call() ?? false;
}

/// Swipe down anywhere on [child], slide to an action, and release to select.
class PaletteContextMenu extends StatefulWidget {
  final List<List<PaletteAction>> actions;
  final Widget child;

  /// Column placed on the horizontal center line. Defaults to the middle one.
  final int? center;

  const PaletteContextMenu({
    super.key,
    required this.actions,
    required this.child,
    this.center,
  });

  @override
  State<PaletteContextMenu> createState() => _PaletteContextMenuState();
}

class _Cell {
  final int row;
  final int col;
  final PaletteAction action;

  const _Cell(this.row, this.col, this.action);
}

class _PaletteContextMenuState extends State<PaletteContextMenu>
    with SingleTickerProviderStateMixin {
  static const double cellSize = 52;
  static const double spacing = 12;
  static const double extent = cellSize + spacing;
  static const double topInset = 100;
  static const double travel = topInset + extent + cellSize * 1.5;
  static const double _dragGain = 0.5;

  late final AnimationController _controller;
  double _progress = 0;
  late Offset _selection = _initialSelection;
  bool _closing = false;

  int get _columnCount => widget.actions.length;

  int get _rowCount => widget.actions.fold<int>(
    0,
    (max, column) => column.length > max ? column.length : max,
  );

  int get _center {
    final columns = _columnCount;
    if (columns == 0) return 0;
    return (widget.center ?? columns ~/ 2).clamp(0, columns - 1);
  }

  Offset get _initialSelection => Offset(_center.toDouble(), 0);

  Offset get _displaySelection => _closing
      ? Offset.lerp(_initialSelection, _selection, _progress)!
      : _selection;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 220),
          )
          ..addListener(() => setState(() => _progress = _controller.value))
          ..addStatusListener((status) {
            if (status == AnimationStatus.dismissed) _resetSelection();
          });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _resetSelection() {
    _selection = _initialSelection;
    _closing = false;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final maxCol = (_columnCount - 1).toDouble();
    final maxRow = (_rowCount - 1).toDouble();
    var verticalDelta = details.delta.dy;

    if (_closing) {
      _selection = _displaySelection;
      _closing = false;
    }

    final nextCol = (_selection.dx + details.delta.dx / extent * _dragGain)
        .clamp(0.0, maxCol);

    if (_controller.value < 1) {
      setState(() => _selection = Offset(nextCol, _selection.dy));
      if (verticalDelta <= 0) {
        _controller.value = (_controller.value + verticalDelta / travel).clamp(
          0.0,
          1.0,
        );
        return;
      }

      final neededToOpen = (1 - _controller.value) * travel;
      _controller.value = (_controller.value + verticalDelta / travel).clamp(
        0.0,
        1.0,
      );
      verticalDelta -= neededToOpen;
      if (verticalDelta <= 0) return;
    }

    final nextRow = (_selection.dy + verticalDelta / extent * _dragGain).clamp(
      0.0,
      maxRow,
    );
    setState(() => _selection = Offset(nextCol, nextRow));
  }

  void _handleDragEnd(DragEndDetails details) {
    if (_progress < 0.5) {
      _close();
      return;
    }

    final row = _selection.dy.round().clamp(0, _rowCount - 1);
    final col = _selection.dx.round().clamp(0, _columnCount - 1);
    final colActions = widget.actions[col];
    final action = row < colActions.length ? colActions[row] : null;

    _close();
    if (action != null && !action.isDisabled) action.onSelected();
  }

  void _close() {
    if (_controller.value == 0) {
      _resetSelection();
      return;
    }
    _closing = true;
    _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    if (_rowCount == 0 || _columnCount == 0) return widget.child;

    final scheme = Theme.of(context).colorScheme;
    final center = _center;
    final selection = _displaySelection;
    final selectedRow = selection.dy.round();
    final selectedCol = selection.dx.round();
    final cells = <_Cell>[
      for (var col = 0; col < widget.actions.length; col++)
        for (var row = 0; row < widget.actions[col].length; row++)
          _Cell(row, col, widget.actions[col][row]),
    ];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: _handleDragUpdate,
      onPanEnd: _handleDragEnd,
      onPanCancel: _close,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          final offscreenY = -(height / 2) - cellSize;
          final topRowY = topInset + cellSize / 2 - height / 2;

          return Stack(
            fit: StackFit.expand,
            children: [
              widget.child,
              IgnorePointer(
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    for (final cell in cells)
                      _buildCell(
                        cell,
                        scheme: scheme,
                        selection: selection,
                        center: center,
                        topRowY: topRowY,
                        offscreenY: offscreenY,
                        isSelected:
                            cell.row == selectedRow && cell.col == selectedCol,
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCell(
    _Cell cell, {
    required ColorScheme scheme,
    required Offset selection,
    required int center,
    required double topRowY,
    required double offscreenY,
    required bool isSelected,
  }) {
    final target = Offset(
      (cell.col - center) * extent,
      topRowY + cell.row * extent,
    );
    final origin = Offset(target.dx, offscreenY);
    final position = Offset.lerp(
      origin,
      target,
      Curves.easeOutCubic.transform(_progress),
    )!;
    final isDisabled = cell.action.isDisabled;
    final active = isSelected && !isDisabled;
    final fillColor = isDisabled
        ? scheme.onSurface.withValues(alpha: 0.12)
        : (active ? scheme.primary : scheme.surfaceContainerHighest);
    final iconColor = isDisabled
        ? scheme.onSurface.withValues(alpha: 0.38)
        : (active ? scheme.onPrimary : scheme.onSurfaceVariant);

    return Transform.translate(
      offset: position,
      child: Opacity(
        opacity: _progress,
        child: Semantics(
          label: cell.action.label,
          button: true,
          enabled: !isDisabled,
          child: Container(
            width: cellSize,
            height: cellSize,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(
                  alpha * (selection.dx - cell.col),
                  alpha * (selection.dy - cell.row),
                ),
                radius: 1.2,
                colors: [scheme.primaryContainer, scheme.surfaceContainer],
                stops: const [0.4, 1.0],
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected ? scheme.primary : Colors.transparent,
              ),
            ),
            child: Icon(cell.action.icon, size: 24),
          ),
        ),
      ),
    );
  }
}
