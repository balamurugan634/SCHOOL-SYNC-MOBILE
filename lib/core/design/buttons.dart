import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'press_scale.dart';
import 'theme.dart';
import 'tokens.dart';

/// Brand call-to-action (52 dp): a deep-teal gradient fill (bright start, solid end; white text stays >= 4.5:1 across it), a
/// press scale, and a loading state whose spinner replaces the label IN PLACE so the width never changes.
/// Vermilion is never a primary button (design.md 2.3): this always uses the school's brand.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.loading = false, this.icon, this.trailingIcon, this.haptic = false});

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final IconData? trailingIcon;

  /// A light click when pressed (use on the one decisive action of a screen: pay, submit, sign in).
  final bool haptic;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final active = onPressed != null;
    final enabled = active && !loading;
    return Semantics(
      container: true,
      child: PressFeedback(
        enabled: enabled,
        child: AnimatedContainer(
          duration: Motion.fast,
          decoration: BoxDecoration(
            borderRadius: Radii.field,
            gradient: active ? t.brand.gradient : null,
            color: active ? null : t.subtle,
            boxShadow: enabled && !t.dark ? [BoxShadow(color: t.brand.solid.withValues(alpha: .22), blurRadius: 14, offset: const Offset(0, 6))] : const [],
          ),
          child: FilledButton(
            onPressed: enabled
                ? () {
                    if (haptic) HapticFeedback.lightImpact();
                    onPressed!();
                  }
                : null,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              foregroundColor: t.brand.onSolid,
              disabledForegroundColor: loading ? t.brand.onSolid : t.inkDisabled,
              overlayColor: t.brand.onSolid.withValues(alpha: .12),
              shadowColor: Colors.transparent,
            ),
            // Loading keeps the label's width: the spinner fades in over the (invisible) label.
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedOpacity(
                  opacity: loading ? 0 : 1,
                  duration: Motion.fast,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
                      Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                      if (trailingIcon != null) ...[const SizedBox(width: 8), Icon(trailingIcon, size: 20)],
                    ],
                  ),
                ),
                if (loading)
                  Semantics(
                    label: 'Loading',
                    liveRegion: true,
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: t.brand.onSolid)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Surface + 1 px border secondary action (52 dp), with the same press feedback as [PrimaryButton].
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({super.key, required this.label, required this.onPressed, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => PressFeedback(
    enabled: onPressed != null,
    child: OutlinedButton(
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    ),
  );
}

/// Quiet text action ("Skip", "Not now").
class GhostButton extends StatelessWidget {
  const GhostButton({super.key, required this.label, required this.onPressed, this.color});

  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(foregroundColor: color),
    child: Text(label),
  );
}
