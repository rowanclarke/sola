import 'package:flutter_test/flutter_test.dart';
import 'package:sola/presentation/widgets/two_page_reader.dart';

void main() {
  test('spreadStartForPage returns the left page of the spread', () {
    expect(spreadStartForPage(0), 0);
    expect(spreadStartForPage(1), 0);
    expect(spreadStartForPage(2), 2);
    expect(spreadStartForPage(5), 4);
  });

  test('spreadCountForPages rounds up odd page counts', () {
    expect(spreadCountForPages(0), 0);
    expect(spreadCountForPages(1), 1);
    expect(spreadCountForPages(2), 1);
    expect(spreadCountForPages(3), 2);
  });
}
