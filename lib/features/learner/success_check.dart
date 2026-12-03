import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design/design.dart';

/// A green check in a disc that pops in once: the "it worked" moment after a submission. With reduce motion it just appears.
class SuccessCheck extends StatefulWidget {
  const SuccessCheck({super.key, this.size = 48});
  final double size;

  @override
  State<SuccessCheck> createState() => _SuccessCheckState();
}

class _SuccessCheckState extends State<SuccessCheck> {
  @override
  void initState() {
    super.initState();
    HapticFeedback.lightImpact();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reduce = reduceMotion(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduce ? 1 : 0, end: 1),
        duration: reduce ? Duration.zero : Motion.slow,
        curve: Motion.pop,
        builder: (_, v, _) => Transform.scale(
          scale: v.clamp(0.0, 1.4),
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(color: t.success, shape: BoxShape.circle),
            child: Icon(Icons.check_rounded, size: widget.size * .6, color: t.dark ? t.bg : Colors.white),
          ),
        ),
      ),
    );
  }
}
