import 'package:flutter/material.dart';

import 'app_card.dart';
import 'motion_widgets.dart';
import 'theme.dart';
import 'tint.dart';
import 'tokens.dart';

/// The refreshed list item: a tinted rounded-square leading icon (or any [leading] widget), a title, supporting text, and a
/// trailing widget / count badge / chevron. By default it is its own soft card ([card]); with `card: false` it is a plain row
/// to place inside a `RowGroup` or an `AppCard`. At least 64 dp high, one tap target, announced as a button when [onTap] is set.
///
/// Large text: a [trailing] widget moves under the text instead of squeezing the title.
class AppListTile extends StatelessWidget {
  const AppListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.color,
    this.leading,
    this.trailing,
    this.badge = 0,
    this.chevron = true,
    this.onTap,
    this.card = true,
    this.selected = false,
    this.titleMaxLines = 2,
    this.semanticLabel,
  });

  final String title;
  final String? subtitle;

  /// Tinted leading icon. [color] is its hue (default: the school's brand).
  final IconData? icon;
  final Color? color;

  /// Replaces the icon tile (an avatar, a date block).
  final Widget? leading;
  final Widget? trailing;

  /// A count shown as an animated badge before the chevron (unread, to do).
  final int badge;

  /// Show a chevron when [onTap] is set and there is no [trailing] widget.
  final bool chevron;
  final VoidCallback? onTap;
  final bool card;
  final bool selected;
  final int titleMaxLines;

  /// Replaces the spoken text (title, subtitle) when the default is not enough. Leave null normally.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final stacked = trailing != null && MediaQuery.textScalerOf(context).scale(14) > 14 * 1.35;
    final lead = leading ?? (icon == null ? null : IconTile(icon: icon!, color: color));
    final row = Row(
      children: [
        if (lead != null) ...[lead, const SizedBox(width: Gaps.md)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: titleMaxLines,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                ),
              if (stacked)
                Padding(
                  padding: const EdgeInsets.only(top: Gaps.xs),
                  child: trailing,
                ),
            ],
          ),
        ),
        if (trailing != null && !stacked) ...[const SizedBox(width: Gaps.sm), trailing!],
        if (badge > 0) ...[const SizedBox(width: Gaps.sm), AnimatedBadge(count: badge, borderColor: Colors.transparent)],
        if (onTap != null && chevron && (trailing == null || stacked))
          Padding(
            padding: const EdgeInsets.only(left: Gaps.xs),
            child: Icon(Icons.chevron_right_rounded, color: t.textTertiary),
          ),
      ],
    );
    if (card) {
      return AppCard(
        onTap: onTap,
        tone: selected ? CardTone.tinted : CardTone.surface,
        padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
        semanticLabel: semanticLabel,
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 44), child: row),
      );
    }
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: semanticLabel,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
            child: row,
          ),
        ),
      ),
    );
  }
}
