import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_routes.dart';
import '../../core/models/translation.dart';
import '../viewmodels/settings_viewmodel.dart';
import '../viewmodels/translations_viewmodel.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<TranslationsViewModel>().load();
    });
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
            const SettingsHeader(title: 'Settings'),
            Divider(height: 1, color: scheme.outlineVariant),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 12),
                children: [
                  _buildTranslationCard(),
                  _buildHelpCard(),
                  _buildDeveloperCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --------------- current translation ---------------

  Widget _buildTranslationCard() {
    return Consumer<TranslationsViewModel>(
      builder: (context, vm, _) {
        return SettingsCard(
          label: 'Current Translation',
          children: [_buildCurrentTranslation(vm.current)],
        );
      },
    );
  }

  Widget _buildCurrentTranslation(Translation? translation) {
    if (translation == null) {
      return SettingsRow(
        title: 'No translation selected',
        showChevron: true,
        onTap: () => context.goToTranslation(),
      );
    }

    return SettingsRow(
      title: translation.title,
      subtitle: _subtitle(translation),
      showChevron: true,
      onTap: () => context.goToTranslation(),
    );
  }

  static String _subtitle(Translation translation) {
    if (translation.domain.isEmpty) return translation.langEn;
    return '${translation.langEn} · ${translation.domain}';
  }

  // --------------- help ---------------

  Widget _buildHelpCard() {
    return const SettingsCard(
      label: 'Help',
      children: [
        SettingsRow(title: 'Report a bug', showChevron: true),
        SettingsRow(title: 'Submit feedback', showChevron: true),
      ],
    );
  }

  // --------------- developer options ---------------

  Widget _buildDeveloperCard() {
    final vm = context.read<SettingsViewModel>();

    return SettingsCard(
      label: 'Developer options',
      children: [
        _buildCacheRow(
          'Serialization cache',
          'Parsed Bible book data',
          'Serialization cache cleared',
          vm.clearSerializationCache,
        ),
        _buildCacheRow(
          'Rendering cache',
          'Laid-out page images',
          'Rendering cache cleared',
          vm.clearRenderingCache,
        ),
        _buildCacheRow(
          'Search cache',
          'Search index and embeddings',
          'Search cache cleared',
          vm.clearSearchCache,
        ),
      ],
    );
  }

  Widget _buildCacheRow(
    String title,
    String subtitle,
    String message,
    Future<void> Function() clear,
  ) {
    return SettingsRow(
      title: title,
      subtitle: subtitle,
      trailing: IconButton(
        icon: Icon(
          Icons.delete_outline,
          size: 20,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        onPressed: () => _clearCache(message, clear),
      ),
    );
  }

  Future<void> _clearCache(
    String message,
    Future<void> Function() clear,
  ) async {
    await clear();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
    }
  }
}

/// The back arrow and title every settings-side screen opens with.
class SettingsHeader extends StatelessWidget {
  final String title;

  const SettingsHeader({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 24, 8),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.arrow_back, size: 20, color: scheme.onSurface),
            onPressed: () => context.goBack(),
          ),
          const SizedBox(width: 4),
          Text(
            title,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// A labelled white card. Every settings section is one of these.
class SettingsCard extends StatelessWidget {
  final String label;
  final List<Widget> children;

  const SettingsCard({super.key, required this.label, required this.children});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Text(
                label.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// One line inside a [SettingsCard], divided from the line above it.
class SettingsRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;

  const SettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.showChevron = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: scheme.outlineVariant, width: 0.5),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: 15, color: scheme.onSurface),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) trailing!,
            if (showChevron)
              Icon(
                Icons.chevron_right,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }
}
