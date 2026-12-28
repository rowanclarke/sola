import 'package:flutter/material.dart';

import '../../domain/services/book_pages.dart';
import 'rendered_page_slot.dart';

int spreadStartForPage(int pageIndex) =>
    pageIndex.isEven ? pageIndex : pageIndex - 1;

int spreadCountForPages(int pageCount) => (pageCount / 2).ceil();

class TwoPageReader extends StatelessWidget {
  final BookPages book;
  final PageController controller;
  final Key pageViewKey;
  final Size pageSize;
  final double pageScale;
  final EdgeInsets pagePadding;
  final ValueChanged<int> onPageChanged;

  const TwoPageReader({
    super.key,
    required this.book,
    required this.controller,
    required this.pageViewKey,
    required this.pageSize,
    required this.pageScale,
    required this.pagePadding,
    required this.onPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: pagePadding,
      child: PageView.builder(
        key: pageViewKey,
        controller: controller,
        itemCount: spreadCountForPages(book.pageCount),
        onPageChanged: (spreadIndex) => onPageChanged(spreadIndex * 2),
        itemBuilder: (_, spreadIndex) {
          final left = spreadIndex * 2;
          final right = left + 1;
          return Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                RenderedPageSlot(
                  book: book,
                  index: left,
                  width: pageSize.width,
                  height: pageSize.height,
                  scale: pageScale,
                ),
                if (right < book.pageCount)
                  RenderedPageSlot(
                    book: book,
                    index: right,
                    width: pageSize.width,
                    height: pageSize.height,
                    scale: pageScale,
                  )
                else
                  SizedBox(
                    width: pageSize.width * pageScale,
                    height: pageSize.height * pageScale,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
