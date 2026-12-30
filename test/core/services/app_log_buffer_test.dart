import 'package:flutter_test/flutter_test.dart';
import 'package:sola/core/services/app_log_buffer.dart';

void main() {
  tearDown(AppLogBuffer.clear);

  test('keeps the last requested log lines', () {
    AppLogBuffer.add('one\ntwo');
    AppLogBuffer.add('three');

    expect(AppLogBuffer.lastLines(2), 'two\nthree');
  });
}
