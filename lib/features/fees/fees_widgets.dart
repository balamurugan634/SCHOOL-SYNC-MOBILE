import 'package:flutter/material.dart';

import '../../core/design/design.dart';

/// One line of a fee breakdown: a label on the left, an amount on the right (tabular figures, wraps at large text).
class FeeLine extends StatelessWidget {
  const FeeLine(this.label, this.amount, {super.key, this.bold = false, this.color, this.note});
  final String label;
  final String amount;
  final bool bold;
  final Color? color;

  /// A quiet second line under the label (a category, a discount).
  final String? note;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final style = (bold ? context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w700) : context.text.bodyMedium)?.copyWith(color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: style?.copyWith(color: color ?? (bold ? t.text : t.textSecondary))),
                if (note != null) Text(note!, style: context.text.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: Gaps.md),
          Text(amount, textAlign: TextAlign.end, style: style?.copyWith(color: color ?? t.text, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }
}

/// A soft well that closes a breakdown with the line that matters ("Balance", "Amount paid").
class FeeTotalWell extends StatelessWidget {
  const FeeTotalWell({super.key, required this.label, required this.amount, this.tone = StatusTone.brand});
  final String label;
  final String amount;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = switch (tone) {
      StatusTone.success => t.successPalette,
      StatusTone.danger => t.dangerPalette,
      StatusTone.warning => t.warningPalette,
      _ => t.brandPalette,
    };
    return Container(
      margin: const EdgeInsets.only(top: Gaps.sm),
      padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.md),
      decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(Radii.md)),
      child: Row(
        children: [
          Expanded(child: Text(label, style: context.text.titleSmall?.copyWith(color: p.fg, fontWeight: FontWeight.w700))),
          const SizedBox(width: Gaps.md),
          Text(amount, style: figureStyle(context, size: 20, color: p.fg)),
        ],
      ),
    );
  }
}

/// A circle that pops in and a check mark that draws itself: "it worked". Static with reduce motion.
class SuccessCheck extends StatelessWidget {
  const SuccessCheck({super.key, this.size = 104});
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reduce = reduceMotion(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: reduce ? 1 : 0, end: 1),
        duration: reduce ? Duration.zero : const Duration(milliseconds: 760),
        curve: Curves.linear,
        builder: (context, v, _) {
          final pop = Motion.pop.transform((v / .5).clamp(0.0, 1.0));
          final draw = Curves.easeOutCubic.transform(((v - .4) / .6).clamp(0.0, 1.0));
          return SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.scale(scale: pop, child: Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: t.successTint))),
                Transform.scale(
                  scale: .72 * pop,
                  child: Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: t.successBright)),
                ),
                CustomPaint(size: Size.square(size), painter: _CheckPainter(progress: draw, color: Colors.white)),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final s = size.width;
    final path = Path()
      ..moveTo(s * .34, s * .52)
      ..lineTo(s * .45, s * .63)
      ..lineTo(s * .67, s * .39);
    final metric = path.computeMetrics().first;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * .07
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(metric.extractPath(0, metric.length * progress), p);
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.progress != progress || old.color != color;
}
