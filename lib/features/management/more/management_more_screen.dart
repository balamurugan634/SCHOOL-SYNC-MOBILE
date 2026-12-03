import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/design.dart';
import '../../../router/routes.dart';
import '../../../router/routes_management.dart';
import '../../../router/routes_payroll.dart';
import '../../activities/activities_more_row.dart';
import '../../accounting/accounting_entry.dart';
import '../../accounting/accounting_logic.dart' show AccountingAccess;
import '../../activities/activity_logic.dart' show ActivitiesAccess;
import '../../claims/claims_access.dart';
import '../../claims/claims_entry.dart';
import '../../complaints/complaint_more_rows.dart';
import '../../complaints/complaint_providers.dart' show ComplaintAccess;
import '../../inventory/inventory_home_screen.dart' show InventoryMoreRow;
import '../../inventory/inventory_logic.dart' show InventoryAccess;
import '../../notifications/notifications_providers.dart';
import '../../shell/tab_screen.dart' show PageHeader;
import '../../workspace/workspace.dart';
import '../approvals/approval_kinds.dart';
import '../home/management_home_providers.dart';

/// More tab for management: account, then the school tools this role may use. Rows the role has no permission for are not shown.
class ManagementMoreScreen extends ConsumerWidget {
  const ManagementMoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(staffMeProvider);
    if (me == null) return const SizedBox.shrink();
    final fees = ref.watch(feesEnabledProvider);
    final unread = ref.watch(notificationsUnreadProvider).value ?? 0;
    final counts = ref.watch(managementDashboardProvider).value?.value.approvals;
    final waiting = counts == null ? 0 : visibleQueues(counts, me, feesEnabled: fees).fold<int>(0, (a, q) => a + q.$2);
    final canApprove = approvalSpecs.any((s) => (!s.needsFees || fees) && s.canAct(me));

    final school = <Widget>[
      if (canApprove) ListRow(title: 'Approvals', subtitle: waiting > 0 ? '$waiting waiting for a decision' : 'Leave, corrections, mark sheets, fees and admissions', leading: Icons.fact_check_outlined, onTap: () => context.push(ManagementRoutes.approvals), trailing: waiting > 0 ? Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: StatusChip('$waiting', tone: StatusTone.warning, icon: Icons.hourglass_empty_rounded)), const Icon(Icons.chevron_right_rounded)]) : null),
      if (me.canAny(const ['announcements:create', 'announcements:edit', 'announcements:publish'])) ListRow(title: 'Announcements', subtitle: 'Publish circulars and notices', leading: Icons.campaign_outlined, onTap: () => context.push(ManagementRoutes.announcements)),
      if (me.can('attendance:view')) ListRow(title: 'Attendance overview', subtitle: 'Today by class, absentees and the trend', leading: Icons.fact_check_rounded, onTap: () => context.push(ManagementRoutes.attendance)),
      if (me.can('meetings:view')) ListRow(title: 'Meetings', subtitle: 'Parent-teacher meetings', leading: Icons.handshake_outlined, onTap: () => context.push(ManagementRoutes.meetings)),
      if (ComplaintAccess.canHandle(me)) const ComplaintQueueMoreRow(),
      if (me.can('payroll:view')) ListRow(title: 'Payroll', subtitle: 'Prepare, approve and pay the month', leading: Icons.payments_outlined, onTap: () => context.push(ManagementRoutes.payroll)),
      if (AccountingAccess.of(me).view) const AccountingMoreRow(),
    ];
    final mine = <Widget>[
      if (me.can('staff_attendance:create')) ListRow(title: 'My attendance', subtitle: 'Check in and out', leading: Icons.login_rounded, onTap: () => context.push(ManagementRoutes.myAttendance)),
      if (me.can('staff_leave:create')) ListRow(title: 'My leave', subtitle: 'Apply for and track leave', leading: Icons.beach_access_outlined, onTap: () => context.push(ManagementRoutes.myLeave)),
      if (ComplaintAccess.canFollow(me)) const ComplaintContactRow(),
      if (me.can('payslips:view')) ListRow(title: 'My payslips', subtitle: 'Your salary slips, to view and download', leading: Icons.receipt_long_outlined, onTap: () => context.push(PayrollRoutes.myPayslips)),
    ];
    // Expense claims: with the school tools for approvers and accounts (the row shows what is waiting), else with "For me".
    final claims = ClaimsAccess.of(me);
    if (claims.any) (claims.canApprove || claims.canPay ? school : mine).add(const ClaimsMoreRow());
    // Inventory: the register and store for `inventory:view` (school); everyone else with a staff login gets "My assets" under "For me".
    final inventory = InventoryAccess.of(me);
    if (inventory.any) (inventory.canView ? school : mine).add(const InventoryMoreRow());
    // Activities and clubs: management decides requests and sees every activity; others browse or run their own.
    final activities = ActivitiesAccess.of(me);
    if (activities.any) (activities.isManagement || activities.canDecide ? school : mine).add(const ActivitiesMoreRow());

    return CustomScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        const SliverToBoxAdapter(child: PageHeader(title: 'More', subtitle: 'Everything else, plus your account.')),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
          sliver: SliverList.list(
            children: [
              AppCard(
                onTap: () => context.push(Routes.settings),
                semanticLabel: 'Your account: ${me.displayName}. Open settings',
                child: Row(
                  children: [
                    UserAvatar(name: me.displayName, url: me.avatarUrl, size: 52, ringColor: context.tokens.roleTint(me.experience)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(me.displayName, style: context.text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 4),
                          Wrap(spacing: Gaps.xs, runSpacing: Gaps.xs, children: [RoleChip(label: me.experience.label, tint: context.tokens.roleTint(me.experience)), for (final r in me.roles.take(2)) Text(_roleLabel(r), style: context.text.bodySmall)]),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: context.tokens.textTertiary),
                  ],
                ),
              ),
              if (school.isNotEmpty) ...[const GroupLabel('School'), RowGroup(children: school)],
              if (mine.isNotEmpty) ...[const GroupLabel('For me'), RowGroup(children: mine)],
              const GroupLabel('Account'),
              RowGroup(
                children: [
                  ListRow(title: 'Notifications', subtitle: unread > 0 ? '$unread unread' : 'Your inbox and push settings', leading: Icons.notifications_none_rounded, onTap: () => context.push(Routes.notifications)),
                  ListRow(title: 'Settings and security', subtitle: 'Password, devices, app lock, theme', leading: Icons.settings_outlined, onTap: () => context.push(Routes.settings)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _roleLabel(String key) => key.split('_').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
}
