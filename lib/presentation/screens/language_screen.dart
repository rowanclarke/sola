import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_routes.dart';
import '../../data/repositories/language_repository.dart';
import '../viewmodels/translation_setup_viewmodel.dart';
import '../widgets/searchable_list_view.dart';
import '../widgets/selectable_list_row.dart';

const _ink = Color(0xFF18181b);
const _mid = Color(0xFF71717a);
const _bg = Color(0xFFFAFAFA);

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
    return Scaffold(
      backgroundColor: _bg,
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
                        trailing: const Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: _mid,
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
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
        child: IconButton(
          icon: const Icon(Icons.arrow_back, size: 20, color: _ink),
          onPressed: () => context.goBack(),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Choose your language',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: _ink,
              letterSpacing: -0.5,
            ),
          ),
          SizedBox(height: 4),
          Text(
            'You can change this later in Settings.',
            style: TextStyle(fontSize: 14, color: _mid),
          ),
        ],
      ),
    );
  }

  Widget _buildLanguageBadge(String bcp47) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: _ink,
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Text(
        bcp47.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
