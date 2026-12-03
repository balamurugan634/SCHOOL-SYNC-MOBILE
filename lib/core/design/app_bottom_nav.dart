import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'fit_text.dart';
import 'motion.dart';
import 'motion_widgets.dart';
import 'responsive.dart';
import 'theme.dart';
import 'tokens.dart';

class NavDestination {
  const NavDestination({required this.label, required this.icon, required this.selectedIcon, this.badge, this.dotLabel});
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final int? badge;

  /// A small dot with no number (something is waiting elsewhere, for example another child's unread items). It is announced as this
  /// text, and gives way to the [badge] when there is one.
  final String? dotLabel;
}

/// Floating, rounded bottom bar (mobile refresh): a surface pill with a soft shadow, margins around it, and a sliding "active
/// pill" behind the selected item. Selected item: filled icon + semibold label in brand ink; others: outlined icon in secondary ink.
/// Badges are [AnimatedBadge]s (pop when the count changes). Each item is a 48+ dp target announced as "<label>, tab N of M"
/// with its selected state and unread count; labels stop growing at 120 % text so five tabs always fit.
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({super.key, required this.destinations, required this.index, required this.onSelected});

  final List<NavDestination> destinations;
  final int index;
  final ValueChanged<int> onSelected;

  /// Bar height (the margins come on top; see [Gaps.navClearance]).
  static const double height = 68;
  static const double _pad = 6;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final n = destinations.length;
    final reduce = reduceMotion(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.page, 6, Gaps.page, 4),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: Container(
            constraints: const BoxConstraints(maxWidth: kNavBarMaxWidth),
            height: height,
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: t.border),
              boxShadow: t.shadowFloating,
            ),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: LayoutBuilder(
                builder: (context, box) {
                  final itemW = (box.maxWidth - _pad * 2) / n;
                  return Stack(
                    children: [
                      if (n > 0)
                        AnimatedPositionedDirectional(
                          duration: reduce ? Duration.zero : Motion.base,
                          curve: Motion.emphasized,
                          start: _pad + index.clamp(0, n - 1) * itemW + 3,
                          top: 8,
                          width: itemW - 6,
                          height: height - 18,
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: t.brand.soft, borderRadius: BorderRadius.circular(22)),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: _pad),
                        child: Row(
                          children: [
                            for (final (i, d) in destinations.indexed)
                              Expanded(
                                child: _NavItem(
                                  destination: d,
                                  selected: i == index,
                                  position: i + 1,
                                  total: n,
                                  onTap: () {
                                    if (i != index) HapticFeedback.selectionClick();
                                    onSelected(i);
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The same destinations down the left edge, for a tablet held sideways: a bottom bar would cost height there is little of.
class AppSideNav extends StatelessWidget {
  const AppSideNav({super.key, required this.destinations, required this.index, required this.onSelected});

  final List<NavDestination> destinations;
  final int index;
  final ValueChanged<int> onSelected;

  static const double width = 96;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final n = destinations.length;
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        border: BorderDirectional(end: BorderSide(color: t.border)),
      ),
      child: SafeArea(
        right: false,
        child: SizedBox(
          width: width,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (i, d) in destinations.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Gaps.sm, vertical: Gaps.xxs),
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: i == index ? t.brand.soft : null, borderRadius: BorderRadius.circular(20)),
                          child: SizedBox(
                            height: 64,
                            width: double.infinity,
                            child: _NavItem(
                              destination: d,
                              selected: i == index,
                              position: i + 1,
                              total: n,
                              onTap: () {
                                if (i != index) HapticFeedback.selectionClick();
                                onSelected(i);
                              },
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.destination, required this.selected, required this.position, required this.total, required this.onTap});
  final NavDestination destination;
  final bool selected;
  final int position;
  final int total;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final d = destination;
    final badge = d.badge ?? 0;
    final dot = badge == 0 && d.dotLabel != null;
    final fg = selected ? t.brand.ink : t.textSecondary;
    final reduce = reduceMotion(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '${d.label}${badge > 0 ? ', $badge unread' : ''}${dot ? ', ${d.dotLabel}' : ''}, tab $position of $total',
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: d.label,
        excludeFromSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.1,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedScale(
                      scale: selected && !reduce ? 1.08 : 1,
                      duration: Motion.fast,
                      curve: Motion.pop,
                      child: BadgeOverlay(
                        count: dot ? 1 : badge,
                        dot: dot,
                        borderColor: selected ? t.brand.soft : t.surface,
                        offset: const Offset(7, -5),
                        child: Icon(selected ? d.selectedIcon : d.icon, size: 24, color: fg),
                      ),
                    ),
                    const SizedBox(height: 2),
                    FitText(
                      d.label,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      minScale: .8,
                      style: context.text.labelSmall?.copyWith(fontSize: 11.5, color: fg, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, height: 1.2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
