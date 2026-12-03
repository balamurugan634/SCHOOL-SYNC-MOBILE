import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../../data/models/leave.dart';
import '../../data/repositories/leave_repository.dart';
import '../../router/routes_shared.dart';
import '../auth/session.dart';
import '../dashboard/dashboard_providers.dart';
import '../learner/learner_access.dart';
import '../learner/learner_context.dart';
import '../learner/screen_frame.dart';
import 'leave_providers.dart';

/// Leave requests: status of each, withdraw a pending one, apply for new leave.
class LeaveScreen extends ConsumerWidget {
  const LeaveScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(learnerQueryIdProvider);
    final provider = leaveListProvider(q);
    final v = ref.watch(provider);
    // "Apply" needs `leave:create` and a school whose subscription is active.
    final readOnly = ref.watch(sessionProvider.select((s) => (s.siteInfo?.readOnly ?? false) || !LearnerAccess.canApplyLeave(s.me)));
    Future<void> refresh() async {
      ref.invalidate(provider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return ScreenFrame(
      title: 'Leave',
      fab: readOnly ? null : FloatingActionButton.extended(onPressed: () => context.push(SharedRoutes.leaveNew), icon: const Icon(Icons.add_rounded), label: const Text('Apply for leave')),
      body: AsyncBody<PagedList<LeaveRequest>>(
        value: v,
        onRetry: refresh,
        isEmpty: (p) => p.items.isEmpty,
        empty: EmptyState(illo: Illo.emptyEvents, title: 'No leave requests', message: 'Apply here when a day off is planned. The school will approve or decline it.', actionLabel: readOnly ? null : 'Apply for leave', onAction: () => context.push(SharedRoutes.leaveNew)),
        data: (p) => RefreshScroll(
          onRefresh: refresh,
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 96),
          children: [
            ...Staggered.wrap([for (final l in p.items) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: _LeaveCard(l, q))], once: 'leave-list'),
            LoadMoreFooter(paged: p, onMore: () => ref.read(provider.notifier).loadMore()),
          ],
        ),
      ),
    );
  }
}

class _LeaveCard extends ConsumerStatefulWidget {
  const _LeaveCard(this.l, this.q);
  final LeaveRequest l;
  final String? q;

  @override
  ConsumerState<_LeaveCard> createState() => _LeaveCardState();
}

class _LeaveCardState extends ConsumerState<_LeaveCard> {
  bool _busy = false;

  Future<void> _cancel() async {
    setState(() => _busy = true);
    try {
      await ref.read(leaveRepositoryProvider).cancel(widget.l.id);
      ref.invalidate(leaveListProvider(widget.q));
      ref.invalidate(parentDashboardProvider);
      ref.invalidate(studentDashboardProvider);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppException.from(e).displayMessage)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final t = context.tokens;
    final tone = switch (l.status) { 'approved' => StatusTone.success, 'rejected' => StatusTone.danger, 'pending' => StatusTone.warning, _ => StatusTone.neutral };
    final (icon, hue) = switch (l.status) { 'approved' => (Icons.check_circle_rounded, t.success), 'rejected' => (Icons.cancel_rounded, t.danger), 'pending' => (Icons.hourglass_top_rounded, t.warning), _ => (Icons.event_busy_rounded, t.textTertiary) };
    final same = l.fromDate == l.toDate;
    final canWithdraw = l.canCancel && ref.watch(canWithdrawLeaveProvider);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon: icon, color: hue, size: 44),
              const SizedBox(width: Gaps.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(same ? fmtDay(l.fromDate) : '${fmtShort(l.fromDate)} to ${fmtShort(l.toDate)}', style: context.text.titleMedium),
                    Text('${l.studentName}  ·  ${l.leaveType.label}  ·  ${plural(l.days, 'day')}', style: context.text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Gaps.sm),
              StatusChip('${l.status[0].toUpperCase()}${l.status.substring(1)}', tone: tone),
            ],
          ),
          const SizedBox(height: Gaps.md),
          Text(l.reason, style: context.text.bodyMedium),
          if (l.decisionNote != null) ...[
            const SizedBox(height: Gaps.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Gaps.md),
              decoration: BoxDecoration(color: t.subtle, borderRadius: BorderRadius.circular(Radii.md)),
              child: Text('${l.decidedByName ?? 'School'}: ${l.decisionNote}', style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
            ),
          ],
          if (canWithdraw) Padding(padding: const EdgeInsets.only(top: Gaps.md), child: SecondaryButton(label: _busy ? 'Withdrawing' : 'Withdraw request', onPressed: _busy ? null : _cancel)),
        ],
      ),
    );
  }
}
