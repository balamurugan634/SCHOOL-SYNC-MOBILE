import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart';
import 'press_scale.dart';
import 'theme.dart';
import 'tokens.dart';

/// How a [HeroCard] is coloured. Text colour is chosen for AA contrast on every part of the gradient.
///
/// * [brand]: the school's deep brand gradient with white text (the default; one per screen at most).
/// * [soft]: a pale brand wash with ink text (calmer: events, announcements, "keep learning").
/// * [accent]: a pale coral wash with ink text (celebration, today, highlights; never a button).
enum HeroTone { brand, soft, accent }

/// The big friendly card at the top of a screen: gradient, soft shapes, eyebrow + title + subtitle, an optional call-to-action
/// pill, an optional [trailing] illustration slot (decorative, hidden at very large text sizes) and an optional [bottom] widget
/// (a progress bar, a chip row).
///
/// * Whole card tappable with [onTap]; the CTA pill has its own [onCta] (48 dp target).
/// * Enters with a fade and a small rise unless `animate: false` (use [playOnceKey] to play only on the session's first show).
/// * Light: soft raised shadow. Dark: border only, gradient made from the dark brand.
/// * Semantics: one node reading eyebrow, title, subtitle (override with [semanticLabel]).
class HeroCard extends StatelessWidget {
  const HeroCard({
    super.key,
    required this.title,
    this.eyebrow,
    this.subtitle,
    this.ctaLabel,
    this.onCta,
    this.onTap,
    this.trailing,
    this.bottom,
    this.tone = HeroTone.brand,
    this.semanticLabel,
    this.animate = true,
    this.playOnceKey,
    this.minHeight = 132,
    this.titleWidget,
  });

  final String title;
  final String? eyebrow;
  final String? subtitle;
  final String? ctaLabel;
  final VoidCallback? onCta;
  final VoidCallback? onTap;

  /// An illustration or icon tile at the right (about 72 - 104 dp square). Decorative.
  final Widget? trailing;
  final Widget? bottom;
  final HeroTone tone;
  final String? semanticLabel;
  final bool animate;
  final String? playOnceKey;
  final double minHeight;

  /// Replaces the [title] text on screen (an animated figure, a rich line). [title] is still what screen readers read.
  final Widget? titleWidget;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (gradient, fg, subFg, shape) = switch (tone) {
      HeroTone.brand => (t.brand.gradient, t.brand.onSolid, t.brand.onSolid.withValues(alpha: .88), t.brand.onSolid),
      HeroTone.soft => (
        LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            t.brand.soft,
            Color.alphaBlend(t.brand.bright.withValues(alpha: t.dark ? .16 : .22), t.brand.soft),
          ],
        ),
        t.text,
        t.textSecondary,
        t.brand.bright,
      ),
      HeroTone.accent => (
        LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            t.accentSoft,
            Color.alphaBlend(t.accentBright.withValues(alpha: t.dark ? .14 : .2), t.accentSoft),
          ],
        ),
        t.text,
        t.textSecondary,
        t.accentBright,
      ),
    };
    // The side icon goes first when space is short: smaller on narrow phones, gone at large text, so the words get the room.
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final narrow = MediaQuery.sizeOf(context).width < 400;
    final showTrailing = trailing != null && scale <= (narrow ? 1.2 : 1.6);
    final trailingSize = narrow ? 72.0 : 108.0;
    final ctaBg = tone == HeroTone.brand ? t.brand.onSolid : t.brand.solid;
    final ctaFg = tone == HeroTone.brand ? t.brand.solid : t.brand.onSolid;

    final card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: Radii.hero,
        // brand: a soft shadow tinted with the school colour; pale tones: the plain card shadow
        boxShadow: t.dark ? const [] : (tone == HeroTone.brand ? [BoxShadow(color: t.brand.solid.withValues(alpha: .24), blurRadius: 24, offset: const Offset(0, 10))] : t.shadowCard),
        border: t.dark ? Border.all(color: t.border) : null,
      ),
      child: ClipRRect(
        borderRadius: Radii.hero,
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: gradient),
          child: CustomPaint(
            painter: _HeroShapes(shape.withValues(alpha: tone == HeroTone.brand ? .08 : .16)),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: Padding(
                padding: const EdgeInsets.all(Gaps.lg + 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (eyebrow != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    eyebrow!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.labelMedium?.copyWith(color: subFg, fontWeight: FontWeight.w600, letterSpacing: .2),
                                  ),
                                ),
                              (titleWidget == null ? null : Semantics(label: title, excludeSemantics: true, child: titleWidget)) ??
                                  Text(
                                    title,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.headlineSmall?.copyWith(color: fg, height: 1.2),
                                  ),
                              if (subtitle != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    subtitle!,
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.text.bodyMedium?.copyWith(color: subFg),
                                  ),
                                ),
                              if (ctaLabel != null) ...[const SizedBox(height: Gaps.md), _CtaPill(label: ctaLabel!, onTap: onCta ?? onTap, bg: ctaBg, fg: ctaFg)],
                            ],
                          ),
                        ),
                        if (showTrailing) ...[
                          const SizedBox(width: Gaps.md),
                          ExcludeSemantics(
                            child: SizedBox(width: trailingSize, height: trailingSize, child: FittedBox(child: trailing)),
                          ),
                        ],
                      ],
                    ),
                    if (bottom != null) ...[const SizedBox(height: Gaps.md), bottom!],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final label = semanticLabel ?? [?eyebrow, title, ?subtitle].join('. ');
    Widget out = onTap == null
        ? (semanticLabel == null ? card : Semantics(container: true, label: semanticLabel, excludeSemantics: ctaLabel == null, child: card))
        : PressScale(onTap: onTap, scale: .985, semanticLabel: label, excludeSemantics: onCta == null, child: card);
    if (animate) out = FadeSlideIn(once: playOnceKey, duration: Motion.slow, offset: const Offset(0, 16), child: out);
    return out;
  }
}

class _CtaPill extends StatelessWidget {
  const _CtaPill({required this.label, required this.onTap, required this.bg, required this.fg});
  final String label;
  final VoidCallback? onTap;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) => PressScale(
    onTap: onTap,
    scale: .95,
    haptic: true,
    semanticLabel: label,
    excludeSemantics: true,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Align(
        alignment: Alignment.centerLeft,
        widthFactor: 1,
        heightFactor: 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Radii.pill)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.arrow_forward_rounded, size: 18, color: fg),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Soft background shapes: a big circle top-right, a smaller one low-right and a rounded square bottom-left. Static, cheap.
class _HeroShapes extends CustomPainter {
  _HeroShapes(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    canvas.drawCircle(Offset(size.width * .92, -size.height * .12), size.height * .62, p);
    canvas.drawCircle(Offset(size.width * .66, size.height * 1.02), size.height * .34, p..color = color.withValues(alpha: color.a * .75));
    canvas.save();
    canvas.translate(size.width * .06, size.height * .98);
    canvas.rotate(math.pi / 5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: size.height * .42, height: size.height * .42), const Radius.circular(18)),
      p..color = color.withValues(alpha: color.a * .6),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HeroShapes old) => old.color != color;
}
