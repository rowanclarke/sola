import 'package:flutter/painting.dart';

class ReaderViewport {
  final Size displaySize;
  final Size contentSize;
  final EdgeInsets safePadding;
  final bool followsOrientation;

  const ReaderViewport({
    required this.displaySize,
    required this.contentSize,
    required this.safePadding,
    this.followsOrientation = false,
  });

  Size get orientedDisplaySize {
    if (!followsOrientation) return displaySize;
    final long = displaySize.width > displaySize.height
        ? displaySize.width
        : displaySize.height;
    final short = displaySize.width > displaySize.height
        ? displaySize.height
        : displaySize.width;
    return contentSize.width > contentSize.height
        ? Size(long, short)
        : Size(short, long);
  }
}
