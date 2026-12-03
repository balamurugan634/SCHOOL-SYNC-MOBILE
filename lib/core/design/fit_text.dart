import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Short labels (tab names, tile captions, quick-action names) that must never break in the middle of a word.
///
/// Wraps at word breaks like any [Text]; if the longest single word is wider than the space, the whole label shrinks (down to
/// [minScale] of its size) so the word fits whole. Below that it ends with an ellipsis. Use it for one to three short words,
/// not for sentences.
class FitText extends StatelessWidget {
  const FitText(this.text, {super.key, this.style, this.maxLines = 2, this.textAlign, this.minScale = .78});

  final String text;
  final TextStyle? style;
  final int maxLines;
  final TextAlign? textAlign;
  final double minScale;

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(
      builder: (context, box) {
        var k = 1.0;
        if (box.maxWidth.isFinite && box.maxWidth > 0) {
          final scaler = MediaQuery.textScalerOf(context);
          final dir = Directionality.of(context);
          var longest = 0.0;
          for (final word in text.split(RegExp(r'\s+'))) {
            if (word.isEmpty) continue;
            final tp = TextPainter(
              text: TextSpan(text: word, style: base),
              textDirection: dir,
              textScaler: scaler,
              maxLines: 1,
            )..layout();
            longest = math.max(longest, tp.width);
            tp.dispose();
          }
          // A margin: a word that fits to the pixel can still be cut with an ellipsis by rounding.
          if (longest > box.maxWidth * .98) k = math.max(minScale, box.maxWidth * .96 / longest);
        }
        return Text(
          text,
          maxLines: maxLines,
          textAlign: textAlign,
          overflow: TextOverflow.ellipsis,
          style: k < 1 ? base.copyWith(fontSize: (base.fontSize ?? 14) * k) : style,
        );
      },
    );
  }
}
