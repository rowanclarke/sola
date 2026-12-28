import 'package:flutter/material.dart';

import '../../core/models/page_model.dart';
import '../../domain/services/book_pages.dart';
import 'page_view_widget.dart';

/// Holds one page for exactly as long as Flutter keeps its widget alive.
///
/// PageView builds the pages around the current one and disposes them once they
/// scroll out of range. That disposal is the signal that the rendered page can
/// go, so the slot pins its page on the way in and hands it back on the way
/// out — [BookPages] then keeps a few of the released ones and drops the rest.
class RenderedPageSlot extends StatefulWidget {
  final BookPages book;
  final int index;
  final double width;
  final double height;
  final double scale;

  const RenderedPageSlot({
    super.key,
    required this.book,
    required this.index,
    required this.width,
    required this.height,
    required this.scale,
  });

  @override
  State<RenderedPageSlot> createState() => _RenderedPageSlotState();
}

class _RenderedPageSlotState extends State<RenderedPageSlot> {
  late PageModel _page;

  @override
  void initState() {
    super.initState();
    _page = _acquire(widget.book, widget.index);
  }

  @override
  void didUpdateWidget(RenderedPageSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book != widget.book || oldWidget.index != widget.index) {
      oldWidget.book.release(oldWidget.index);
      _page = _acquire(widget.book, widget.index);
    }
  }

  PageModel _acquire(BookPages book, int index) {
    book.retain(index);
    final page = book.page(index);
    // Whichever way this page was reached, the next swipe is one either side.
    book.prefetchAround(index);
    return page;
  }

  @override
  void dispose() {
    widget.book.release(widget.index);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageViewWidget(
      page: _page,
      width: widget.width,
      height: widget.height,
      scale: widget.scale,
    );
  }
}
