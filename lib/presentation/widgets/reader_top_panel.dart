import 'package:flutter/material.dart';

import '../viewmodels/search_viewmodel.dart';

/// Search overlay opened from the reader palette.
class ReaderTopPanel extends StatefulWidget {
  final SearchViewModel? searchViewModel;
  final void Function(String bookId, int page)? onResultTap;

  const ReaderTopPanel({super.key, this.searchViewModel, this.onResultTap});

  @override
  ReaderTopPanelState createState() => ReaderTopPanelState();
}

class ReaderTopPanelState extends State<ReaderTopPanel> {
  static const double textFieldHeight = 48;
  static const double panelHeight = textFieldHeight + 18;

  bool _isOpen = false;
  String _query = '';

  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  SearchViewModel? get _searchVm => widget.searchViewModel;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
    _searchVm?.addListener(_onSearchChanged);
  }

  @override
  void didUpdateWidget(ReaderTopPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchViewModel != widget.searchViewModel) {
      oldWidget.searchViewModel?.removeListener(_onSearchChanged);
      widget.searchViewModel?.addListener(_onSearchChanged);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _searchVm?.removeListener(_onSearchChanged);
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  void _onFocusChange() {
    if (!_focusNode.hasFocus && _isOpen) {
      _dismiss();
    }
  }

  void openSearch() => _focusSearch();

  void _focusSearch() {
    setState(() {
      _isOpen = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  void _dismiss() {
    if (!_isOpen) return;
    _textController.clear();
    _query = '';
    _searchVm?.clearSearch();
    setState(() {
      _isOpen = false;
    });
    _focusNode.unfocus();
  }

  bool get isFocused => _isOpen;

  bool get _hasResults => _searchVm != null && _searchVm!.results.isNotEmpty;

  bool get _hasError => _searchVm != null && _searchVm!.error != null;

  bool get _showResults =>
      _isOpen &&
      (_hasResults || _hasError || (_searchVm?.isSearching ?? false));

  @override
  Widget build(BuildContext context) {
    if (!_isOpen) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    // Counts as part of the text field for "tap outside" purposes. Without
    // this, a pointer down on a result row unfocuses the field first, which
    // dismisses the panel and tears the row out of the tree before its tap
    // resolves — so the tap is silently lost. (Only bites where the framework
    // drops focus on tap-out: desktop, and mouse/stylus input on mobile.)
    return TextFieldTapRegion(
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: panelHeight,
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(
                  bottom: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: textFieldHeight,
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          border: Border.all(color: scheme.outlineVariant),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        child: TextField(
                          controller: _textController,
                          focusNode: _focusNode,
                          textAlignVertical: TextAlignVertical.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: scheme.onSurface,
                          ),
                          decoration: InputDecoration(
                            hintText: (_searchVm?.isModelLoading ?? false)
                                ? 'Loading...'
                                : 'Go to...',
                            hintStyle: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 14,
                            ),
                            prefixIcon: Icon(
                              Icons.search,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                            suffixIcon: _query.isNotEmpty
                                ? IconButton(
                                    icon: Icon(
                                      Icons.close,
                                      size: 16,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                    onPressed: () {
                                      _textController.clear();
                                      setState(() => _query = '');
                                      _searchVm?.clearSearch();
                                    },
                                  )
                                : null,
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                            isDense: true,
                          ),
                          onChanged: (query) {
                            setState(() => _query = query);
                            _searchVm?.onQueryChanged(query);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // === Search loading indicator ===
            if (_isOpen && (_searchVm?.isSearching ?? false))
              Container(
                color: scheme.surface,
                child: LinearProgressIndicator(
                  minHeight: 1.5,
                  color: scheme.primary,
                  backgroundColor: scheme.outlineVariant,
                ),
              ),

            // === Search results section ===
            if (_showResults) _buildResultsSection(),
          ],
        ),
      ),
    );
  }

  Widget _buildResultsSection() {
    final vm = _searchVm!;
    final scheme = Theme.of(context).colorScheme;

    // Error state
    if (vm.error != null) {
      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Text(
          vm.error!,
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
      );
    }

    // Empty results (search completed, no results)
    if (vm.results.isEmpty && !vm.isSearching) {
      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text(
            'NO RESULTS',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 10,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    // Results list (max 5 visible)
    final resultCount = vm.results.length.clamp(0, 5);
    if (resultCount == 0) return const SizedBox.shrink();

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < resultCount; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Divider(
                  height: 0.5,
                  thickness: 0.5,
                  color: scheme.outlineVariant,
                ),
              ),
            SizedBox(
              height: 44,
              child: InkWell(
                splashColor: scheme.surfaceContainerHighest,
                highlightColor: scheme.surfaceContainerHighest,
                onTap: () {
                  final result = vm.results[i];
                  widget.onResultTap?.call(
                    result.index.book,
                    result.index.page,
                  );
                  _dismiss();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          vm.results[i].index.reference,
                          style: TextStyle(
                            fontFamily: 'AveriaSerifLibre',
                            fontSize: 14,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      Text(
                        'pg ${vm.results[i].index.page + 1}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right,
                        size: 14,
                        color: scheme.outlineVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
