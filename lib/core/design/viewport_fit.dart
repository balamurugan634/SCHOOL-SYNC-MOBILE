import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';

/// The largest system text size the app follows. Phones can go to 200 %, which no phone layout survives; 130 % is the size where
/// "Large" font settings still read well and every screen still fits. Raise it only after checking the screens at that size.
const double kMaxTextScale = 1.3;

/// Phones narrower than this (dp) get slightly smaller text, down to [kCompactFloor] at 320 dp and below.
const double kCompactWidth = 375;
const double kCompactFloor = 0.92;

/// The text scaler the app really uses: the system's, capped at [kMaxTextScale], then eased down a little on narrow phones
/// (360 dp is about 4 % smaller, 320 dp about 8 %) so labels that fit on a 390 dp phone also fit on a 360 dp one.
TextScaler fitTextScaler(TextScaler system, double width) {
  final system14 = system.scale(14) / 14;
  final capped = system14.clamp(0.85, kMaxTextScale).toDouble();
  final compact = (width / kCompactWidth).clamp(kCompactFloor, 1.0).toDouble();
  return TextScaler.linear(capped * compact);
}

/// Applies [fitTextScaler] to everything below it. Place it once, just under the app's `MaterialApp` builder.
class ViewportFit extends StatelessWidget {
  const ViewportFit({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(textScaler: fitTextScaler(mq.textScaler, mq.size.width)),
      child: child,
    );
  }
}

/// Keeps scrolled content from running under the status bar / camera notch: while the page below is scrolled, a strip as tall as
/// the top inset in the page colour (fading out just below it) fades in over the clock and icons; at the top of the page it is
/// invisible, so headers keep their own look. [child] is the screen; this widget fills the same space.
class StatusBarScrim extends StatefulWidget {
  const StatusBarScrim({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  @override
  State<StatusBarScrim> createState() => _StatusBarScrimState();
}

class _StatusBarScrimState extends State<StatusBarScrim> {
  static const double _fade = 10;
  bool _under = false;

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final under = n.metrics.pixels > 2;
    if (under != _under) setState(() => _under = under);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bg = context.tokens.bg;
    return Stack(
      children: [
        Positioned.fill(
          child: NotificationListener<ScrollNotification>(onNotification: _onScroll, child: widget.child),
        ),
        if (widget.enabled && top > 0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + _fade,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _under ? 1 : 0,
                duration: reduceMotion(context) ? Duration.zero : Motion.fast,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [bg, bg, bg.withValues(alpha: 0)], stops: [0, top / (top + _fade), 1]),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
