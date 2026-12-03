import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/learner_dashboard.dart';
import '../../data/models/meetings.dart';
import '../../router/routes_shared.dart';
import 'dashboard_widgets.dart';

/// Home cards that the student's login and a parent's login share: what is due in fees, the parent-teacher meetings and the leave
/// requests waiting for the school. With "one login per family" the student home carries them too (`/dashboard/student` returns
/// `fees`, `meetings` and `pendingLeaveCount` like the parent dashboard does).

/// Fees due: the amount, what is overdue and the next due invoice, with Open and (when [canPay]) Pay now.
class FeesDashCard extends StatelessWidget {
  const FeesDashCard({super.key, required this.fees, this.canPay = false});
  final FeesSnapshot fees;

  /// The login holds `payments:create` and the school takes online payments: the next due invoice can be paid from here.
  final bool canPay;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final owing = fees.outstandingMinor > 0;
    final nextId = fees.nextDueInvoiceId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Fees',
          action: owing ? 'View' : 'History',
          onAction: () => context.push(SharedRoutes.fees),
          padding: const EdgeInsets.only(bottom: Gaps.xs),
        ),
        AppCard(
          onTap: () => context.push(SharedRoutes.fees),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconTile(icon: owing ? Icons.account_balance_wallet_rounded : Icons.verified_rounded, color: owing ? t.roleParent : t.success, size: 44),
                  const SizedBox(width: Gaps.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(owing ? formatMinor(fees.outstandingMinor, currency: fees.currency) : 'Nothing due', style: figureStyle(context, size: 28)),
                        Text(owing ? 'outstanding' : 'All invoices are paid', style: context.text.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
              if (fees.overdueCount > 0)
                Padding(
                  padding: const EdgeInsets.only(top: Gaps.sm),
                  child: Row(
                    children: [
                      Flexible(
                        child: StatusChip(
                          '${fees.overdueCount} overdue · ${formatMinor(fees.overdueMinor, currency: fees.currency)}',
                          tone: StatusTone.danger,
                          icon: Icons.warning_amber_rounded,
                        ),
                      ),
                    ],
                  ),
                ),
              if (fees.nextDueDate != null && nextId != null) ...[
                const SizedBox(height: Gaps.sm),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Next due ${fmtShort(fees.nextDueDate!)}${fees.nextDueBalanceMinor == null ? '' : '  ·  ${formatMinor(fees.nextDueBalanceMinor!, currency: fees.currency)}'}',
                        style: context.text.bodyMedium?.copyWith(color: t.textSecondary),
                      ),
                    ),
                    TextButton(onPressed: () => context.push(SharedRoutes.invoice(nextId)), child: const Text('Open')),
                    if (canPay) FilledButton.icon(onPressed: () => context.push(SharedRoutes.pay(nextId)), icon: const Icon(Icons.lock_outline_rounded, size: 18), label: const Text('Pay now'), style: FilledButton.styleFrom(minimumSize: const Size(48, 44))),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Upcoming and requested meetings, with "Request" when the login may ask for one (`meetings:create`).
class MeetingsDashCard extends StatelessWidget {
  const MeetingsDashCard({super.key, required this.meetings, this.canRequest = true, this.idle = 'No upcoming meetings. You can ask a teacher for one.'});
  final List<Meeting> meetings;
  final bool canRequest;

  /// The line shown when there is nothing upcoming.
  final String idle;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final open = meetings.where((m) => m.open).toList();
    return DashCard(
      title: 'Meetings',
      action: canRequest ? 'Request' : 'View all',
      onAction: () => context.push(canRequest ? SharedRoutes.meetingNew : SharedRoutes.meetings),
      padding: EdgeInsets.zero,
      child: open.isEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, Gaps.md),
              child: Text(idle, style: context.text.bodyMedium?.copyWith(color: t.textSecondary)),
            )
          : Column(children: [for (final m in open.take(2)) MeetingRow(m)]),
    );
  }
}

class MeetingRow extends StatelessWidget {
  const MeetingRow(this.m, {super.key});
  final Meeting m;

  @override
  Widget build(BuildContext context) {
    final tone = switch (m.status) {
      'confirmed' => StatusTone.success,
      'requested' => StatusTone.warning,
      'declined' || 'cancelled' => StatusTone.danger,
      _ => StatusTone.neutral,
    };
    return ListRow(
      title: m.topic,
      subtitle: '${m.teacherName}${m.when == null ? '' : '  ·  ${fmtDateTime(m.when!)}'}',
      dense: true,
      chevron: false,
      trailing: StatusChip(m.status == 'requested' ? 'Requested' : '${m.status[0].toUpperCase()}${m.status.substring(1)}', tone: tone),
      onTap: () => context.push(SharedRoutes.meetings),
    );
  }
}

/// "Leave requests": how many wait for the school, or [idle] when none do.
class LeaveDashTile extends StatelessWidget {
  const LeaveDashTile({super.key, required this.pending, required this.idle});
  final int pending;
  final String idle;

  @override
  Widget build(BuildContext context) => AppListTile(
    icon: Icons.event_busy_rounded,
    color: context.tokens.accent,
    title: 'Leave requests',
    subtitle: pending > 0 ? '${plural(pending, 'request')} waiting for the school' : idle,
    onTap: () => context.push(SharedRoutes.leave),
  );
}
