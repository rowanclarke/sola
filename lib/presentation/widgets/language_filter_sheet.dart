import 'package:flutter/material.dart';

import '../../data/repositories/language_repository.dart';
import '../viewmodels/translation_setup_viewmodel.dart';

enum LanguageFilterSheetMode { language, dialect, script }

class LanguageFilterSheet extends StatefulWidget {
  final TranslationSetupViewModel setup;
  final LanguageFilterSheetMode initialMode;

  const LanguageFilterSheet({
    super.key,
    required this.setup,
    required this.initialMode,
  });

  @override
  State<LanguageFilterSheet> createState() => _LanguageFilterSheetState();
}

class _LanguageFilterSheetState extends State<LanguageFilterSheet> {
  late LanguageFilterSheetMode _mode = widget.initialMode;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final height = MediaQuery.sizeOf(context).height * 0.72;
    return SizedBox(
      width: double.infinity,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          children: [
            _searchField(),
            Divider(height: 1, color: scheme.outlineVariant),
            Expanded(child: _list()),
          ],
        ),
      ),
    );
  }

  String get _searchHint => switch (_mode) {
    LanguageFilterSheetMode.language => 'Search language',
    LanguageFilterSheetMode.dialect => 'Search dialect',
    LanguageFilterSheetMode.script => 'Search script',
  };

  Widget _searchField() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      child: TextField(
        controller: _searchController,
        onChanged: (query) => setState(() => _query = query.toLowerCase()),
        decoration: InputDecoration(
          hintText: _searchHint,
          hintStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
          prefixIcon: Icon(
            Icons.search,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          filled: true,
          fillColor: scheme.surfaceContainerHighest,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: scheme.outlineVariant),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: scheme.outlineVariant),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: scheme.primary),
          ),
        ),
      ),
    );
  }

  Widget _list() {
    return switch (_mode) {
      LanguageFilterSheetMode.language => _languageList(),
      LanguageFilterSheetMode.dialect => _dialectList(),
      LanguageFilterSheetMode.script => _scriptList(),
    };
  }

  Widget _languageList() {
    final options = widget.setup.languageFilterOptions
        .where((option) => _matches(option.label))
        .toList();
    return ListView(
      children: [
        for (final option in options)
          _row(
            label: option.label,
            count: option.translationCount,
            onTap: () async {
              await widget.setup.selectFilterLanguage(option.language);
              if (!mounted) return;
              if (widget.setup.hasDialectOptions) {
                _setMode(LanguageFilterSheetMode.dialect);
              } else if (widget.setup.hasScriptOptions) {
                _setMode(LanguageFilterSheetMode.script);
              } else {
                Navigator.of(context).pop();
              }
            },
          ),
      ],
    );
  }

  Widget _dialectList() {
    final options = widget.setup.dialectFilterOptions
        .where((option) => _matches(option.label))
        .toList();
    return ListView(
      children: [for (final option in options) _dialectRow(option)],
    );
  }

  Widget _dialectRow(DialectFilterOption option) {
    return _row(
      label: option.label,
      count: option.translationCount,
      onTap: () async {
        await widget.setup.selectFilterRegion(option.region);
        if (!mounted) return;
        if (widget.setup.hasScriptOptions) {
          _setMode(LanguageFilterSheetMode.script);
        } else {
          Navigator.of(context).pop();
        }
      },
    );
  }

  Widget _scriptList() {
    final options = widget.setup.scriptFilterOptions
        .where((option) => _matches(option.label))
        .toList();
    return ListView(
      children: [for (final option in options) _scriptRow(option)],
    );
  }

  Widget _scriptRow(ScriptFilterOption option) {
    return _row(
      label: option.label,
      count: option.translationCount,
      onTap: () async {
        await widget.setup.selectFilterScript(option.script);
        if (mounted) Navigator.of(context).pop();
      },
    );
  }

  bool _matches(String label) =>
      _query.isEmpty || label.toLowerCase().contains(_query);

  void _setMode(LanguageFilterSheetMode mode) {
    _searchController.clear();
    setState(() {
      _mode = mode;
      _query = '';
    });
  }

  Widget _row({
    required String label,
    required int count,
    required Future<void> Function() onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      title: Text(label),
      subtitle: Text('$count translations'),
      trailing: Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
      onTap: onTap,
    );
  }
}
