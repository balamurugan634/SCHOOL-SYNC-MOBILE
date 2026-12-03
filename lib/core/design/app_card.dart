import 'package:flutter/material.dart';

import 'press_scale.dart';
import 'theme.dart';
import 'tokens.dart';

/// [surface]: white card, hairline border, soft shadow. [subtle]: a quiet filled well, no border. [outlined]: transparent with a border.
/// [tinted]: the school colour's soft tint (highlights, "today" cards). [raised]: like [surface] with a deeper shadow.
enum CardTone { surface, subtle, outlined, tinted, raised }

/// Mobile refresh card: surface + 1 px soft border + 16 dp radius + a very soft ink shadow (light mode only; dark mode is
/// border-only). With [onTap] it scales slightly under the finger ([PressScale]) and announces itself as a button.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(Gaps.lg), this.tone = CardTone.surface, this.semanticLabel, this.radius, this.color});

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final CardTone tone;
  final String? semanticLabel;

  /// Corner radius; defaults to [Radii.lg] (16).
  final double? radius;

  /// Overrides the fill (for example a feature tint). The border and shadow of [tone] stay.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final r = BorderRadius.circular(radius ?? Radii.lg);
    final (bg, border, shadows) = switch (tone) {
      CardTone.surface => (t.surface, t.border, t.shadowCard),
      CardTone.raised => (t.surface, t.border, t.shadowRaised),
      CardTone.subtle => (t.subtle, Colors.transparent, const <BoxShadow>[]),
      CardTone.outlined => (Colors.transparent, t.border, const <BoxShadow>[]),
      CardTone.tinted => (t.brand.soft, Colors.transparent, const <BoxShadow>[]),
    };
    // A transparent Material keeps ink (ripples of InkWell/ListTile children) painting above the card fill.
    final body = Material(
      type: MaterialType.transparency,
      child: Padding(padding: padding, child: child),
    );
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? bg,
        borderRadius: r,
        border: border == Colors.transparent ? null : Border.all(color: border),
        boxShadow: shadows,
      ),
      child: ClipRRect(borderRadius: r, child: body),
    );
    if (onTap == null) return Semantics(label: semanticLabel, container: semanticLabel != null, child: card);
    return PressScale(onTap: onTap, scale: .985, semanticLabel: semanticLabel, child: card);
  }
}
