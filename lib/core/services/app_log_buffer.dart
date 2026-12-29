import 'dart:math' as math;

import 'package:flutter/foundation.dart';

class AppLogBuffer {
  static const _maxLines = 300;
  static final List<String> _lines = [];
  static DebugPrintCallback? _previousDebugPrint;

  static void install() {
    if (_previousDebugPrint != null) return;

    _previousDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      add(message);
      _previousDebugPrint?.call(message, wrapWidth: wrapWidth);
    };
  }

  static void add(String? message) {
    if (message == null || message.isEmpty) return;
    _lines.addAll(message.split('\n'));
    if (_lines.length > _maxLines) {
      _lines.removeRange(0, _lines.length - _maxLines);
    }
  }

  static String lastLines([int count = 100]) {
    final start = math.max(0, _lines.length - count);
    return _lines.skip(start).join('\n');
  }

  @visibleForTesting
  static void clear() => _lines.clear();
}
