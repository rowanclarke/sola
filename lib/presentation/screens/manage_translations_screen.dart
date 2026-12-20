import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_routes.dart';
import '../../core/models/translation.dart';
import '../viewmodels/translation_setup_viewmodel.dart';
import '../viewmodels/translations_viewmodel.dart';
import '../viewmodels/reader_viewmodel.dart';
import '../widgets/searchable_list_view.dart';
import '../widgets/selectable_list_row.dart';
import 'settings_screen.dart' show SettingsHeader;

const _ink = Color(0xFF18181b);
const _mid = Color(0xFF71717a);
const _bg = Color(0xFFFAFAFA);
const _line = Color(0xFFE4E4E7);

class ManageTranslationsScreen extends StatefulWidget {
  const ManageTranslationsScreen({super.key});

  @override
  State<ManageTranslationsScreen> createState() =>
      _ManageTranslationsScreenState();
}

class _ManageTranslationsScreenState extends State<ManageTranslationsScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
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
            const SettingsHeader(title: 'Manage translations'),
            const Divider(height: 1, color: _line),
            Expanded(
              child: Consumer<TranslationsViewModel>(
                builder: (context, vm, _) {
                  if (vm.isLoading && vm.downloadedTranslations.isEmpty) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return SearchableListView<Translation>(
                    searchHint: 'Search downloaded translations...',
                    searchController: _searchController,
                    onSearchChanged: vm.search,
                    items: vm.filteredDownloadedTranslations,
                    itemBuilder: (context, translation) {
                      final isCurrent = translation.id == vm.currentId;
                      return SelectableListRow(
                        leading: _translationIcon(isCurrent),
                        title: translation.title,
                        subtitle: _subtitle(translation),
                        isSelected: isCurrent,
                        onTap: () => _readNow(context, translation.id),
                      );
                    },
                  );
                },
              ),
            ),
            _buildAddButton(context),
          ],
        ),
      ),
    );
  }

  Widget _translationIcon(bool isCurrent) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: isCurrent ? _ink : Colors.transparent,
        border: Border.all(color: isCurrent ? _ink : _line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        Icons.menu_book_outlined,
        size: 20,
        color: isCurrent ? Colors.white : _mid,
      ),
    );
  }

  Widget _buildAddButton(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _line, width: 0.5)),
        color: _bg,
      ),
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: ElevatedButton.icon(
          onPressed: () => _addTranslation(context),
          icon: const Icon(Icons.add, size: 18),
          label: const Text(
            'Add translation',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: _ink,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 0,
          ),
        ),
      ),
    );
  }

  Future<void> _addTranslation(BuildContext context) async {
    await context.read<TranslationSetupViewModel>().startAddTranslation();
    if (context.mounted) context.goToTranslation();
  }

  Future<void> _readNow(BuildContext context, String translationId) async {
    if (context.read<TranslationsViewModel>().currentId == translationId) return;
    await context.read<ReaderViewModel>().prepareTranslationSwitch(translationId);
    if (context.mounted) context.read<TranslationsViewModel>().refresh();
  }

  static String _subtitle(Translation translation) {
    return translation.description;
    // if (translation.domain.isEmpty) return translation.langEn;
    // return '${translation.langEn} · ${translation.contents}';
  }
}
