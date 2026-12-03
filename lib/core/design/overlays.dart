import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';
import 'tokens.dart';

/// A bottom sheet with the refresh's motion: it rises with an emphasized decelerate (400 ms) and leaves quickly (240 ms); with
/// reduce motion it just fades. Visuals (radius 24, drag handle, scrim) come from the theme's `BottomSheetThemeData`.
/// Prefer this over a bare `showModalBottomSheet` in new code.
Future<T?> showAppSheet<T>(BuildContext context, {required WidgetBuilder builder, bool isScrollControlled = true, bool useSafeArea = true, bool isDismissible = true, bool enableDrag = true}) =>
    showModalBottomSheet<T>(
      context: context,
      builder: builder,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      sheetAnimationStyle: reduceMotion(context)
          ? const AnimationStyle(duration: Motion.reduced, reverseDuration: Motion.reduced, curve: Curves.easeOut, reverseCurve: Curves.easeIn)
          : const AnimationStyle(duration: Motion.slow, reverseDuration: Motion.base, curve: Motion.enter, reverseCurve: Motion.exit),
    );

/// A dialog with the refresh's motion (fade + a small scale up, 240 ms in, 150 ms out). Prefer over a bare `showDialog`.
Future<T?> showAppDialog<T>(BuildContext context, {required WidgetBuilder builder, bool barrierDismissible = true}) => showDialog<T>(
  context: context,
  builder: builder,
  barrierDismissible: barrierDismissible,
  animationStyle: reduceMotion(context)
      ? const AnimationStyle(duration: Motion.reduced, reverseDuration: Motion.reduced, curve: Curves.easeOut, reverseCurve: Curves.easeIn)
      : const AnimationStyle(duration: Motion.base, reverseDuration: Motion.fast, curve: Motion.enter, reverseCurve: Motion.exit),
);

/// The standard body of a chooser sheet: a title row with a close button (48 dp), then [child], padded and safe-area aware.
class SheetFrame extends StatelessWidget {
  const SheetFrame({super.key, required this.title, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(header: true, child: Text(title, style: context.text.headlineSmall)),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(subtitle!, style: context.text.bodySmall),
                        ),
                    ],
                  ),
                ),
                IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded)),
              ],
            ),
            const SizedBox(height: Gaps.md),
            child,
          ],
        ),
      ),
    );
  }
}
