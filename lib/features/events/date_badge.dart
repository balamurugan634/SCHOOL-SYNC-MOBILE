import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/design/design.dart';

/// A small calendar tile: the month over the day number. Used on event cards, announcements and calendar rows.
/// It is a fixed shape, so its text is clamped at 130 % rather than growing out of it. Decorative: the row around it reads the date.
class DateBadge extends StatelessWidget {
  const DateBadge({super.key, required this.date, this.color, this.size = 56, this.onTint = false});
  final DateTime date;

  /// The hue of the month label (default: the school's brand).
  final Color? color;
  final double size;

  /// On a tinted header the tile is the plain surface; elsewhere it is a soft wash of [color].
  final bool onTint;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = Tint(color ?? t.brand.bright);
    final ink = color == null ? t.brand.ink : tint.strong(t);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size + 4,
        decoration: BoxDecoration(
          color: onTint ? t.surface : tint.soft(t),
          borderRadius: BorderRadius.circular(Radii.tile),
          boxShadow: onTint ? t.shadowCard : const [],
          border: onTint && t.dark ? Border.all(color: t.border) : null,
        ),
        alignment: Alignment.center,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(DateFormat('MMM').format(date).toUpperCase(), style: context.text.labelSmall?.copyWith(color: ink, fontWeight: FontWeight.w700, letterSpacing: .8, height: 1.1)),
                Text('${date.day}', style: figureStyle(context, size: 22)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
