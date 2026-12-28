import 'package:flutter/material.dart';

import '../../domain/services/book_pages.dart';
import 'rendered_page_slot.dart';

class SinglePageReader extends StatelessWidget {
  final BookPages book;
  final PageController controller;
  final Key pageViewKey;
  final Size pageSize;
  final double pageScale;
  final EdgeInsets pagePadding;
  final ValueChanged<int> onPageChanged;

  const SinglePageReader({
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
        itemCount: book.pageCount,
        onPageChanged: onPageChanged,
        itemBuilder: (_, i) => Center(
          child: RenderedPageSlot(
            book: book,
            index: i,
            width: pageSize.width,
            height: pageSize.height,
            scale: pageScale,
          ),
        ),
      ),
    );
  }
}
