import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_routes.dart';
import '../../core/models/translation.dart';
import '../viewmodels/reader_viewmodel.dart';
import '../viewmodels/search_viewmodel.dart';
import '../viewmodels/translation_setup_viewmodel.dart';
import '../viewmodels/translations_viewmodel.dart';
import '../widgets/language_filter_sheet.dart';
import '../widgets/selectable_list_row.dart';
import 'settings_screen.dart' show SettingsHeader;

class TranslationScreen extends StatefulWidget {
  const TranslationScreen({super.key});

  @override
  State<TranslationScreen> createState() => _TranslationScreenState();
}

class _TranslationScreenState extends State<TranslationScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final setup = context.read<TranslationSetupViewModel>();
      await setup.goToTranslationStep();
      if (mounted) context.read<TranslationsViewModel>().load();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SettingsHeader(title: 'Select Translation'),
            Divider(height: 1, color: scheme.outlineVariant),
            _buildSearch(),
            Expanded(
              child:
                  Consumer2<TranslationsViewModel, TranslationSetupViewModel>(
                    builder: (context, translations, setup, _) {
                      final downloaded = _filteredDownloaded(
                        translations,
                        setup,
                      );
                      final downloadedIds = {for (final t in downloaded) t.id};
                      final available = [
                        for (final t in setup.filteredTranslations)
                          if (!downloadedIds.contains(t.id) &&
                              setup.getDownloadState(t.id) !=
                                  DownloadState.serializing)
                            t,
                      ];

                      if (translations.isLoading && downloaded.isEmpty) {
                        return const Center(child: CircularProgressIndicator());
                      }

                      return ListView(
                        children: [
                          _sectionTitle('Downloaded Translations'),
                          if (downloaded.isEmpty)
                            _emptyRow('No downloaded translations')
                          else
                            for (final translation in downloaded)
                              _downloadedRow(translations, setup, translation),
                          _availableHeader(),
                          _filterTags(setup),
                          if (available.isEmpty)
                            _emptyRow('No translations with these filters')
                          else
                            for (final translation in available)
                              _availableRow(setup, translation),
                        ],
                      );
                    },
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearch() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: TextField(
        controller: _searchController,
        onChanged: (query) {
          setState(() => _query = query);
          context.read<TranslationSetupViewModel>().searchTranslations(query);
        },
        decoration: InputDecoration(
          hintText: 'Search translations...',
          hintStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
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
                    _searchController.clear();
                    setState(() => _query = '');
                    context
                        .read<TranslationSetupViewModel>()
                        .searchTranslations('');
                  },
                )
              : null,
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

  Widget _sectionTitle(String title) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: scheme.onSurfaceVariant,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _availableHeader() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Text(
        'AVAILABLE TRANSLATIONS',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: scheme.onSurfaceVariant,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _filterTags(TranslationSetupViewModel setup) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.filter_list, size: 18, color: scheme.onSurfaceVariant),
          _filterTag(
            label: setup.selectedLanguageLabel,
            state: FilterTagState.enabled,
            trailing: Icons.arrow_drop_down,
            onTap: () => _showLanguageFilterSheet(
              setup,
              LanguageFilterSheetMode.language,
            ),
          ),
          if (setup.hasDialectOptions)
            _filterTag(
              label: setup.selectedDialectLabel,
              state: setup.selectedFilterRegion == null
                  ? FilterTagState.disabled
                  : FilterTagState.enabled,
              trailing: Icons.arrow_drop_down,
              onTap: () => _showLanguageFilterSheet(
                setup,
                LanguageFilterSheetMode.dialect,
              ),
            ),
          if (setup.hasScriptOptions)
            _filterTag(
              label: setup.selectedScriptLabel,
              state: setup.selectedFilterScript == null
                  ? FilterTagState.disabled
                  : FilterTagState.enabled,
              trailing: Icons.arrow_drop_down,
              onTap: () => _showLanguageFilterSheet(
                setup,
                LanguageFilterSheetMode.script,
              ),
            ),
          _filterTag(
            label: 'OT',
            state: setup.collectionFilters[BibleCollection.ot]!,
            onTap: () => setup.cycleCollectionFilter(BibleCollection.ot),
          ),
          _filterTag(
            label: 'NT',
            state: setup.collectionFilters[BibleCollection.nt]!,
            onTap: () => setup.cycleCollectionFilter(BibleCollection.nt),
          ),
          _filterTag(
            label: 'DC',
            state: setup.collectionFilters[BibleCollection.dc]!,
            onTap: () => setup.cycleCollectionFilter(BibleCollection.dc),
          ),
        ],
      ),
    );
  }

  Future<void> _showLanguageFilterSheet(
    TranslationSetupViewModel setup,
    LanguageFilterSheetMode mode,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: BoxConstraints(
        minWidth: MediaQuery.sizeOf(context).width,
        maxWidth: MediaQuery.sizeOf(context).width,
      ),
      builder: (_) => ChangeNotifierProvider.value(
        value: setup,
        child: Consumer<TranslationSetupViewModel>(
          builder: (context, setup, _) =>
              LanguageFilterSheet(setup: setup, initialMode: mode),
        ),
      ),
    );
  }

  Widget _filterTag({
    required String label,
    required FilterTagState state,
    required VoidCallback onTap,
    IconData? trailing,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final selected = state == FilterTagState.enabled;
    final exclusive = state == FilterTagState.exclusive;
    final foreground = selected
        ? scheme.primary
        : exclusive
        ? scheme.error
        : scheme.onSurface;
    final background = selected
        ? scheme.primary.withAlpha(31)
        : exclusive
        ? scheme.error.withAlpha(31)
        : Colors.transparent;
    final border = selected
        ? scheme.primary
        : exclusive
        ? scheme.error
        : scheme.outlineVariant;
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        side: BorderSide(color: border),
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.only(left: 12, right: 12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          if (trailing != null) ...[
            const SizedBox(width: 4),
            Icon(trailing, size: 16),
          ],
        ],
      ),
    );
  }

  Widget _downloadedRow(
    TranslationsViewModel vm,
    TranslationSetupViewModel setup,
    Translation translation,
  ) {
    final isCurrent = translation.id == vm.currentId;
    final state = setup.getDownloadState(translation.id);
    return SelectableListRow(
      leading: _translationIcon(isCurrent),
      title: translation.title,
      subtitle: translation.description,
      isSelected: isCurrent,
      onTap: state == DownloadState.serializing
          ? null
          : () => _selectDownloaded(vm, translation.id),
      trailing: _downloadTrailing(setup, state),
      progress: state == DownloadState.serializing
          ? setup.getDownloadProgress(translation.id)
          : null,
    );
  }

  Widget _availableRow(TranslationSetupViewModel vm, Translation translation) {
    final state = vm.getDownloadState(translation.id);
    return SelectableListRow(
      leading: _translationIcon(false),
      title: translation.title,
      subtitle: translation.description,
      trailing: _availableTrailing(vm, translation, state),
      progress: state == DownloadState.downloading
          ? vm.getDownloadProgress(translation.id)
          : null,
    );
  }

  Widget? _downloadTrailing(TranslationSetupViewModel vm, DownloadState state) {
    if (state == DownloadState.serializing) {
      return _cancelButton(vm);
    }
    return Icon(
      Icons.chevron_right,
      size: 20,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
  }

  Widget? _availableTrailing(
    TranslationSetupViewModel vm,
    Translation translation,
    DownloadState state,
  ) {
    if (state == DownloadState.downloading) {
      return _cancelButton(vm);
    }
    return _downloadButton(vm, translation);
  }

  Widget _cancelButton(TranslationSetupViewModel vm) {
    return IconButton(
      icon: Icon(
        Icons.close,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      visualDensity: VisualDensity.compact,
      onPressed: vm.cancelTranslation,
    );
  }

  Widget _downloadButton(
    TranslationSetupViewModel vm,
    Translation translation,
  ) {
    return IconButton(
      icon: Icon(
        Icons.download,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      visualDensity: VisualDensity.compact,
      onPressed: () => _download(vm, translation),
    );
  }

  Widget _translationIcon(bool isSelected) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: isSelected ? scheme.primary : Colors.transparent,
        border: Border.all(
          color: isSelected ? scheme.primary : scheme.outlineVariant,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(
        Icons.menu_book_outlined,
        size: 18,
        color: isSelected ? scheme.onPrimary : scheme.onSurfaceVariant,
      ),
    );
  }

  Widget _emptyRow(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  List<Translation> _filteredDownloaded(
    TranslationsViewModel vm,
    TranslationSetupViewModel setup,
  ) {
    final visibleIds = {for (final t in setup.filteredTranslations) t.id};
    final downloaded = [
      for (final t in vm.downloadedTranslations)
        if (!visibleIds.contains(t.id) ||
            setup.getDownloadState(t.id) == DownloadState.ready)
          t,
    ];
    final ids = {for (final t in downloaded) t.id};
    for (final t in setup.filteredTranslations) {
      final state = setup.getDownloadState(t.id);
      if ((state == DownloadState.serializing ||
              state == DownloadState.ready) &&
          ids.add(t.id)) {
        downloaded.add(t);
      }
    }
    final order = {
      for (var i = 0; i < setup.filteredTranslations.length; i++)
        setup.filteredTranslations[i].id: i,
    };
    downloaded.sort((a, b) {
      final aIndex = order[a.id];
      final bIndex = order[b.id];
      if (aIndex == null && bIndex == null) return 0;
      if (aIndex == null) return 1;
      if (bIndex == null) return -1;
      return aIndex.compareTo(bIndex);
    });
    if (_query.isEmpty) return downloaded;
    final q = _query.toLowerCase();
    return downloaded.where((t) {
      return t.title.toLowerCase().contains(q) ||
          t.id.toLowerCase().contains(q) ||
          t.description.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _selectDownloaded(
    TranslationsViewModel vm,
    String translationId,
  ) async {
    if (vm.currentId != translationId) {
      context.read<SearchViewModel>().invalidate();
      await context.read<ReaderViewModel>().prepareTranslationSwitch(
        translationId,
      );
      if (mounted) vm.refresh();
    }
    if (mounted) context.goBack();
  }

  Future<void> _download(
    TranslationSetupViewModel vm,
    Translation translation,
  ) async {
    final downloaded = await vm.downloadTranslation(translation);
    if (downloaded && mounted) {
      context.read<TranslationsViewModel>().addDownloaded(translation);
    }
  }
}
