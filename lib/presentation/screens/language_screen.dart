import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_routes.dart';
import '../../data/repositories/language_repository.dart';
import '../viewmodels/translation_setup_viewmodel.dart';
import '../widgets/searchable_list_view.dart';
import '../widgets/selectable_list_row.dart';

class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key});

  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<TranslationSetupViewModel>().ensureInitialized();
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
        child: Consumer<TranslationSetupViewModel>(
          builder: (context, vm, _) {
            if (vm.isLoading) {
              return const Center(child: CircularProgressIndicator());
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildBackBar(context),
                _buildHeader(),
                Expanded(
                  child: SearchableListView<LanguageInfo>(
                    searchHint: 'Search languages...',
                    searchController: _searchController,
                    onSearchChanged: vm.searchLanguages,
                    items: vm.filteredLanguages,
                    itemBuilder: (context, lang) {
                      final isSelected =
                          vm.selectedLanguageCode == lang.languageCode;
                      return SelectableListRow(
                        leading: _buildLanguageBadge(lang.baseLanguageCode),
                        title: lang.nativeName,
                        subtitle: lang.dialectName != null
                            ? '${lang.dialectName} · ${lang.translationCount} translations'
                            : '${lang.description} · ${lang.translationCount} translations',
                        isSelected: isSelected,
                        trailing: Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        ),
                        onTap: () async {
                          await vm.selectLanguage(lang.languageCode);
                          await vm.goToTranslationStep();
                          if (context.mounted) context.goBack();
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBackBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
        child: IconButton(
          icon: Icon(Icons.arrow_back, size: 20, color: scheme.onSurface),
          onPressed: () => context.goBack(),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Choose your language',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'You can change this later in Settings.',
            style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildLanguageBadge(String bcp47) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Text(
        bcp47.toUpperCase(),
        style: TextStyle(
          color: scheme.onPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
