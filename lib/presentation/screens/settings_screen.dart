import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_routes.dart';
import '../../core/models/issue_template.dart';
import '../../data/repositories/issue_template_repository.dart';
import '../../core/models/translation.dart';
import '../viewmodels/translations_viewmodel.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _issueTemplates = IssueTemplateRepository();
  late final Future<List<IssueTemplate>> _helpTemplates;

  @override
  void initState() {
    super.initState();
    _helpTemplates = Future.wait([
      _issueTemplates.load(IssueRequestType.bug),
      _issueTemplates.load(IssueRequestType.feature),
      _issueTemplates.load(IssueRequestType.translation),
    ]);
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
                children: [_buildTranslationCard(), _buildHelpCard()],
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
    return FutureBuilder<List<IssueTemplate>>(
      future: _helpTemplates,
      builder: (context, snapshot) {
        final templates = snapshot.data;
        return SettingsCard(
          label: 'Help',
          children: [
            _helpRow(
              title: 'Report a bug',
              type: IssueRequestType.bug,
              template: templates?[0],
            ),
            _helpRow(
              title: 'Request a feature',
              type: IssueRequestType.feature,
              template: templates?[1],
            ),
            _helpRow(
              title: 'Request a translation',
              type: IssueRequestType.translation,
              template: templates?[2],
            ),
          ],
        );
      },
    );
  }

  Widget _helpRow({
    required String title,
    required IssueRequestType type,
    IssueTemplate? template,
  }) {
    return SettingsRow(
      title: title,
      subtitle: template?.description,
      showChevron: true,
      onTap: () => context.goToIssueRequest(type),
    );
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
