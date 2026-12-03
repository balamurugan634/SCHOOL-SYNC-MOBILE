import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/util/format.dart';
import '../../../data/models/staff/dashboards.dart';
import '../../../data/repositories/staff/staff_dashboard_repository.dart';
import '../../auth/session.dart';
import '../../birthdays/birthdays_card.dart';
import '../../home/home_header.dart';
import '../../workspace/workspace.dart';
import 'home_blocks.dart';
import 'teacher_home_providers.dart';

/// Home for teachers: attendance still to mark (one tap into the roll call), today's timetable with the current period
/// highlighted, what is waiting (homework to review, marks to enter, student leave), meetings and announcements.
class TeacherHomeScreen extends ConsumerWidget {
  const TeacherHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final me = session.me;
    if (me == null) return const SizedBox.shrink();
    final value = ref.watch(teacherDashboardProvider);

    Future<void> refresh() async {
      ref.invalidate(teacherDashboardProvider);
      try {
        await ref.read(teacherDashboardProvider.future);
      } catch (_) {}
    }

    // Skeleton, content or error cross-fade in place under the header (stable keys: a refresh never re-fades).
    final Widget body;
    final String key;
    if (value.hasValue) {
      key = 'content';
      body = _Blocks(loaded: value.requireValue, stale: value.hasError ? value.error : null, onRetry: refresh);
    } else if (value.hasError) {
      key = 'error';
      body = SizedBox(
        height: 420,
        child: ErrorState(error: value.error!, onRetry: () => ref.invalidate(teacherDashboardProvider)),
      );
    } else {
      key = 'loading';
      body = const _HomeSkeleton();
    }

    return RefreshOnFocus(
      onRefresh: () => ref.invalidate(teacherDashboardProvider),
      child: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: [
            HomeHeader(me: me, info: session.siteInfo),
            FadeSwitcher(stateKey: key, animateSize: true, child: body),
          ],
        ),
      ),
    );
  }
}

class _Blocks extends ConsumerWidget {
  const _Blocks({required this.loaded, required this.onRetry, this.stale});
  final Loaded<TeacherDashboard> loaded;
  final Object? stale;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = loaded.value;
    final readOnly = ref.watch(readOnlyProvider);
    final canMarks = ref.can('marks:view');
    final canHomework = ref.can('homework:view');
    final canMeetings = ref.can('meetings:view');
    var n = 1;
    Widget stage(Widget w) => homeEntrance('teacher-home', n++, w);
    final hasTodo = d.toReviewCount > 0 || d.marksPending > 0 || d.pendingLeaveCount > 0;

    final canAttendance = ref.can('attendance:create') || d.attendance.items.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.lg, Gaps.page, Gaps.huge),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (readOnly)
            const Padding(
              padding: EdgeInsets.only(bottom: Gaps.md),
              child: InfoBanner(
                tone: BannerTone.warning,
                icon: Icons.event_busy_rounded,
                title: 'View-only mode',
                message: 'Your school\'s subscription has ended. You can read information, but changes are disabled until it is renewed.',
              ),
            ),
          if (loaded.fromCache)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.md),
              child: InfoBanner(
                tone: BannerTone.warning,
                icon: Icons.cloud_off_rounded,
                message: 'You are offline. Showing your day as it was saved ${loaded.at == null ? 'earlier' : 'at ${fmtDateTime(loaded.at!)}'}.',
                action: 'Try again',
                onAction: onRetry,
              ),
            )
          else if (stale != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.md),
              child: InfoBanner(tone: BannerTone.warning, icon: Icons.sync_problem_rounded, message: 'Could not refresh. Showing what was loaded last.', action: 'Try again', onAction: onRetry),
            ),
          TeacherHero(d: d, canAttendance: ref.can('attendance:create'), canHomework: canHomework, canMarks: canMarks),
          const SizedBox(height: Gaps.xl),
          TeacherQuickActions(d: d, canAttendance: canAttendance, canHomework: canHomework, canHomeworkCreate: ref.can('homework:create'), canMarks: canMarks),
          ResponsiveColumns(
            children: [
              if (canAttendance) stage(AttendanceDueCard(attendance: d.attendance)),
              stage(TodayTimetableCard(day: d.timetable)),
              if (hasTodo || canMarks || canHomework) stage(TodoCard(d: d, canMarks: canMarks, canHomework: canHomework)),
              if (canHomework) stage(DueSoonCard(items: d.dueSoon)),
              if (canMeetings) stage(MeetingsCard(meetings: d.meetings)),
              stage(TeacherAnnouncementsCard(block: d.announcements)),
              if (d.calendar.isNotEmpty) stage(ComingUpCard(items: d.calendar)),
              // Loads on its own after the dashboard; nothing is shown when the school has birthdays off or nobody has one.
              const BirthdaysCard(),
            ],
          ),
        ],
      ),
    );
  }
}

/// The home's footprint while it loads: hero, a row of quick actions, then a header and tiles.
class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: ShimmerScope(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.lg, Gaps.page, 0),
        child: Column(
          children: [
            const SkeletonHero(),
            const SizedBox(height: Gaps.xl),
            Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: Gaps.xs),
                  const Expanded(
                    child: Column(
                      children: [
                        Shimmer(child: SkeletonBox(width: 56, height: 56, radius: Radii.tile + 4)),
                        SizedBox(height: 8),
                        Shimmer(child: SkeletonBox(width: 48, height: 10)),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: Gaps.xl),
            const Align(
              alignment: Alignment.centerLeft,
              child: Shimmer(child: SkeletonBox(width: 120, height: 16)),
            ),
            const SizedBox(height: Gaps.md),
            for (var i = 0; i < 3; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: Gaps.sm),
                child: SkeletonTile(),
              ),
          ],
        ),
      ),
    ),
  );
}
