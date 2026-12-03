import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../../data/models/meetings.dart';
import '../../data/repositories/meetings_repository.dart';
import '../../router/routes_shared.dart';
import '../auth/session.dart';
import '../dashboard/dashboard_providers.dart';
import '../events/date_badge.dart';
import '../learner/learner_access.dart';
import '../learner/learner_context.dart';
import 'meetings_providers.dart';

/// Parent-teacher meetings: requests, confirmed times and history, with cancel. The student's login holds them now (one login per
/// family); a parent's login keeps working at a school that still has parent sign-ins.
class MeetingsScreen extends ConsumerWidget {
  const MeetingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = meetingsProvider(null);
    final v = ref.watch(provider);
    final siteReadOnly = ref.watch(sessionProvider.select((s) => s.siteInfo?.readOnly ?? false));
    final canRequest = ref.watch(canUseMeetingsProvider) && !siteReadOnly;
    final readOnly = !canRequest;
    final isParent = ref.watch(isParentProvider);
    Future<void> refresh() async {
      ref.invalidate(provider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Meetings')),
      floatingActionButton: readOnly ? null : FloatingActionButton.extended(onPressed: () => context.push(SharedRoutes.meetingNew), icon: const Icon(Icons.add_rounded), label: const Text('Request a meeting')),
      body: AsyncBody<PagedList<Meeting>>(
        value: v,
        onRetry: refresh,
        loading: const _MeetingsSkeleton(),
        isEmpty: (p) => p.items.isEmpty,
        empty: EmptyState(illo: Illo.emptyEvents, title: 'No meetings yet', message: isParent ? 'Ask a teacher for a meeting about your child.' : 'Ask one of your teachers for a meeting.', actionLabel: readOnly ? null : 'Request a meeting', onAction: () => context.push(SharedRoutes.meetingNew)),
        data: (p) {
          final open = p.items.where((m) => m.open).toList();
          final past = p.items.where((m) => !m.open).toList();
          return RefreshScroll(
            onRefresh: refresh,
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 96),
            children: [
              ...Staggered.wrap([
                if (open.isNotEmpty) ...[const _Header('Upcoming and requested', first: true), for (final m in open) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: _MeetingCard(m))],
                if (past.isNotEmpty) ...[_Header('Earlier', first: open.isEmpty), for (final m in past) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: _MeetingCard(m))],
              ], once: 'meetings'),
              LoadMoreFooter(paged: p, onMore: () => ref.read(provider.notifier).loadMore()),
            ],
          );
        },
      ),
    );
  }
}

class _MeetingCard extends ConsumerStatefulWidget {
  const _MeetingCard(this.m);
  final Meeting m;

  @override
  ConsumerState<_MeetingCard> createState() => _MeetingCardState();
}

class _MeetingCardState extends ConsumerState<_MeetingCard> {
  bool _busy = false;

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this meeting?'),
        content: Text('The request about "${widget.m.topic}" with ${widget.m.teacherName} will be cancelled and the teacher will be told.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')), FilledButton(onPressed: () => Navigator.pop(ctx, true), style: FilledButton.styleFrom(minimumSize: const Size(110, 44)), child: const Text('Cancel meeting'))],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ref.read(meetingsRepositoryProvider).cancel(widget.m.id);
      ref.invalidate(meetingsProvider);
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
    final m = widget.m;
    final t = context.tokens;
    final tone = switch (m.status) { 'confirmed' => StatusTone.success, 'requested' => StatusTone.warning, 'declined' || 'cancelled' => StatusTone.danger, _ => StatusTone.neutral };
    final hue = switch (m.status) { 'confirmed' => t.success, 'requested' => t.warning, 'declined' || 'cancelled' => t.danger, _ => t.brand.bright };
    final when = m.when;
    final online = m.onlineMeeting?.isScheduled ?? false;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (when != null) DateBadge(date: when, color: hue) else IconTile(icon: Icons.event_note_rounded, color: hue, size: 52),
              const SizedBox(width: Gaps.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.topic, style: context.text.titleMedium),
                    const SizedBox(height: 2),
                    Text('${m.teacherName}${m.teacherDesignation == null ? '' : ' (${m.teacherDesignation})'}', style: context.text.bodySmall),
                    const SizedBox(height: Gaps.sm),
                    Wrap(
                      spacing: Gaps.xs,
                      runSpacing: Gaps.xs,
                      children: [
                        StatusChip('${m.status[0].toUpperCase()}${m.status.substring(1)}', tone: tone, icon: m.status == 'confirmed' ? Icons.check_rounded : null),
                        if (online) const OnlineChip(),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Gaps.sm),
          const Divider(height: Gaps.lg),
          FactRow('About', m.studentName),
          if (when != null) FactRow(m.scheduledAt != null ? 'When' : 'Proposed', fmtDateTime(when)),
          if (m.scheduledAt != null) FactRow('Duration', '${m.durationMin} minutes'),
          if (m.scheduledAt != null) FactRow('How', m.modeLabel),
          if (m.locationOrLink != null) FactRow('Where', m.locationOrLink!),
          if (m.onlineMeeting != null) ...[const SizedBox(height: Gaps.md), OnlineMeetingCard(meeting: m.onlineMeeting!)],
          if (m.outcomeNotes != null)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.md),
              child: AppCard(
                tone: CardTone.subtle,
                padding: const EdgeInsets.all(Gaps.md),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Notes', style: context.text.labelMedium?.copyWith(color: t.textSecondary)), Text(m.outcomeNotes!, style: context.text.bodyMedium)]),
              ),
            ),
          if (m.canCancel) Padding(padding: const EdgeInsets.only(top: Gaps.md), child: SecondaryButton(label: _busy ? 'Cancelling' : 'Cancel meeting', onPressed: _busy ? null : _cancel)),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.title, {this.first = false});
  final String title;
  final bool first;

  @override
  Widget build(BuildContext context) => SectionHeader(title: title, padding: EdgeInsets.fromLTRB(4, first ? Gaps.xs : Gaps.lg, 4, Gaps.sm));
}

class _MeetingsSkeleton extends StatelessWidget {
  const _MeetingsSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        child: Column(
          children: [
            Padding(padding: EdgeInsets.only(bottom: Gaps.md), child: SkeletonCard(lines: 3, leading: SkeletonLeading.tile)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.md), child: SkeletonCard(lines: 3, leading: SkeletonLeading.tile)),
            Padding(padding: EdgeInsets.only(bottom: Gaps.md), child: SkeletonCard(lines: 3, leading: SkeletonLeading.tile)),
          ],
        ),
      ),
    ),
  );
}
