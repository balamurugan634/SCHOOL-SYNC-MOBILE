import 'package:flutter/material.dart';

import 'app_card.dart';
import 'motion.dart';
import 'theme.dart';
import 'tokens.dart';

/// One shared shimmer clock for every [Shimmer] below it, so a whole skeleton screen breathes in unison and runs ONE
/// [AnimationController]. Stopped for reduce motion. The ticker is muted while the route or tab is not showing.
class ShimmerScope extends StatefulWidget {
  const ShimmerScope({super.key, required this.child});
  final Widget child;

  @override
  State<ShimmerScope> createState() => _ShimmerScopeState();
}

class _ShimmerScopeState extends State<ShimmerScope> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ShimmerClock(animation: _c, child: widget.child);
}

class _ShimmerClock extends InheritedWidget {
  const _ShimmerClock({required this.animation, required super.child});
  final Animation<double> animation;

  static Animation<double>? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_ShimmerClock>()?.animation;

  @override
  bool updateShouldNotify(_ShimmerClock old) => animation != old.animation;
}

class _Slide extends GradientTransform {
  const _Slide(this.t);
  final double t;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) => Matrix4.translationValues(bounds.width * (t * 2 - 1), 0, 0);
}

/// Sweeps a soft highlight across the [SkeletonBox] bones inside [child]. Put it around the bones only, never around card
/// chrome (the mask recolours every painted pixel of its child). No-op with reduce motion (bones stay flat).
/// Uses the nearest [ShimmerScope]; without one it creates its own.
class Shimmer extends StatelessWidget {
  const Shimmer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    final clock = _ShimmerClock.maybeOf(context);
    if (clock == null) return ShimmerScope(child: Shimmer(child: child));
    final t = context.tokens;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: clock,
        child: child,
        builder: (_, child) => ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            colors: [t.skeletonBase, t.skeletonHighlight, t.skeletonBase],
            stops: const [.3, .5, .7],
            begin: const Alignment(-1, -.3),
            end: const Alignment(1, .3),
            transform: _Slide(clock.value),
          ).createShader(rect),
          child: child,
        ),
      ),
    );
  }
}

/// A single bone: a rounded bar (or circle) in the skeleton base colour.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 14, this.radius = 8, this.circle = false});
  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: circle ? height : (width ?? double.infinity),
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(color: context.tokens.skeletonBase, shape: circle ? BoxShape.circle : BoxShape.rectangle, borderRadius: circle ? null : BorderRadius.circular(radius)),
    ),
  );
}

/// A bar that takes a fraction of the available width (so lines of text look uneven, like real text).
class _Line extends StatelessWidget {
  const _Line(this.factor, {this.height = 12});
  final double factor;
  final double height;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: factor,
    alignment: Alignment.centerLeft,
    child: SkeletonBox(height: height, radius: height / 2),
  );
}

enum SkeletonLeading { none, circle, tile }

Widget _leading(SkeletonLeading kind, double size) => switch (kind) {
  SkeletonLeading.none => const SizedBox.shrink(),
  SkeletonLeading.circle => SkeletonBox(height: size, circle: true),
  SkeletonLeading.tile => SkeletonBox(width: size, height: size, radius: Radii.tile),
};

/// A content-card shaped placeholder: card chrome (surface, border, radius, shadow) around a title line, [lines] body lines and
/// an optional leading shape. Same footprint as an [AppCard] with text, so loaded content lands without a jump.
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key, this.lines = 2, this.leading = SkeletonLeading.none, this.padding = const EdgeInsets.all(Gaps.lg)});
  final int lines;
  final SkeletonLeading leading;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: padding,
    child: Shimmer(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leading != SkeletonLeading.none) ...[_leading(leading, 44), const SizedBox(width: Gaps.md)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const _Line(.55, height: 16),
                for (var i = 0; i < lines; i++) ...[const SizedBox(height: Gaps.sm), _Line(i.isEven ? .92 : .7)],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// A list-tile shaped placeholder (tinted square, two lines, chevron stub): same footprint as an `AppListTile`.
class SkeletonTile extends StatelessWidget {
  const SkeletonTile({super.key});

  @override
  Widget build(BuildContext context) => const AppCard(
    padding: EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
    child: Shimmer(
      child: Row(
        children: [
          SkeletonBox(width: 44, height: 44, radius: Radii.tile),
          SizedBox(width: Gaps.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [_Line(.6, height: 14), SizedBox(height: 8), _Line(.85)]),
          ),
          SizedBox(width: Gaps.md),
          SkeletonBox(width: 10, height: 16, radius: 4),
        ],
      ),
    ),
  );
}

/// A hero-card shaped placeholder (rounded 20, 148 dp by default): the whole card is one shimmering bone.
class SkeletonHero extends StatelessWidget {
  const SkeletonHero({super.key, this.height = 148});
  final double height;

  @override
  Widget build(BuildContext context) => Shimmer(
    child: SkeletonBox(height: height, radius: Radii.xl),
  );
}

/// A generic loading list of tile-shaped bones, one shared shimmer. (API unchanged: [count], [padding].)
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 4, this.padding = const EdgeInsets.symmetric(horizontal: Gaps.page)});
  final int count;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: ShimmerScope(
      child: Padding(
        padding: padding,
        child: Column(
          children: [
            for (var i = 0; i < count; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: Gaps.sm),
                child: SkeletonTile(),
              ),
          ],
        ),
      ),
    ),
  );
}
