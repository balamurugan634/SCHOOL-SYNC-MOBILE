import 'package:flutter/material.dart';

import '../../core/design/motion.dart';

/// Keeps every tab alive (scroll positions and state survive) and fades through between them: the new tab fades in while
/// settling from 98.5 % to 100 % (180 ms). Reduce motion: a plain 120 ms fade, no scale.
class FadeThroughBranches extends StatefulWidget {
  const FadeThroughBranches({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<FadeThroughBranches> createState() => _FadeThroughBranchesState();
}

class _FadeThroughBranchesState extends State<FadeThroughBranches> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 180), value: 1);

  @override
  void didUpdateWidget(FadeThroughBranches old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _c.duration = reduceMotion(context) ? Motion.reduced : const Duration(milliseconds: 180);
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          i == widget.index
              ? FadeTransition(
                  opacity: CurvedAnimation(parent: _c, curve: Curves.easeOut),
                  child: reduce
                      ? widget.children[i]
                      : ScaleTransition(
                          scale: Tween<double>(begin: .985, end: 1).animate(CurvedAnimation(parent: _c, curve: Motion.emphasized)),
                          child: widget.children[i],
                        ),
                )
              : Offstage(child: TickerMode(enabled: false, child: widget.children[i])),
      ],
    );
  }
}
