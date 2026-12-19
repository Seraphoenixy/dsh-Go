import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// Generic hero header used by workshop and share cards.
class PluginHero extends StatelessWidget {
  const PluginHero({
    super.key,
    required this.avatar,
    required this.title,
    this.subtitle,
    this.monoSubtitle = false,
    this.badges = const [],
  });

  final Widget avatar;
  final String title;
  final String? subtitle;
  final bool monoSubtitle;
  final List<Widget> badges;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        avatar,
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              if (subtitle case final sub?) ...[
                const SizedBox(height: 2),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: monoSubtitle
                      ? AppType.monoLabel(color: scheme.onSurfaceVariant)
                      : theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              if (badges.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: badges),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Horizontal row of compact `(value, label)` stat cells.
class PluginStats extends StatelessWidget {
  const PluginStats(this.items, {super.key});

  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        for (final (i, (value, label)) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(value, style: AppType.tabular(theme.textTheme.titleSmall ?? const TextStyle())),
                const SizedBox(height: 2),
                Text(label, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
