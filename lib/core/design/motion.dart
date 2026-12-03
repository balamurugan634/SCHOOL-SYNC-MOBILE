import 'package:flutter/material.dart';

/// Durations and curves of the mobile refresh (design.md "Mobile refresh", docs/design-system.md).
///
///   fast (120 - 160 ms)  press release, chips, hover/focus, icon swaps
///   base (220 - 280 ms)  entrances, tab fades, switchers, small sheets
///   slow (350 - 450 ms)  counters, rings, hero entrances, bottom sheets
///
/// Everything decelerates into place (emphasized decelerate) and leaves with an accelerate curve. Never delay an action for an
/// animation, and never animate in a build loop: use these constants with implicit animations or one controller per widget.
abstract final class Motion {
  /// Press feedback (scale down on touch).
  static const Duration press = Duration(milliseconds: 90);

  /// Reduce-motion replacement for any movement: a short fade.
  static const Duration reduced = Duration(milliseconds: 120);

  /// Chips, icon swaps, hover, focus, tooltips.
  static const Duration fast = Duration(milliseconds: 150);

  /// Entrances, switchers, tab changes, menus.
  static const Duration base = Duration(milliseconds: 240);

  /// Counters, rings, hero entrances, bottom sheets.
  static const Duration slow = Duration(milliseconds: 400);

  /// Page transitions (never more than 250 ms in).
  static const Duration page = Duration(milliseconds: 250);

  /// Page transitions going back.
  static const Duration pageReverse = Duration(milliseconds: 200);

  /// Delay step between siblings of a staggered entrance.
  static const Duration stagger = Duration(milliseconds: 50);

  /// Material standard easing (things that move within the screen).
  static const Curve standard = Cubic(.2, 0, 0, 1);

  /// Enter: starts fast, settles gently (emphasized decelerate).
  static const Curve enter = Cubic(.05, .7, .1, 1);

  /// Exit: starts slow, leaves fast (emphasized accelerate).
  static const Curve exit = Cubic(.3, 0, .8, .15);

  /// The default curve of the refresh: emphasized decelerate.
  static const Curve emphasized = enter;

  /// A tiny overshoot for pops (badges, quick-action tiles). Never for page-level movement.
  static const Curve pop = Cubic(.34, 1.45, .64, 1);

  /// Distance of an entrance rise in dp. Small on purpose: content settles, it does not fly.
  static const double rise = 12;
}

/// The single reduce-motion check: honours the system "remove animations" switch (`MediaQuery.disableAnimations`).
///
/// When it is true, skip every movement (slides, scales, parallax, loops, count-ups, shimmer) and use at most a short fade
/// ([Motion.reduced]). All widgets of the design system call this; custom animations must too.
bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// "Play once per app session" registry for first-load entrances (dashboard reveals), so a tab switch or a pull-to-refresh does
/// not replay them. `PlayOnce.first('student-home')` is true exactly once. Tests can call [reset].
abstract final class PlayOnce {
  static final Set<String> _seen = {};

  static bool first(String key) => _seen.add(key);

  @visibleForTesting
  static void reset() => _seen.clear();
}

/// Entrance: a fade plus a small rise ([Motion.rise] dp by default), once, when the widget first appears.
///
/// * [delay] postpones the start (use [Staggered] for lists and columns).
/// * [once] plays only the first time that key is seen in the session ([PlayOnce]).
/// * With reduce motion on there is no rise and no delay: a [Motion.reduced] fade only.
///
/// Implemented with a [TweenAnimationBuilder] and an `Interval`, so there are no timers and `pumpAndSettle` completes.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.delay = Duration.zero, this.duration = Motion.base, this.offset = const Offset(0, Motion.rise), this.curve = Motion.emphasized, this.once});

  final Widget child;
  final Duration delay;
  final Duration duration;

  /// Where it starts relative to its resting place, in dp (`Offset(0, 12)` rises 12 dp; `Offset(-12, 0)` slides in from the left).
  final Offset offset;
  final Curve curve;
  final String? once;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> {
  late final bool _play = widget.once == null || PlayOnce.first(widget.once!);

  @override
  Widget build(BuildContext context) {
    if (!_play) return widget.child;
    final reduce = reduceMotion(context);
    final delay = reduce ? Duration.zero : widget.delay;
    final duration = reduce ? Motion.reduced : widget.duration;
    final total = duration + delay;
    final start = total.inMicroseconds == 0 ? 0.0 : delay.inMicroseconds / total.inMicroseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: reduce ? Curves.easeOut : widget.curve),
      child: widget.child,
      builder: (context, v, child) {
        final opacity = v.clamp(0.0, 1.0);
        if (reduce || widget.offset == Offset.zero) return Opacity(opacity: opacity, child: child);
        return Opacity(
          opacity: opacity,
          child: Transform.translate(offset: widget.offset * (1 - v), child: child),
        );
      },
    );
  }
}

/// Children that enter one after another (a small delay each), for the first load of a dashboard or a short list.
///
/// Only the first [maxAnimated] children animate (default 8) and the delay stops growing there, so a long list never waits:
/// children past the cap simply appear. Builds a [Column] (or [Row] with `axis: Axis.horizontal`); inside a `ListView` or
/// `SliverList` use [Staggered.wrap] on the list of children instead.
class Staggered extends StatelessWidget {
  const Staggered({
    super.key,
    required this.children,
    this.step = Motion.stagger,
    this.maxAnimated = 8,
    this.axis = Axis.vertical,
    this.crossAxisAlignment = CrossAxisAlignment.start,
    this.mainAxisSize = MainAxisSize.min,
    this.offset = const Offset(0, Motion.rise),
    this.once,
  });

  final List<Widget> children;
  final Duration step;
  final int maxAnimated;
  final Axis axis;
  final CrossAxisAlignment crossAxisAlignment;
  final MainAxisSize mainAxisSize;
  final Offset offset;

  /// Play only the first time per session (each child gets `'$once:$index'`).
  final String? once;

  /// The delay of child [index]: `step * index`, never beyond `step * (maxAnimated - 1)`.
  static Duration delayFor(int index, {Duration step = Motion.stagger, int maxAnimated = 8}) {
    if (maxAnimated <= 0) return Duration.zero;
    final i = index < 0 ? 0 : (index > maxAnimated - 1 ? maxAnimated - 1 : index);
    return step * i;
  }

  /// [children] with the first [maxAnimated] wrapped in a [FadeSlideIn], for use in `ListView(children: ...)`.
  static List<Widget> wrap(List<Widget> children, {Duration step = Motion.stagger, int maxAnimated = 8, Offset offset = const Offset(0, Motion.rise), String? once}) => [
    for (final (i, c) in children.indexed)
      if (i < maxAnimated)
        FadeSlideIn(
          delay: delayFor(i, step: step, maxAnimated: maxAnimated),
          offset: offset,
          once: once == null ? null : '$once:$i',
          child: c,
        )
      else
        c,
  ];

  @override
  Widget build(BuildContext context) {
    final items = wrap(children, step: step, maxAnimated: maxAnimated, offset: offset, once: once);
    return axis == Axis.vertical
        ? Column(crossAxisAlignment: crossAxisAlignment, mainAxisSize: mainAxisSize, children: items)
        : Row(crossAxisAlignment: crossAxisAlignment, mainAxisSize: mainAxisSize, children: items);
  }
}
