import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

import 'app_card.dart';
import 'motion_widgets.dart';
import 'theme.dart';
import 'tint.dart';
import 'tokens.dart';

/// A figure card: optional tinted [icon] tile, the value (Manrope, tabular), a label and an optional caption.
///
/// * [value] is text; pass [numeric] (a number) instead to have it count up ([AnimatedCount]) with [suffix].
/// * With neither, it shows a skeleton of the value (loading).
/// * [color] tints the icon tile and the figure.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, this.value, this.caption, this.onTap, this.icon, this.color, this.numeric, this.suffix = '', this.captionColor});

  final String label;
  final String? value;
  final String? caption;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? color;
  final num? numeric;
  final String suffix;
  final Color? captionColor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final loading = value == null && numeric == null;
    final tint = color == null ? null : Tint(color!);
    final figure = figureStyle(context, size: 28, color: tint?.strong(t));
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Gaps.md),
      child: Skeletonizer(
        enabled: loading,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[IconTile(icon: icon!, color: color, size: 36), const SizedBox(height: Gaps.sm)],
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: numeric != null ? AnimatedCount(value: numeric!, suffix: suffix, style: figure) : Text(value ?? '0000', style: figure, maxLines: 1),
            ),
            const SizedBox(height: 2),
            // One line that shrinks to fit (never a word broken in two); the row measures its tiles up front, so no LayoutBuilder here.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(label, style: context.text.labelMedium?.copyWith(color: t.textSecondary), maxLines: 1),
            ),
            if (caption != null) ...[const SizedBox(height: 2), Text(caption!, style: context.text.labelSmall?.copyWith(color: captionColor ?? t.textTertiary), maxLines: 2, overflow: TextOverflow.ellipsis)],
          ],
        ),
      ),
    );
  }
}

/// Equal-width [StatTile]s in one row (2 to 4). At large text sizes, or when the tiles would be narrower than ~96 dp, they wrap
/// to two per row instead of squeezing.
class StatRow extends StatelessWidget {
  const StatRow({super.key, required this.children, this.gap = Gaps.sm});

  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final n = children.length;
        final each = (box.maxWidth - gap * (n - 1)) / n;
        final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.4;
        if (n > 2 && (each < 96 || large)) {
          final w = (box.maxWidth - gap) / 2;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [for (final c in children) SizedBox(width: w, child: c)],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, c) in children.indexed) ...[if (i > 0) SizedBox(width: gap), Expanded(child: c)],
            ],
          ),
        );
      },
    );
  }
}
