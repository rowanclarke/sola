import 'package:flutter/material.dart';

class SelectableRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String subtitle;
  final bool isSelected;
  final Widget? trailing;

  const SelectableRow({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.isSelected = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        leading,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 1),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        trailing ?? _defaultTrailing(context),
      ],
    );
  }

  Widget _defaultTrailing(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const size = 22.0;
    if (isSelected) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.primary,
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.check, color: scheme.onPrimary, size: 12),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: scheme.outlineVariant, width: 1.5),
      ),
    );
  }
}

class SelectableListRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback? onTap;
  final Widget? trailing;
  final double? progress;

  const SelectableListRow({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.isSelected = false,
    this.onTap,
    this.trailing,
    this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final value = progress?.clamp(0.0, 1.0).toDouble();
    final scheme = Theme.of(context).colorScheme;
    final progressColor = scheme.primary.withAlpha(31);
    return InkWell(
      onTap: onTap,
      child: Stack(
        children: [
          if (value != null)
            Positioned.fill(
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: value,
                child: Container(color: progressColor),
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: isSelected
                  ? scheme.surfaceContainerHighest
                  : Colors.transparent,
              border: Border(
                bottom: BorderSide(color: scheme.outlineVariant, width: 0.5),
              ),
            ),
            child: SelectableRow(
              leading: leading,
              title: title,
              subtitle: subtitle,
              isSelected: isSelected,
              trailing: trailing,
            ),
          ),
        ],
      ),
    );
  }
}
