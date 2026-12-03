import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';

/// A number that counts up to [value] (from 0 on first show, from the old value when it changes).
///
/// Tabular figures keep the width steady while it runs. Screen readers get the final value only. With reduce motion on it just
/// shows the final value. Use [formatter] for grouping or currency (`(v) => formatInr(v)`), or [prefix]/[suffix] for a unit.
class AnimatedCount extends StatelessWidget {
  const AnimatedCount({
    super.key,
    required this.value,
    this.style,
    this.decimals = 0,
    this.prefix = '',
    this.suffix = '',
    this.duration = Motion.slow,
    this.curve = Motion.emphasized,
    this.formatter,
    this.textAlign,
    this.semanticsLabel,
  });

  final num value;
  final TextStyle? style;
  final int decimals;
  final String prefix;
  final String suffix;
  final Duration duration;
  final Curve curve;

  /// Turns the running number into text. Defaults to `prefix + value.toStringAsFixed(decimals) + suffix`.
  final String Function(double value)? formatter;
  final TextAlign? textAlign;
  final String? semanticsLabel;

  String _format(double v) => formatter?.call(v) ?? '$prefix${v.toStringAsFixed(decimals)}$suffix';

  @override
  Widget build(BuildContext context) {
    final base = (style ?? DefaultTextStyle.of(context).style).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final end = value.toDouble();
    if (reduceMotion(context) || duration == Duration.zero) {
      return Text(_format(end), style: base, textAlign: textAlign);
    }
    return Semantics(
      label: semanticsLabel ?? _format(end),
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: end),
        duration: duration,
        curve: curve,
        builder: (_, v, _) => Text(_format(v), style: base, textAlign: textAlign, maxLines: 1, softWrap: false),
      ),
    );
  }
}

/// A progress ring (0 - 1) that sweeps in when it first appears and glides when the value changes.
///
/// [child] is centred inside (a percentage, an icon). Paints once per frame inside its own [RepaintBoundary]. With reduce motion on
/// it draws the final state. Colours default to the brand ([color]) over its soft tint ([trackColor]).
class AnimatedRing extends StatelessWidget {
  const AnimatedRing({
    super.key,
    required this.value,
    this.size = 72,
    this.strokeWidth = 8,
    this.color,
    this.trackColor,
    this.gradient,
    this.child,
    this.duration = const Duration(milliseconds: 900),
    this.semanticLabel,
  });

  final double value;
  final double size;
  final double strokeWidth;
  final Color? color;
  final Color? trackColor;

  /// Two or more colours along the arc (from the start at 12 o'clock). Overrides [color].
  final List<Color>? gradient;
  final Widget? child;
  final Duration duration;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fill = color ?? t.brand.solid;
    final track = trackColor ?? t.brand.soft;
    final end = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    final reduce = reduceMotion(context);
    // The ring grows with the text size (up to 1.6x) so the number inside always fits.
    final side = MediaQuery.textScalerOf(context).scale(size).clamp(size, size * 1.6);
    return Semantics(
      label: semanticLabel ?? '${(end * 100).round()} percent',
      excludeSemantics: semanticLabel != null,
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: end),
          duration: reduce ? Duration.zero : duration,
          curve: Motion.emphasized,
          builder: (_, v, child) => SizedBox(
            width: side,
            height: side,
            child: CustomPaint(
              painter: _RingPainter(v, fill, track, strokeWidth, gradient),
              child: child == null
                  ? null
                  : Padding(
                      padding: EdgeInsets.all(strokeWidth + 2),
                      child: Center(
                        child: FittedBox(fit: BoxFit.scaleDown, child: child),
                      ),
                    ),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.progress, this.color, this.track, this.stroke, this.gradient);

  final double progress;
  final Color color;
  final Color track;
  final double stroke;
  final List<Color>? gradient;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arc = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(arc, 0, math.pi * 2, false, base);
    if (progress <= 0) return;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    final g = gradient;
    if (g != null && g.length > 1) {
      p.shader = SweepGradient(colors: g, transform: const GradientRotation(-math.pi / 2)).createShader(arc);
    }
    canvas.drawArc(arc, -math.pi / 2, math.pi * 2 * progress.clamp(0.0, 1.0), false, p);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress || old.color != color || old.track != track || old.stroke != stroke || old.gradient != gradient;
}

/// A live indicator: a solid dot with a soft halo that breathes (1.6 s loop).
///
/// The loop runs only while the widget is on screen (tickers stop with the route, the tab and the app in the background) and never
/// when reduce motion is on (a plain dot). It does not change the layout size: the halo overflows the [size] box.
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, this.color, this.size = 8, this.active = true, this.semanticLabel});

  final Color? color;
  final double size;
  final bool active;

  /// Announced to screen readers (for example "Live"). Without it the dot is decorative.
  final String? semanticLabel;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  void _sync() {
    final run = widget.active && !reduceMotion(context);
    if (run && !_c.isAnimating) {
      _c.repeat();
    } else if (!run && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PulseDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? context.tokens.success;
    final s = widget.size;
    // Explicit size: inside the Stack below, a child-less DecoratedBox would collapse to 0 x 0 and the dot itself would vanish.
    final dot = SizedBox(
      width: s,
      height: s,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
    final animated = widget.active && !reduceMotion(context);
    final body = SizedBox(
      width: s,
      height: s,
      child: animated
          ? Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                AnimatedBuilder(
                  animation: _c,
                  builder: (_, _) {
                    final v = Curves.easeOut.transform(_c.value);
                    return Opacity(
                      opacity: (.5 * (1 - v)).clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: 1 + 1.8 * v,
                        child: SizedBox(
                          width: s,
                          height: s,
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                dot,
              ],
            )
          : dot,
    );
    final boxed = RepaintBoundary(child: body);
    return widget.semanticLabel == null ? ExcludeSemantics(child: boxed) : Semantics(label: widget.semanticLabel, child: boxed);
  }
}

/// A count badge that pops when the number changes (and scales in/out when it goes above/back to zero).
///
/// Visual only unless [semanticLabel] is given: put the count into the label of the control it sits on. Shows `99+` above [max].
/// [dot] draws a small unlabelled dot instead of the number. Colours: the accent (vermilion) with white/ink text by default.
class AnimatedBadge extends StatefulWidget {
  const AnimatedBadge({super.key, required this.count, this.max = 99, this.dot = false, this.color, this.onColor, this.borderColor, this.semanticLabel});

  final int count;
  final int max;
  final bool dot;
  final Color? color;
  final Color? onColor;

  /// Ring that separates the badge from what is behind it (usually the surface it sits on).
  final Color? borderColor;
  final String? semanticLabel;

  @override
  State<AnimatedBadge> createState() => _AnimatedBadgeState();
}

class _AnimatedBadgeState extends State<AnimatedBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
  late final Animation<double> _pop = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.28).chain(CurveTween(curve: Curves.easeOut)), weight: 38),
    TweenSequenceItem(tween: Tween(begin: 1.28, end: 1.0).chain(CurveTween(curve: Curves.easeInOutCubic)), weight: 62),
  ]).animate(_c);
  int _last = 0;

  @override
  void initState() {
    super.initState();
    _last = widget.count;
  }

  @override
  void didUpdateWidget(AnimatedBadge old) {
    super.didUpdateWidget(old);
    if (widget.count > 0) _last = widget.count;
    if (widget.count != old.count && widget.count > 0 && old.count > 0 && !reduceMotion(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bg = widget.color ?? t.accent;
    final fg = widget.onColor ?? t.onAccent;
    final visible = widget.count > 0;
    final shown = widget.count > 0 ? widget.count : _last;
    final label = shown > widget.max ? '${widget.max}+' : '$shown';
    final ring = widget.borderColor ?? t.surface;
    final pill = widget.dot
        ? Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              border: Border.all(color: ring, width: 2),
            ),
          )
        : Container(
            constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
            padding: const EdgeInsets.symmetric(horizontal: 5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: ring, width: 2),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              style: context.text.labelSmall?.copyWith(color: fg, fontWeight: FontWeight.w700, fontSize: 11, height: 1.1),
            ),
          );
    final badge = IgnorePointer(
      child: AnimatedScale(
        scale: visible ? 1 : 0,
        duration: reduceMotion(context) ? Duration.zero : Motion.fast,
        curve: visible ? Motion.pop : Motion.exit,
        child: ScaleTransition(scale: _pop, child: pill),
      ),
    );
    return widget.semanticLabel == null ? ExcludeSemantics(child: badge) : Semantics(label: widget.semanticLabel, child: badge);
  }
}

/// Puts an [AnimatedBadge] on the top-right corner of [child] (an icon, an avatar, a tile).
class BadgeOverlay extends StatelessWidget {
  const BadgeOverlay({super.key, required this.child, required this.count, this.dot = false, this.offset = const Offset(6, -6), this.borderColor});

  final Widget child;
  final int count;
  final bool dot;

  /// How far the badge sticks out past the corner (x to the right, y upward negative).
  final Offset offset;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      Positioned(
        right: -offset.dx,
        top: offset.dy,
        child: AnimatedBadge(count: count, dot: dot, borderColor: borderColor),
      ),
    ],
  );
}
