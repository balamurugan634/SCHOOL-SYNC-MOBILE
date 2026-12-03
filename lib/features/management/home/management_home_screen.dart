import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/design.dart';
import '../../../core/util/format.dart';
import '../../../data/models/staff/dashboards.dart';
import '../../../data/repositories/staff/staff_dashboard_repository.dart';
import '../../../router/routes.dart';
import '../../../router/routes_management.dart';
import '../../auth/session.dart';
import '../../birthdays/birthdays_card.dart';
import '../../accounting/accounting_entry.dart';
import '../../claims/claims_entry.dart';
import '../../home/home_header.dart';
import '../../security/secure_scope.dart';
import '../../workspace/workspace.dart';
import '../approvals/approval_kinds.dart';
import '../charts/chart_text.dart' show licenseNotice;
import 'home_blocks.dart';
import 'management_home_providers.dart';

/// Home for principals, administrators, accounts and the office. Every block is hidden when the API returns null for it.
class ManagementHomeScreen extends ConsumerWidget {
  const ManagementHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final me = session.me;
    if (me == null) return const SizedBox.shrink();
    final value = ref.watch(managementDashboardProvider);
    final header = HomeHeader(me: me, info: session.siteInfo);

    Future<void> refresh() async {
      ref.invalidate(managementDashboardProvider);
      try {
        await ref.read(managementDashboardProvider.future);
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
        child: ErrorState(error: value.error!, onRetry: () => ref.invalidate(managementDashboardProvider)),
      );
    } else {
      key = 'loading';
      body = const _HomeSkeleton();
    }
    final children = <Widget>[header, FadeSwitcher(stateKey: key, animateSize: true, child: body)];

    // Fee figures are on this screen for roles that may see finance: no screenshots then (README, Security).
    final showsFinance = ref.watch(feesEnabledProvider) && value.value?.value.finance != null;
    return SecureScope(
      secure: showsFinance,
      child: RefreshOnFocus(
        onRefresh: () => ref.invalidate(managementDashboardProvider),
        child: RefreshIndicator(
          onRefresh: refresh,
          child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: EdgeInsets.zero, children: children),
        ),
      ),
    );
  }
}

class _Blocks extends ConsumerWidget {
  const _Blocks({required this.loaded, required this.onRetry, this.stale});
  final Loaded<ManagementDashboard> loaded;
  final Object? stale;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = loaded.value;
    final info = ref.watch(sessionProvider.select((s) => s.siteInfo));
    final fees = ref.watch(feesEnabledProvider);
    var n = 1;
    Widget stage(Widget w) => homeEntrance('management-home', n++, w);

    final me = ref.watch(staffMeProvider);
    final t = context.tokens;
    final visible = me == null ? const <(ApprovalKindSpec, int)>[] : visibleQueues(d.approvals, me, feesEnabled: fees);
    final queues = visible.isNotEmpty;
    final waiting = visible.fold<int>(0, (a, q) => a + q.$2);
    final leaveVisible = visible.where((q) => q.$1.kind == ApprovalKind.studentLeave).firstOrNull;
    final canFinance = d.finance != null && fees;
    final actions = [
      if (me != null && me.canAny(const ['students:view', 'staff:view'])) QuickAction(icon: Icons.groups_rounded, label: 'People directory', color: t.chart[0], onTap: () => context.go(Routes.tab(2))),
      if (leaveVisible != null)
        QuickAction(
          icon: Icons.event_busy_rounded,
          label: 'Leave approvals',
          color: t.chart[1],
          badge: leaveVisible.$2,
          onTap: () => context.push(ManagementRoutes.approval(ApprovalKind.studentLeave)),
        ),
      if (queues) QuickAction(icon: Icons.fact_check_outlined, label: 'All approvals', color: t.chart[3], badge: waiting, onTap: () => context.push(ManagementRoutes.approvals)),
      if (d.attendance != null) QuickAction(icon: Icons.how_to_reg_rounded, label: 'Attendance overview', color: t.chart[5], onTap: () => context.push(ManagementRoutes.attendance)),
      if (canFinance) QuickAction(icon: Icons.account_balance_rounded, label: 'Finance', color: t.chart[4], onTap: () => context.go(Routes.tab(3))),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.lg, Gaps.page, Gaps.huge),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (info?.readOnly ?? false)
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
                message: 'You are offline. Showing the overview saved ${loaded.at == null ? 'earlier' : 'at ${fmtDateTime(loaded.at!)}'}.',
                action: 'Try again',
                onAction: onRetry,
              ),
            )
          else if (stale != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.md),
              child: InfoBanner(tone: BannerTone.warning, icon: Icons.sync_problem_rounded, message: 'Could not refresh. Showing what was loaded last.', action: 'Try again', onAction: onRetry),
            ),
          if (d.license != null && licenseNotice(d.license) != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.md),
              child: LicenseBanner(license: d.license!),
            ),
          FadeSlideIn(
            once: 'management-home-kpis',
            duration: Motion.slow,
            child: KpiGrid(
              kpis: d.kpis,
              attendance: d.attendance,
              finance: d.finance,
              showFinance: fees,
              admissions: d.approvals.admissions,
              onAttendance: d.attendance == null ? null : () => context.push(ManagementRoutes.attendance),
              onFinance: canFinance ? () => context.go(Routes.tab(3)) : null,
              onAdmissions: d.approvals.admissions != null && me != null && canOpenApproval(approvalSpecs.firstWhere((s) => s.kind == ApprovalKind.admissions), me, feesEnabled: fees)
                  ? () => context.push(ManagementRoutes.approval(ApprovalKind.admissions))
                  : null,
            ),
          ),
          if (actions.isNotEmpty) ...[const SizedBox(height: Gaps.xl), ManagementQuickActions(actions: actions)],
          ResponsiveColumns(
            children: [
              if (d.alerts.isNotEmpty) stage(AlertsCard(alerts: d.alerts)),
              if (queues) stage(ApprovalsCard(counts: d.approvals)),
              // Expense claims waiting for a decision or for payment (approvers and accounts only; nothing is shown when nothing waits).
              stage(const ClaimsHomeCard()),
              // The books at a glance for `ledger:view` (cash and bank, what is owed, the surplus, books balanced); nothing is drawn for anyone else.
              stage(const AccountingHomeCard()),
              if (d.attendance != null)
                stage(
                  Padding(
                    padding: const EdgeInsets.only(top: Gaps.xxl, bottom: Gaps.md),
                    child: HomeAttendanceCard(attendance: d.attendance!, onOpen: () => context.push(ManagementRoutes.attendance)),
                  ),
                ),
              if (d.finance != null && fees)
                stage(
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.md),
                    child: HomeFinanceCard(finance: d.finance!, onOpen: () => context.go(Routes.tab(3))),
                  ),
                ),
              if (d.upcomingExams != null)
                stage(
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.md),
                    child: ExamsCard(exams: d.upcomingExams!, underReview: d.examsUnderReview),
                  ),
                ),
              if (d.enrollmentByGrade.isNotEmpty)
                stage(
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.md),
                    child: EnrolmentCard(byGrade: d.enrollmentByGrade),
                  ),
                ),
              stage(
                Padding(
                  padding: const EdgeInsets.only(bottom: Gaps.md),
                  child: HomeAnnouncementsCard(block: d.announcements),
                ),
              ),
              // Loads on its own after the dashboard; nothing is shown when birthdays are off, empty or not allowed.
              const BirthdaysCard(),
            ],
          ),
        ],
      ),
    );
  }
}

/// The home's footprint while it loads: two rows of stat tiles, a row of quick actions, then a header and tiles.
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
            const Row(
              children: [
                Expanded(child: SkeletonCard(lines: 1, leading: SkeletonLeading.tile)),
                SizedBox(width: Gaps.sm),
                Expanded(child: SkeletonCard(lines: 1, leading: SkeletonLeading.tile)),
              ],
            ),
            const SizedBox(height: Gaps.sm),
            const Row(
              children: [
                Expanded(child: SkeletonCard(lines: 1, leading: SkeletonLeading.tile)),
                SizedBox(width: Gaps.sm),
                Expanded(child: SkeletonCard(lines: 1, leading: SkeletonLeading.tile)),
              ],
            ),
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
              child: Shimmer(child: SkeletonBox(width: 140, height: 16)),
            ),
            const SizedBox(height: Gaps.md),
            for (var i = 0; i < 2; i++)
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
