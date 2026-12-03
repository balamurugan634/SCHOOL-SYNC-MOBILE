import 'package:flutter/widgets.dart';

import 'motion.dart';

/// Older name for a first-load entrance: a fade plus a small rise. [index] staggers by [Motion.stagger] (capped at 6 items).
/// New code should use [FadeSlideIn] / [Staggered] directly. Respects the system "remove animations" setting.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) => FadeSlideIn(delay: Staggered.delayFor(index, maxAnimated: 6), offset: const Offset(0, 6), child: child);
}

extension RevealX on Widget {
  Widget reveal({int index = 0}) => Reveal(index: index, child: this);
}
