import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/design/design.dart';

CustomTransitionPage<T> _page<T>(LocalKey key, Widget child, PageMotion kind) => CustomTransitionPage<T>(
  key: key,
  child: PageFrame(maxWidth: kFlowMaxWidth, child: child),
  transitionDuration: Motion.page,
  reverseTransitionDuration: Motion.pageReverse,
  transitionsBuilder: (context, animation, secondary, child) => buildPageMotion(context, kind, animation, secondary, child),
);

/// Material "fade through" for gates and unrelated destinations (splash, intro, lock, the signed-in shell): 250 ms in, 200 ms out.
/// A short fade only when the system asks for reduced motion.
CustomTransitionPage<T> fadeThroughPage<T>({required LocalKey key, required Widget child}) => _page<T>(key, child, PageMotion.fadeThrough);

/// Steps of a flow (connect, login, forgot password, primers): a small horizontal shared-axis shift plus fade.
CustomTransitionPage<T> sharedAxisPage<T>({required LocalKey key, required Widget child}) => _page<T>(key, child, PageMotion.sharedAxis);

/// Modal, full-screen routes: slides up with a fade. (`fullscreenDialog: true` routes get this from the theme automatically.)
CustomTransitionPage<T> slideUpPage<T>({required LocalKey key, required Widget child}) => _page<T>(key, child, PageMotion.slideUp);
