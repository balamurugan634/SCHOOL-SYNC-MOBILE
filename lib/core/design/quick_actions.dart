import 'package:flutter/material.dart';

import 'fit_text.dart';
import 'motion.dart';
import 'motion_widgets.dart';
import 'press_scale.dart';
import 'responsive.dart';
import 'theme.dart';
import 'tint.dart';
import 'tokens.dart';

/// One destination in a [QuickActionsGrid]: [color] is the hue of its tinted tile (use theme colours: brand, accent, chart hues).
class QuickAction {
  const QuickAction({required this.icon, required this.label, required this.color, required this.onTap, this.badge = 0});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  /// Shown as an animated count on the tile (for example homework still to do).
  final int badge;
}

/// Rows of four quick actions (three at 125 % text, two at 160 %; twice as many on a tablet): a tinted rounded-square icon tile (56 dp), a label (up to two lines) and an optional badge.
/// Tiles press-scale with a light haptic and enter once per session with a small stagger (`animate: false` to skip, for sheets).
/// Rows size themselves, so larger system text never overflows a fixed tile height.
class QuickActionsGrid extends StatelessWidget {
  const QuickActionsGrid({super.key, required this.actions, this.animate = true});
  final List<QuickAction> actions;
  final bool animate;

  /// Columns for the current text size: 4 normally, 3 from 125 %, 2 from 160 % (so labels wrap at word breaks, not mid-word).
  static int columnsFor(double textScale) => textScale > 1.6 ? 2 : (textScale > 1.25 ? 3 : 4);

  @override
  Widget build(BuildContext context) {
    final base = columnsFor(MediaQuery.textScalerOf(context).scale(14) / 14);
    final wide = MediaQuery.sizeOf(context).width >= kTabletShortestSide;
    final cols = wide ? actions.length.clamp(base, base * 2) : base;
    return Column(
      children: [
        for (var r = 0; r * cols < actions.length; r++) ...[
          if (r > 0) const SizedBox(height: Gaps.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < cols; c++) ...[
                if (c > 0) const SizedBox(width: Gaps.xs),
                Expanded(
                  child: r * cols + c < actions.length
                      ? _Entrance(
                          index: r * cols + c,
                          play: animate,
                          child: _QuickTile(action: actions[r * cols + c]),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _Entrance extends StatelessWidget {
  const _Entrance({required this.index, required this.play, required this.child});
  final int index;
  final bool play;
  final Widget child;

  @override
  Widget build(BuildContext context) => play
      ? FadeSlideIn(
          delay: Staggered.delayFor(index, step: const Duration(milliseconds: 40)),
          offset: const Offset(0, 10),
          once: 'quick-actions:$index',
          child: child,
        )
      : child;
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({required this.action});
  final QuickAction action;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final a = action;
    return PressScale(
      onTap: a.onTap,
      scale: .94,
      haptic: true,
      semanticLabel: a.badge > 0 ? '${a.label}, ${a.badge}' : a.label,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Column(
          children: [
            BadgeOverlay(
              count: a.badge,
              borderColor: t.bg,
              offset: const Offset(5, -5),
              child: IconTile(icon: a.icon, color: a.color, size: 56, iconSize: 27),
            ),
            const SizedBox(height: 8),
            FitText(
              a.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w500, height: 1.15, color: t.text),
            ),
          ],
        ),
      ),
    );
  }
}
