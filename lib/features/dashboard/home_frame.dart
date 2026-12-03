import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../data/models/learner_dashboard.dart';
import '../auth/session.dart';
import 'learner_header.dart';

/// The shared frame of the student and parent homes: greeting header, pull-to-refresh, stale/offline note, and the body.
///
/// * The header shows at once (it needs only the signed-in user); the body is a skeleton while [loading] and cross-fades to the
///   content when it arrives (never a jump). A different [contentKey] (the parent's selected child) cross-fades the content too.
/// * The staggered rise plays once per session ([playOnceKey]), never again on a refresh or a tab switch.
class HomeFrame extends ConsumerWidget {
  const HomeFrame({
    super.key,
    required this.children,
    required this.onRefresh,
    this.staleSince,
    this.error,
    this.loading = false,
    this.skeleton,
    this.contentKey = 'content',
    this.playOnceKey = 'learner-home',
    this.overview = const [],
    this.fullWidth,
  });

  final List<Widget> children;

  /// On a tablet the first [fullWidth] children span the page and the rest sit in two columns (null: all span the page).
  final int? fullWidth;
  final Future<void> Function() onRefresh;

  /// Set when the content is a saved copy (offline).
  final DateTime? staleSince;
  final Object? error;

  /// Show the skeleton instead of [children].
  final bool loading;
  final Widget? skeleton;

  /// Changes when the content is about someone else (a parent switched child): the old content fades out, the new fades in.
  final Object contentKey;
  final String playOnceKey;

  /// Per-child numbers for the parent's child sheet.
  final List<ChildOverview> overview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final me = session.me;
    if (me == null) return const SizedBox.shrink();

    final notes = <Widget>[
      if (session.siteInfo?.readOnly ?? false)
        const InfoBanner(
          tone: BannerTone.warning,
          icon: Icons.event_busy_rounded,
          title: 'View-only mode',
          message: 'Your school\'s subscription has ended. You can read information, but changes are disabled until it is renewed.',
        ),
      if (staleSince != null) InfoBanner(tone: BannerTone.warning, icon: Icons.cloud_off_rounded, message: 'You are offline. Showing what was saved at ${_clock(staleSince!)}.'),
      if (staleSince == null && error != null)
        InfoBanner(tone: BannerTone.warning, icon: AppException.from(error!).isNetwork ? Icons.cloud_off_rounded : Icons.sync_problem_rounded, message: 'Could not refresh. Pull down to try again.'),
    ];

    final staged = Staggered.wrap(children, once: playOnceKey);
    final top = (fullWidth ?? staged.length).clamp(0, staged.length);
    final body = loading
        ? (skeleton ?? const HomeSkeleton())
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, w) in staged.take(top).indexed) ...[if (i > 0) const SizedBox(height: Gaps.lg), w],
              if (top < staged.length) ...[const SizedBox(height: Gaps.lg), ResponsiveColumns(spacing: Gaps.lg, children: staged.sublist(top))],
            ],
          );

    return AppRefresh(
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(
            child: LearnerHeader(me: me, info: session.siteInfo, overview: overview),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.lg, Gaps.page, Gaps.huge),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final n in notes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gaps.md),
                      child: n,
                    ),
                  FadeSwitcher(stateKey: loading ? 'loading' : contentKey, animateSize: true, child: body),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _clock(DateTime d) => '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'am' : 'pm'}';
}

/// The home's skeleton: the footprint of the real thing (hero, a row of quick actions, three stat tiles, two list tiles),
/// one shared shimmer.
class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: ShimmerScope(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SkeletonHero(),
          const SizedBox(height: Gaps.lg),
          Shimmer(
            child: Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: Gaps.xs),
                  const Expanded(
                    child: Column(
                      children: [
                        SkeletonBox(width: 56, height: 56, radius: Radii.tile),
                        SizedBox(height: 8),
                        SkeletonBox(width: 44, height: 10, radius: 5),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: Gaps.lg),
          Row(
            children: [
              for (var i = 0; i < 3; i++) ...[if (i > 0) const SizedBox(width: Gaps.sm), const Expanded(child: SkeletonCard(lines: 1, padding: EdgeInsets.all(Gaps.md)))],
            ],
          ),
          const SizedBox(height: Gaps.lg),
          const SkeletonTile(),
          const SizedBox(height: Gaps.sm),
          const SkeletonTile(),
        ],
      ),
    ),
  );
}
