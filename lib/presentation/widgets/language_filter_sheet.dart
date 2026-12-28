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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.62,
      minChildSize: 0.35,
      maxChildSize: 0.92,
      builder: (context, controller) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _title,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: scheme.outlineVariant),
              Expanded(child: _list(controller)),
            ],
          ),
        );
      },
    );
  }

  String get _title => switch (_mode) {
    LanguageFilterSheetMode.language => 'Choose language',
    LanguageFilterSheetMode.dialect => 'Choose dialect',
    LanguageFilterSheetMode.script => 'Choose script',
  };

  Widget _list(ScrollController controller) {
    return switch (_mode) {
      LanguageFilterSheetMode.language => _languageList(controller),
      LanguageFilterSheetMode.dialect => _dialectList(controller),
      LanguageFilterSheetMode.script => _scriptList(controller),
    };
  }

  Widget _languageList(ScrollController controller) {
    return ListView(
      controller: controller,
      children: [
        for (final option in widget.setup.languageFilterOptions)
          _row(
            label: option.label,
            count: option.translationCount,
            selected: option.language == widget.setup.selectedFilterLanguage,
            onTap: () async {
              await widget.setup.selectFilterLanguage(option.language);
              if (!mounted) return;
              if (widget.setup.hasDialectOptions) {
                setState(() => _mode = LanguageFilterSheetMode.dialect);
              } else if (widget.setup.hasScriptOptions) {
                setState(() => _mode = LanguageFilterSheetMode.script);
              }
            },
          ),
      ],
    );
  }

  Widget _dialectList(ScrollController controller) {
    return ListView(
      controller: controller,
      children: [
        for (final option in widget.setup.dialectFilterOptions)
          _dialectRow(option),
      ],
    );
  }

  Widget _dialectRow(DialectFilterOption option) {
    return _row(
      label: option.label,
      count: option.translationCount,
      selected: option.region == widget.setup.selectedFilterRegion,
      onTap: () async {
        await widget.setup.selectFilterRegion(option.region);
        if (!mounted) return;
        if (widget.setup.hasScriptOptions) {
          setState(() => _mode = LanguageFilterSheetMode.script);
        }
      },
    );
  }

  Widget _scriptList(ScrollController controller) {
    return ListView(
      controller: controller,
      children: [
        for (final option in widget.setup.scriptFilterOptions)
          _scriptRow(option),
      ],
    );
  }

  Widget _scriptRow(ScriptFilterOption option) {
    return _row(
      label: option.label,
      count: option.translationCount,
      selected: option.script == widget.setup.selectedFilterScript,
      onTap: () => widget.setup.selectFilterScript(option.script),
    );
  }

  Widget _row({
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      title: Text(label),
      subtitle: Text('$count translations'),
      trailing: selected ? Icon(Icons.check, color: scheme.primary) : null,
      onTap: onTap,
    );
  }
}
