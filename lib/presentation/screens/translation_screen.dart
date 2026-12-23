import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_routes.dart';
import '../../core/models/translation.dart';
import '../viewmodels/reader_viewmodel.dart';
import '../viewmodels/search_viewmodel.dart';
import '../viewmodels/translation_setup_viewmodel.dart';
import '../viewmodels/translations_viewmodel.dart';
import '../widgets/selectable_list_row.dart';
import 'settings_screen.dart' show SettingsHeader;

const _ink = Color(0xFF18181b);
const _mid = Color(0xFF71717a);
const _bg = Color(0xFFFAFAFA);
const _fill = Color(0xFFF4F4F5);
const _line = Color(0xFFE4E4E7);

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
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SettingsHeader(title: 'Select Translation'),
            const Divider(height: 1, color: _line),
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
                          _availableHeader(setup),
                          if (available.isEmpty)
                            _emptyRow('No available translations')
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
          hintStyle: const TextStyle(color: _mid, fontSize: 14),
          prefixIcon: const Icon(Icons.search, size: 18, color: _mid),
          suffixIcon: _query.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close, size: 16, color: _mid),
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
          fillColor: _fill,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _line),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _line),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _ink),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: _mid,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _availableHeader(TranslationSetupViewModel setup) {
    final language = setup.selectedLanguageInfo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'AVAILABLE TRANSLATIONS',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: _mid,
                letterSpacing: 1.2,
              ),
            ),
          ),
          OutlinedButton(
            onPressed: () => context.goToLanguage(),
            style: OutlinedButton.styleFrom(
              foregroundColor: _ink,
              side: const BorderSide(color: _line),
              visualDensity: VisualDensity.compact,
            ),
            child: Text(
              language?.description ?? setup.selectedLanguageCode ?? 'Select language',
            ),
          ),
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
    return const Icon(Icons.chevron_right, size: 20, color: _mid);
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
      icon: const Icon(Icons.close, size: 18, color: _mid),
      visualDensity: VisualDensity.compact,
      onPressed: vm.cancelTranslation,
    );
  }

  Widget _downloadButton(
    TranslationSetupViewModel vm,
    Translation translation,
  ) {
    return IconButton(
      icon: const Icon(Icons.download, size: 18, color: _mid),
      visualDensity: VisualDensity.compact,
      onPressed: () => _download(vm, translation),
    );
  }

  Widget _translationIcon(bool isSelected) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: isSelected ? _ink : Colors.transparent,
        border: Border.all(color: isSelected ? _ink : _line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(
        Icons.menu_book_outlined,
        size: 18,
        color: isSelected ? Colors.white : _mid,
      ),
    );
  }

  Widget _emptyRow(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Text(text, style: const TextStyle(fontSize: 14, color: _mid)),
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
      if ((state == DownloadState.serializing || state == DownloadState.ready) &&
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
