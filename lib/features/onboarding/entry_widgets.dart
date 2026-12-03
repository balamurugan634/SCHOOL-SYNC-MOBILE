import 'package:flutter/material.dart';

import '../../core/design/design.dart';

/// Small building blocks shared by the entry screens (splash, onboarding, find school, login, lock, primers).
/// Everything here is decorative or motion only; it never changes what a screen does.

/// A soft brand wash with two translucent circles, for the top of a gate screen. Decorative: excluded from semantics.
/// With [fill] it covers its parent (a [Stack] child), otherwise it is [height] dp tall.
class SoftBackdrop extends StatelessWidget {
  const SoftBackdrop({super.key, this.height = 280, this.fill = false});

  final double height;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final wash = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [t.brand.soft, t.bg]),
      ),
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              top: -box.maxWidth * .22,
              right: -box.maxWidth * .18,
              child: _Disc(
                size: box.maxWidth * .62,
                color: t.brand.bright.withValues(alpha: t.dark ? .10 : .12),
              ),
            ),
            Positioned(
              top: box.maxHeight * .5,
              right: -box.maxWidth * .1,
              child: _Disc(
                size: box.maxWidth * .26,
                color: t.accentBright.withValues(alpha: t.dark ? .06 : .10),
              ),
            ),
          ],
        ),
      ),
    );
    // On a tablet the screen is a centred column: fade the wash out at its sides, or it ends in a hard edge like a box.
    final soft = MediaQuery.sizeOf(context).width >= kTabletShortestSide
        ? ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(colors: [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)], stops: [0, .22, .78, 1]).createShader(bounds),
            child: wash,
          )
        : wash;
    return ExcludeSemantics(
      child: fill ? soft : SizedBox(height: height, width: double.infinity, child: soft),
    );
  }
}

class _Disc extends StatelessWidget {
  const _Disc({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}

/// Page dots: the active one stretches into a pill (animated), the others stay round. Announces "Page n of N" (or [label]).
class AnimatedDots extends StatelessWidget {
  const AnimatedDots({super.key, required this.count, required this.index, this.label});

  final int count;
  final int index;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final duration = reduceMotion(context) ? Motion.reduced : Motion.base;
    return Semantics(
      label: label ?? 'Page ${index + 1} of $count',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: duration,
                curve: Motion.standard,
                margin: EdgeInsets.only(right: i == count - 1 ? 0 : 6),
                width: i == index ? 24 : 8,
                height: 8,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.pill), color: i == index ? t.brand.solid : t.borderStrong),
              ),
          ],
        ),
      ),
    );
  }
}

/// A soft brand ring around a field while it (or a child of it) has focus. Wrap a `TextField` / `TextFormField`.
///
/// Drawn as a plain 3 dp translucent border just outside the field (no layout change, no blur, no shadow, no opacity layer), so it
/// is cheap and renders the same on every GPU, software GL included. A blurred shadow here once turned the whole window grey on an
/// emulator the moment the field took focus.
class FocusGlow extends StatefulWidget {
  const FocusGlow({super.key, required this.child, this.radius = Radii.md});

  final Widget child;
  final double radius;

  @override
  State<FocusGlow> createState() => _FocusGlowState();
}

class _FocusGlowState extends State<FocusGlow> {
  static const double _ring = 3;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final on = t.brand.bright.withValues(alpha: t.dark ? .30 : .35);
    // Fade between two shades of the same colour (never through transparent black).
    final off = t.brand.bright.withValues(alpha: 0);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (f) => setState(() => _focused = f),
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.passthrough,
        children: [
          Positioned(
            left: -_ring,
            top: -_ring,
            right: -_ring,
            bottom: -_ring,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: AnimatedContainer(
                  duration: reduceMotion(context) ? Duration.zero : Motion.fast,
                  curve: Motion.standard,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(widget.radius + _ring),
                    border: Border.all(color: _focused ? on : off, width: _ring),
                  ),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

/// A short sideways shake each time [trigger] changes (a failed sign-in). No motion with reduce motion; nothing at first build.
class Shake extends StatelessWidget {
  const Shake({super.key, required this.trigger, required this.child});

  final int trigger;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (trigger == 0 || reduceMotion(context)) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey(trigger),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOut,
      child: child,
      builder: (context, v, child) => Transform.translate(offset: Offset(_wave(v) * 7 * (1 - v), 0), child: child),
    );
  }

  static double _wave(double v) {
    // Three quick swings; no dart:math import needed for a fixed triangle wave.
    final p = (v * 3) % 1;
    return p < .5 ? p * 4 - 1 : 3 - p * 4;
  }
}

/// A tinted rounded tile holding the product mark or a school logo, with a soft shadow: the "logo on a card" of gate screens.
class LogoPlate extends StatelessWidget {
  const LogoPlate({super.key, required this.child, this.size = 88});

  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(size * .28),
        border: Border.all(color: t.border),
        boxShadow: t.shadowRaised,
      ),
      child: child,
    );
  }
}
