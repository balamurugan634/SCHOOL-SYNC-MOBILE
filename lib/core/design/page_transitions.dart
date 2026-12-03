import 'package:animations/animations.dart';
import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';

/// The three page transitions of the refresh (all <= 250 ms in, 200 ms out, emphasized decelerate):
///
/// * [PageMotion.sharedAxis]: pushing a screen inside a flow (list to detail, step to step): a small horizontal shift plus fade.
/// * [PageMotion.fadeThrough]: unrelated destinations and gates (splash, tabs, lock, session changes): fade out, then in.
/// * [PageMotion.slideUp]: modal, full-screen routes (`fullscreenDialog`): rises 18 % of the screen with a fade.
///
/// With reduce motion on, all three become a short fade (no movement).
enum PageMotion { sharedAxis, fadeThrough, slideUp }

/// Builds the transition of [kind] for [child]. Used by the theme's page transitions and by the router's custom pages.
Widget buildPageMotion(BuildContext context, PageMotion kind, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
  if (reduceMotion(context)) {
    return FadeTransition(
      opacity: CurvedAnimation(
        parent: animation,
        curve: const Interval(0, .6, curve: Curves.easeOut),
      ),
      child: child,
    );
  }
  final fill = context.tokens.bg;
  switch (kind) {
    case PageMotion.sharedAxis:
      return SharedAxisTransition(animation: animation, secondaryAnimation: secondaryAnimation, transitionType: SharedAxisTransitionType.horizontal, fillColor: fill, child: child);
    case PageMotion.fadeThrough:
      return FadeThroughTransition(animation: animation, secondaryAnimation: secondaryAnimation, fillColor: fill, child: child);
    case PageMotion.slideUp:
      final curved = CurvedAnimation(parent: animation, curve: Motion.enter, reverseCurve: Motion.exit);
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0, .6, curve: Curves.easeOut),
          reverseCurve: const Interval(.4, 1, curve: Curves.easeIn),
        ),
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, .18), end: Offset.zero).animate(curved),
          child: child,
        ),
      );
  }
}

/// The app-wide page transitions builder (Android and iOS): shared axis for pushes, slide-up for `fullscreenDialog` routes.
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder();

  @override
  Duration get transitionDuration => Motion.page;

  @override
  Duration get reverseTransitionDuration => Motion.pageReverse;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) =>
      buildPageMotion(context, route.fullscreenDialog ? PageMotion.slideUp : PageMotion.sharedAxis, animation, secondaryAnimation, child);
}
