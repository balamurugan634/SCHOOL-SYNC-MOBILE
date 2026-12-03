import 'package:flutter/material.dart';

import 'theme.dart';
import 'tokens.dart';

/// A section title (H4, Manrope) with an optional "View all" action on the right (brand ink, chevron, 48 dp target).
/// [trailing] replaces the action with any widget. The title is announced as a heading.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.action, this.onAction, this.padding, this.trailing, this.subtitle});

  final String title;
  final String? subtitle;
  final String? action;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry? padding;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(Gaps.page, Gaps.xxl, Gaps.page, Gaps.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(title, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                ),
                if (subtitle != null) Text(subtitle!, style: context.text.bodySmall),
              ],
            ),
          ),
          if (trailing != null)
            trailing!
          else if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.only(left: Gaps.md, right: Gaps.xs),
                foregroundColor: t.brand.ink,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text(action!, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  const Icon(Icons.chevron_right_rounded, size: 20),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
