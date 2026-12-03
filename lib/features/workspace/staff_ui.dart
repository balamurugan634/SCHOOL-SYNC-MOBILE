import 'package:flutter/material.dart';

import '../../core/design/design.dart';

/// Small visual helpers shared by the teacher, management and driver redesigns (built only from the design system).

/// First-load entrance for the blocks of a home screen: a fade and a short rise, staggered by [index] (capped), played once per
/// session per [scope]. Pull-to-refresh and tab switches never replay it.
Widget homeEntrance(String scope, int index, Widget child) => FadeSlideIn(delay: Staggered.delayFor(index), once: '$scope:$index', child: child);

/// A frosted icon tile for the [HeroCard] `trailing` slot: decorative, readable on every hero tone.
class HeroGlyph extends StatelessWidget {
  const HeroGlyph({super.key, required this.icon, this.tone = HeroTone.brand, this.size = 84});
  final IconData icon;
  final HeroTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = tone == HeroTone.brand ? t.brand.onSolid : t.brand.ink;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: fg.withValues(alpha: tone == HeroTone.brand ? .16 : .12), borderRadius: BorderRadius.circular(Radii.xl), border: Border.all(color: fg.withValues(alpha: .18))),
      child: Icon(icon, size: size * .5, color: fg),
    );
  }
}

/// The text link of a section header ("All", "Week") for places where [SectionHeader.trailing] holds more than the link.
class HeaderLink extends StatelessWidget {
  const HeaderLink({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(visualDensity: VisualDensity.compact, minimumSize: const Size(48, 48), padding: const EdgeInsets.only(left: Gaps.sm, right: Gaps.xs), foregroundColor: context.tokens.brand.ink),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)), const Icon(Icons.chevron_right_rounded, size: 20)]),
  );
}

/// "Now": a live dot beside the word, on the accent wash. Used for the class that is in progress.
class NowPill extends StatelessWidget {
  const NowPill({super.key, this.label = 'Now'});
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(color: t.accentSoft, borderRadius: BorderRadius.circular(Radii.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PulseDot(color: t.accent, size: 7),
          const SizedBox(width: 6),
          Text(label, style: context.text.labelSmall?.copyWith(color: t.accentInk, height: 1, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// A group of [AppListTile] cards with equal gaps, for lists inside a screen (not a long operational list).
class TileStack extends StatelessWidget {
  const TileStack({super.key, required this.children, this.gap = Gaps.sm});
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [for (final (i, c) in children.indexed) ...[if (i > 0) SizedBox(height: gap), c]],
  );
}

/// A calm card with a soft tinted tile and one line, for "nothing here" inside a home block.
class QuietCard extends StatelessWidget {
  const QuietCard(this.text, {super.key, this.icon = Icons.check_circle_outline_rounded, this.color});
  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => AppCard(
    tone: CardTone.subtle,
    padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
    child: Row(
      children: [
        IconTile(icon: icon, color: color, size: 36, iconSize: 20),
        const SizedBox(width: Gaps.md),
        Expanded(child: Text(text, style: context.text.bodyMedium?.copyWith(color: context.tokens.textSecondary))),
      ],
    ),
  );
}

/// A section title with an optional [chip] and an "All" style link on the right. Same look as [SectionHeader]; at large text sizes the
/// chip and link move under the title instead of overflowing.
class SectionHeadRow extends StatelessWidget {
  const SectionHeadRow({super.key, required this.title, this.chip, this.action, this.onAction, this.padding = const EdgeInsets.fromLTRB(0, Gaps.xl, 0, Gaps.sm)});
  final String title;
  final Widget? chip;
  final String? action;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final head = Semantics(header: true, child: Text(title, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600)));
    final tail = Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: Gaps.xs, children: [?chip, if (action != null) HeaderLink(label: action!, onTap: onAction)]);
    final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.35;
    return Padding(
      padding: padding,
      child: large || (chip == null && action == null)
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [head, if (chip != null || action != null) tail])
          : Row(children: [Expanded(child: head), tail]),
    );
  }
}
