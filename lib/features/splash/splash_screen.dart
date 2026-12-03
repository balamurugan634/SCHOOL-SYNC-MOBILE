import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../onboarding/entry_widgets.dart';

/// The logo on a soft brand wash. Shown while storage is read and the saved session is checked; the router leaves it
/// (a fade-through) as soon as the session is ready. The logo settles in, then the name and the one-line promise.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final still = reduceMotion(context);
    return Scaffold(
      backgroundColor: t.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const SoftBackdrop(fill: true),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: still ? 1 : .8, end: 1),
                  duration: still ? Motion.reduced : Motion.slow,
                  curve: Motion.pop,
                  builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                  child: FadeSlideIn(
                    duration: Motion.slow,
                    offset: const Offset(0, 10),
                    child: DecoratedBox(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(88 * .26), boxShadow: t.shadowFloating),
                      child: BrandTile(color: t.brandDefault, size: 88),
                    ),
                  ),
                ),
                const SizedBox(height: Gaps.xl),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 160),
                  offset: const Offset(0, 8),
                  child: Text('SchoolSync', style: context.text.h1),
                ),
                const SizedBox(height: Gaps.xs),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 280),
                  offset: const Offset(0, 8),
                  child: Text('Your school, in one place', style: context.text.small),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
