import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/app_exception.dart';
import 'banners.dart';
import 'motion.dart';
import 'states.dart';
import 'theme.dart';
import 'tokens.dart';

/// Cross-fades between states of one screen region (skeleton, content, error, empty) when [stateKey] changes.
///
/// * Children are keyed by [stateKey] (stable keys: a rebuild with the same key never re-fades, so refreshing data in place does not flash).
/// * The outgoing child stays under the incoming one, both pinned to the top, so the content never shifts while fading.
/// * [animateSize] also eases the region's height from the skeleton's to the content's (use it when the region sizes itself to
///   its content, e.g. inside a scroll view; leave it off when the region is already tightly sized by its parent).
/// * Reduce motion: a [Motion.reduced] fade, no size animation.
class FadeSwitcher extends StatelessWidget {
  const FadeSwitcher({super.key, required this.stateKey, required this.child, this.duration = Motion.base, this.animateSize = false});

  final Object stateKey;
  final Widget child;
  final Duration duration;
  final bool animateSize;

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    Widget out = AnimatedSwitcher(
      duration: reduce ? Motion.reduced : duration,
      reverseDuration: reduce ? Motion.reduced : Motion.fast,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, clipBehavior: Clip.none, children: [...previous, ?current]),
      transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
      child: KeyedSubtree(key: ValueKey<Object>(stateKey), child: child),
    );
    if (animateSize && !reduce) out = AnimatedSize(duration: duration, curve: Motion.emphasized, alignment: Alignment.topCenter, child: out);
    return out;
  }
}

/// Skeleton to content, without a jump: shows [skeleton] while [loading], then cross-fades to [child] ([FadeSwitcher] with keys
/// `loading` / `content`, height eased between the two). Give [skeleton] roughly the footprint of [child] (use `SkeletonCard`,
/// `SkeletonTile`, `SkeletonHero`) so the height change is small.
class LoadingSwitcher extends StatelessWidget {
  const LoadingSwitcher({super.key, required this.loading, required this.skeleton, required this.child, this.duration = Motion.base});

  final bool loading;
  final Widget skeleton;
  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) => FadeSwitcher(stateKey: loading ? 'loading' : 'content', duration: duration, animateSize: true, child: loading ? skeleton : child);
}

/// Renders an [AsyncValue] with the app's loading / error / data states.
///
/// * first load: [loading] (a list skeleton by default), cross-fading to the content (keys `loading` / `data` / `error` / `empty`)
/// * failure with nothing to show: a friendly [ErrorState] with Retry
/// * failure after data was shown: the last data stays on screen with a quiet "could not refresh" note
///   (so a dropped connection never blanks a screen)
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.data, this.onRetry, this.loading, this.isEmpty, this.empty});

  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final VoidCallback? onRetry;
  final Widget? loading;
  final bool Function(T data)? isEmpty;
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    final (key, body) = _resolve(context);
    return FadeSwitcher(stateKey: key, child: body);
  }

  (String, Widget) _resolve(BuildContext context) {
    if (value.hasValue) {
      final d = value.requireValue;
      if (isEmpty != null && isEmpty!(d) && empty != null) return ('empty', empty!);
      final child = data(d);
      if (!value.hasError) return ('data', child);
      final offline = AppException.from(value.error!).isNetwork;
      return (
        'data',
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.sm),
              child: InfoBanner(
                tone: BannerTone.warning,
                icon: offline ? Icons.cloud_off_rounded : Icons.sync_problem_rounded,
                message: offline ? 'You are offline. Showing what was loaded last.' : 'Could not refresh. Showing what was loaded last.',
                action: onRetry == null ? null : 'Try again',
                onAction: onRetry,
              ),
            ),
            Expanded(child: child),
          ],
        ),
      );
    }
    if (value.hasError) return ('error', ErrorState(error: value.error!, onRetry: onRetry));
    return (
      'loading',
      loading ??
          const SingleChildScrollView(
            physics: NeverScrollableScrollPhysics(),
            child: Padding(
              padding: EdgeInsets.only(top: Gaps.sm),
              child: SkeletonList(count: 5),
            ),
          ),
    );
  }
}

/// Pull-to-refresh with the refreshed indicator: a surface-coloured disc, brand spinner, round caps, 48 dp below the top.
/// (The theme already styles bare `RefreshIndicator`s the same way; this adds the displacement and stroke.)
class AppRefresh extends StatelessWidget {
  const AppRefresh({super.key, required this.onRefresh, required this.child, this.edgeOffset = 0});

  final Future<void> Function() onRefresh;
  final Widget child;
  final double edgeOffset;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: t.brand.solid,
      backgroundColor: t.surface,
      strokeWidth: 2.6,
      displacement: 48,
      edgeOffset: edgeOffset,
      elevation: t.dark ? 0 : 3,
      child: child,
    );
  }
}

/// A scroll view that supports pull-to-refresh and also works when the content is shorter than the screen.
class RefreshScroll extends StatelessWidget {
  const RefreshScroll({super.key, required this.onRefresh, required this.children, this.padding = const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge), this.controller});

  final Future<void> Function() onRefresh;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => AppRefresh(
    onRefresh: onRefresh,
    child: ListView(controller: controller, physics: const AlwaysScrollableScrollPhysics(), padding: padding, children: children),
  );
}
