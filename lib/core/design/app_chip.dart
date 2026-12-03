import 'package:flutter/material.dart';

import 'press_scale.dart';
import 'theme.dart';
import 'tokens.dart';

/// A filter / choice chip: inactive is a soft white pill with a hairline border, active is filled deep teal (the school's
/// solid brand, white text >= 4.5:1). 48 dp touch height around a 36 dp pill; announces `selected` to screen readers.
class AppChip extends StatelessWidget {
  const AppChip({super.key, required this.label, this.selected = false, this.onTap, this.icon, this.count, this.semanticLabel, this.haptic = true});

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  /// A small count after the label ("Pending 3").
  final int? count;
  final String? semanticLabel;
  final bool haptic;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = selected ? t.brand.onSolid : t.textSecondary;
    final style = context.text.labelMedium!.copyWith(fontWeight: selected ? FontWeight.w600 : FontWeight.w500);
    return PressScale(
      onTap: onTap,
      scale: .95,
      haptic: haptic,
      semanticLabel: semanticLabel ?? (count == null ? label : '$label, $count'),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Center(
          widthFactor: 1,
          child: AnimatedContainer(
            duration: Motion.fast,
            curve: Motion.standard,
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? t.brand.solid : t.surface,
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(color: selected ? t.brand.solid : t.borderStrong.withValues(alpha: .7)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 6)],
                Flexible(
                  child: AnimatedDefaultTextStyle(
                    duration: Motion.fast,
                    style: style.copyWith(color: fg),
                    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: selected ? t.brand.onSolid.withValues(alpha: .2) : t.brand.soft, borderRadius: BorderRadius.circular(Radii.pill)),
                    child: Text(
                      '$count',
                      style: context.text.labelSmall?.copyWith(color: selected ? t.brand.onSolid : t.brand.ink, fontWeight: FontWeight.w600, height: 1.2),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
