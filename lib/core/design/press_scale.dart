import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion.dart';

/// Tap target with press feedback: the child scales down a little while touched and springs back (90 ms).
///
/// * [haptic] adds a light selection click on tap (use it for tabs, toggles and primary actions, not for every row).
/// * With reduce motion on, the scale is replaced by a quiet fade, so there is still feedback without movement.
/// * Give it a child of at least 48 x 48 dp; it does not add size. The semantic label is announced as a button.
/// * Pass only [onTap]/[onLongPress] you really handle; a null pair makes it a plain, non-interactive wrapper.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.scale = .97,
    this.haptic = false,
    this.excludeSemantics = false,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;

  /// Scale while pressed (1 = none). Use .94 - .98; smaller things can shrink more.
  final double scale;
  final bool haptic;

  /// Hide the child's own semantics and expose only [semanticLabel] (use when the child is purely visual).
  final bool excludeSemantics;
  final HitTestBehavior behavior;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  void _tap() {
    if (widget.haptic) HapticFeedback.selectionClick();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final reduce = reduceMotion(context);
    final Widget visual = reduce
        ? AnimatedOpacity(opacity: _down ? .7 : 1, duration: Motion.reduced, child: widget.child)
        : AnimatedScale(scale: _down ? widget.scale : 1, duration: Motion.press, curve: Motion.standard, child: widget.child);
    return Semantics(
      button: enabled,
      enabled: enabled,
      label: widget.semanticLabel,
      excludeSemantics: widget.excludeSemantics,
      child: GestureDetector(
        behavior: widget.behavior,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapCancel: () => _set(false),
        onTapUp: (_) => _set(false),
        onTap: widget.onTap == null ? null : _tap,
        onLongPress: widget.onLongPress,
        child: visual,
      ),
    );
  }
}

/// Press feedback for a child that already handles its own taps (buttons, text fields' icon buttons): scales it down while a
/// pointer is on it. Unlike [PressScale] it never competes for the tap, so it wraps `FilledButton` and friends safely.
/// Reduce motion: no movement.
class PressFeedback extends StatefulWidget {
  const PressFeedback({super.key, required this.child, this.enabled = true, this.scale = .98});
  final Widget child;
  final bool enabled;
  final double scale;

  @override
  State<PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<PressFeedback> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final move = widget.enabled && !reduceMotion(context);
    return Listener(
      onPointerDown: move ? (_) => _set(true) : null,
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(scale: _down && move ? widget.scale : 1, duration: Motion.press, curve: Motion.standard, child: widget.child),
    );
  }
}
