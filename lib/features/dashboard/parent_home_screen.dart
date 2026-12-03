import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../router/routes_shared.dart';
import '../auth/session.dart';
import '../home/child_selector.dart';
import '../learner/learner_access.dart';
import 'dashboard_providers.dart';
import 'dashboard_widgets.dart';
import 'family_cards.dart';
import 'home_frame.dart';
import 'student_home_widgets.dart';

/// Parent Home: the child switcher up top, then the selected child's day (hero, quick actions, today's numbers, schedule, homework),
/// fees, meetings and notices. Switching child fades the whole body to the new child's data (a skeleton while it loads).
class ParentHomeScreen extends ConsumerWidget {
  const ParentHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(parentDashboardProvider);
    final child = ref.watch(selectedChildProvider);
    Future<void> refresh() async {
      ref.invalidate(parentDashboardProvider);
      try {
        await ref.read(parentDashboardProvider.future);
      } catch (_) {}
    }

    if (child == null) {
      return const HomeFrame(
        onRefresh: _noop,
        playOnceKey: 'parent-home',
        children: [
          AppCard(
            child: EmptyState(
              illo: Illo.firstUse,
              title: 'No children linked yet',
              message: 'The school links each child to your account after verifying you are the parent or guardian. Ask the school office if this looks wrong.',
              compact: true,
            ),
          ),
        ],
      );
    }
    // The data on hand may be the previous child's (the provider keeps it while the new child loads): never show it under the new name.
    final held = v.hasValue ? (v.requireValue.selectedStudentId ?? v.requireValue.child?.student.id) : null;
    final stale = v.hasValue && held != null && held != child.studentId;
    if (!v.hasValue || stale) {
      if (v.hasError && !v.isLoading) {
        return Scaffold(
          body: ErrorState(error: v.error!, onRetry: () => ref.invalidate(parentDashboardProvider)),
        );
      }
      return HomeFrame(
        onRefresh: _noop,
        loading: true,
        playOnceKey: 'parent-home',
        contentKey: 'child:${child.studentId}',
        overview: v.hasValue ? v.requireValue.children : const [],
        children: const [],
      );
    }
    final d = v.requireValue;
    final day = d.child;
    final t = context.tokens;
    final info = ref.watch(sessionProvider.select((s) => s.siteInfo));
    final me = ref.watch(sessionProvider.select((s) => s.me));
    final feesOn = d.fees != null || ((info?.features.fees ?? true) && (me?.canAny(const ['fees:view', 'payments:view']) ?? false));
    void go(String path) => context.push(path);
    final actions = [
      QuickAction(icon: Icons.fact_check_rounded, label: 'Attendance', color: t.chart[5], onTap: () => go(SharedRoutes.attendance)),
      QuickAction(icon: Icons.edit_note_rounded, label: 'Homework', color: t.chart[2], badge: day?.homework.pendingCount ?? 0, onTap: () => go(SharedRoutes.homework)),
      if (feesOn) QuickAction(icon: Icons.account_balance_wallet_rounded, label: 'Fees', color: t.roleParent, onTap: () => go(SharedRoutes.fees)),
      QuickAction(icon: Icons.workspace_premium_rounded, label: 'Results', color: t.chart[4], onTap: () => go(SharedRoutes.results)),
      QuickAction(icon: Icons.schedule_rounded, label: 'Timetable', color: t.brand.solid, onTap: () => go(SharedRoutes.timetable)),
      QuickAction(icon: Icons.event_busy_rounded, label: 'Apply leave', color: t.accent, onTap: () => go(SharedRoutes.leaveNew)),
      QuickAction(icon: Icons.celebration_rounded, label: 'Events', color: t.chart[3], onTap: () => go(SharedRoutes.events)),
      if (info?.features.transport ?? true) QuickAction(icon: Icons.directions_bus_rounded, label: 'School bus', color: t.chart[0], onTap: () => go(SharedRoutes.transport)),
    ];
    final fees = d.fees;
    final tt = day?.timetable;
    final hasDay = tt != null && tt.isWorkingDay && tt.entries.isNotEmpty;
    return HomeFrame(
      onRefresh: refresh,
      staleSince: d.fromCache ? d.fetchedAt : null,
      error: v.hasError ? v.error : null,
      playOnceKey: 'parent-home',
      contentKey: 'child:${child.studentId}',
      overview: d.children,
      fullWidth: day != null ? 3 : 1,
      children: [
        if (day != null) UpNextCard(day: day.timetable, pendingHomework: day.homework.pendingCount, exams: day.upcomingExams, who: child.firstName, playOnceKey: 'parent-home-hero'),
        QuickActionsGrid(actions: actions),
        if (day != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader(
                title: 'Today’s overview',
                padding: EdgeInsets.only(bottom: Gaps.xs),
              ),
              StatRow(
                children: [
                  AttendanceRingTile(summary: day.attendance, today: day.attendanceToday, onTap: () => go(SharedRoutes.attendance)),
                  StatTile(
                    label: 'Homework',
                    numeric: day.homework.pendingCount,
                    icon: Icons.edit_note_rounded,
                    color: t.chart[2],
                    caption: day.homework.overdueCount > 0 ? '${day.homework.overdueCount} overdue' : 'To do · on track',
                    captionColor: day.homework.overdueCount > 0 ? t.danger : null,
                    onTap: () => go(SharedRoutes.homework),
                  ),
                  if (fees != null)
                    StatTile(
                      label: 'Fees due',
                      value: fees.outstandingMinor > 0 ? formatMinor(fees.outstandingMinor, currency: fees.currency) : 'Paid',
                      icon: Icons.account_balance_wallet_rounded,
                      color: fees.overdueCount > 0 ? t.danger : t.roleParent,
                      caption: fees.overdueCount > 0 ? '${fees.overdueCount} overdue' : (fees.outstandingMinor > 0 ? 'Outstanding' : 'All invoices paid'),
                      captionColor: fees.overdueCount > 0 ? t.danger : null,
                      onTap: () => go(SharedRoutes.fees),
                    )
                  else
                    StatTile(
                      label: 'Leave requests',
                      numeric: d.pendingLeaveCount,
                      icon: Icons.event_busy_rounded,
                      color: t.accent,
                      caption: d.pendingLeaveCount > 0 ? 'Waiting' : 'None pending',
                      onTap: () => go(SharedRoutes.leave),
                    ),
                ],
              ),
            ],
          ),
        if (day != null && hasDay) TodayStrip(day: day.timetable),
        if (day != null) DueSoonCard(snapshot: day.homework, limit: 3),
        if (fees != null) FeesDashCard(fees: fees, canPay: ref.watch(canPayOnlineProvider)),
        if (day != null) ExamsDashCard(exams: day.upcomingExams, published: day.publishedResults),
        MeetingsDashCard(meetings: d.meetings, canRequest: ref.watch(canUseMeetingsProvider)),
        LeaveDashTile(pending: d.pendingLeaveCount, idle: 'Apply for leave for your child'),
        AnnouncementsDashCard(snapshot: d.announcements),
        CalendarDashCard(items: d.calendar),
      ],
    );
  }
}

Future<void> _noop() async {}
