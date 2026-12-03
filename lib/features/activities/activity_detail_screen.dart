import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../workspace/workspace.dart';
import 'achievements_view.dart';
import 'activity_logic.dart';
import 'activity_members_view.dart';
import 'activity_models.dart';
import 'activity_providers.dart';
import 'activity_repository.dart';
import 'activity_sessions_view.dart';
import 'activity_widgets.dart';

enum _Section {
  about('About'),
  members('Members'),
  sessions('Sessions'),
  awards('Achievements');

  const _Section(this.label);
  final String label;
}

/// One activity (`/activities/:id`, what every `activity.*` notification opens). Everyone sees the details; a student gets join / leave and
/// where they stand; the staff in charge (and management) get Members, Sessions with the roll call, and Achievements.
class ActivityDetailScreen extends ConsumerStatefulWidget {
  const ActivityDetailScreen({super.key, required this.activityId});
  final String activityId;
  @override
  ConsumerState<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends ConsumerState<ActivityDetailScreen> {
  _Section _section = _Section.about;

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(activityDetailProvider(widget.activityId));
    return StaffFrame(
      title: value.value?.card.name ?? 'Activity',
      body: AsyncBody<ActivityDetail>(
        value: value,
        onRetry: () => ref.invalidate(activityDetailProvider(widget.activityId)),
        data: (d) {
          final manage = d.card.can.manage;
          final member = d.card.my?.status == ParticipantStatus.active;
          final sections = [_Section.about, if (manage) _Section.members, if (manage || member) _Section.sessions, if (manage) _Section.awards];
          final current = sections.contains(_section) ? _section : _Section.about;
          return Column(
            children: [
              if (sections.length > 1)
                FilterChips<_Section>(
                  options: sections,
                  selected: current,
                  onSelected: (s) => setState(() => _section = s),
                  labelOf: (s) => s == _Section.members && (d.card.pendingCount ?? 0) > 0 ? 'Members (${d.card.pendingCount} waiting)' : s.label,
                ),
              Expanded(
                child: switch (current) {
                  _Section.about => _About(detail: d),
                  _Section.members => MembersView(card: d.card),
                  _Section.sessions => SessionsView(card: d.card, canManage: manage),
                  _Section.awards => AchievementsView(card: d.card),
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _About extends ConsumerWidget {
  const _About({required this.detail});
  final ActivityDetail detail;

  Future<void> _join(BuildContext context, WidgetRef ref, JoinView v) async {
    final a = detail.card;
    final repo = ref.read(activitiesRepositoryProvider);
    if (v.action == JoinAction.leave || v.action == JoinAction.withdraw) {
      final ok = await confirmAction(
        context,
        title: v.action == JoinAction.leave ? 'Leave ${a.name}?' : 'Withdraw your request?',
        message: v.action == JoinAction.leave ? 'The place goes to the next student waiting. You can ask to join again later.' : 'You will be taken off the list for ${a.name}.',
        confirmLabel: v.action == JoinAction.leave ? 'Leave' : 'Withdraw',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
    } else if (a.feeMinor > 0) {
      final ok = await confirmAction(
        context,
        title: 'Join ${a.name}?',
        message: 'A fee of ${formatMinor(a.feeMinor)} is added to the student\'s fees. By joining, the family agrees for the student to take part.',
        confirmLabel: v.action == JoinAction.requestToJoin ? 'Ask to join' : 'Join',
      );
      if (!ok || !context.mounted) return;
    }
    final leaving = v.action == JoinAction.leave || v.action == JoinAction.withdraw;
    ActivityDetail? out;
    final ok = await runWrite(context, ref, () async => out = leaving ? await repo.leave(a.id) : await repo.join(a.id));
    refreshActivities(ref, activityId: a.id);
    if (ok && out != null && context.mounted) {
      final s = out!.card.my?.status;
      final text = leaving
          ? 'Done.'
          : switch (s) {
              ParticipantStatus.active => 'You have joined ${a.name}.',
              ParticipantStatus.pending => 'Request sent. You will be told when it is decided.',
              ParticipantStatus.waitlisted => 'You are on the waiting list.',
              _ => 'Done.',
            };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = detail.card;
    final t = context.tokens;
    final access = ref.watch(activitiesAccessProvider);
    final v = joinView(a);
    final readOnly = ref.watch(readOnlyProvider);
    final fill = a.unlimited ? null : (a.enrolled / a.capacity).clamp(0, 1).toDouble();
    return RefreshScroll(
      onRefresh: () async {
        ref.invalidate(activityDetailProvider(a.id));
        try {
          await ref.read(activityDetailProvider(a.id).future);
        } catch (_) {}
      },
      children: [
        const ReadOnlyBanner(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ActivityCover(url: a.coverUrl, category: a.categoryName, size: 72),
            const SizedBox(width: Gaps.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.name, style: context.text.headlineSmall),
                  const SizedBox(height: Gaps.xs),
                  Wrap(
                    spacing: Gaps.sm,
                    runSpacing: Gaps.xs,
                    children: [
                      StatusChip(a.categoryName.isEmpty ? 'Activity' : a.categoryName, tone: StatusTone.brand),
                      StatusChip(a.status.label, tone: activityTone(a.status)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (a.my != null && v.title.isNotEmpty) ...[
          const SizedBox(height: Gaps.md),
          AppCard(
            tone: CardTone.tinted,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      v.tone == JoinTone.success ? Icons.check_circle_outline_rounded : (v.tone == JoinTone.warning ? Icons.hourglass_empty_rounded : Icons.info_outline_rounded),
                      color: t.brand.ink,
                    ),
                    const SizedBox(width: Gaps.sm),
                    Expanded(child: Text(v.title, style: context.text.titleMedium)),
                  ],
                ),
                if (v.detail != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Gaps.xs),
                    child: Text(v.detail!, style: context.text.bodySmall),
                  ),
                if (v.hasButton) ...[
                  const SizedBox(height: Gaps.md),
                  v.action == JoinAction.leave || v.action == JoinAction.withdraw
                      ? SecondaryButton(label: v.buttonLabel, onPressed: readOnly ? null : () => _join(context, ref, v))
                      : PrimaryButton(label: v.buttonLabel, onPressed: readOnly ? null : () => _join(context, ref, v)),
                ],
              ],
            ),
          ),
        ],
        if (a.can.edit && access.canEditSchool)
          Padding(
            padding: const EdgeInsets.only(top: Gaps.md),
            child: _StatusActions(card: a),
          ),
        const SectionHeadRow(title: 'Details'),
        AppCard(
          child: Column(
            children: [
              if (a.scheduleText.isNotEmpty) FactRow('When', a.scheduleText),
              if (a.venue != null && a.venue!.isNotEmpty) FactRow('Where', a.venue!),
              if (a.inChargeText.isNotEmpty) FactRow('In charge', a.inChargeText),
              FactRow('For', a.eligibleGradeNames.isEmpty ? 'Every class' : a.eligibleGradeNames.join(', ')),
              FactRow('Places', a.unlimited ? 'No limit (${a.enrolled} joined)' : '${a.enrolled} of ${a.capacity} taken${a.full ? ', full' : ''}'),
              if (a.feeMinor > 0) FactRow('Fee', formatMinor(a.feeMinor)),
              FactRow('Joining', a.requiresApproval ? 'Needs approval' : 'Open'),
              if (a.academicYearName.isNotEmpty) FactRow('Year', [a.academicYearName, a.termName].whereType<String>().join(', ')),
              if (a.startDate != null) FactRow('Runs', '${fmtShort(a.startDate!)}${a.endDate == null ? '' : ' to ${fmtShort(a.endDate!)}'}'),
              if (a.can.manage && detail.attendancePct != null) FactRow('Attendance', pctText(detail.attendancePct)),
            ],
          ),
        ),
        if (fill != null)
          Padding(
            padding: const EdgeInsets.only(top: Gaps.sm),
            child: MeterBar(value: fill, label: '${a.enrolled} of ${a.capacity}'),
          ),
        if (detail.description != null && detail.description!.trim().isNotEmpty) ...[const SectionHeadRow(title: 'About'), Text(detail.description!, style: context.text.bodyMedium)],
        if (detail.upcoming.isNotEmpty) ...[
          const SectionHeadRow(title: 'Coming up'),
          RowGroup(
            children: [for (final s in detail.upcoming.take(4)) ListRow(title: sessionLine(s), subtitle: s.topic, leading: Icons.event_outlined, chevron: false)],
          ),
        ],
        if (detail.achievements.isNotEmpty) ...[
          const SectionHeadRow(title: 'Achievements'),
          TileStack(children: [for (final x in detail.achievements.take(5)) AchievementTile(achievement: x, showActivity: false)]),
        ],
      ],
    );
  }
}

/// Management: move an activity along (open it for sign-up, run it, close it).
class _StatusActions extends ConsumerWidget {
  const _StatusActions({required this.card});
  final ActivityCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = switch (card.status) {
      ActivityStatus.draft => [ActivityStatus.open],
      ActivityStatus.open => [ActivityStatus.running, ActivityStatus.closed],
      ActivityStatus.running => [ActivityStatus.closed],
      ActivityStatus.closed => [ActivityStatus.open],
    };
    return Wrap(
      spacing: Gaps.sm,
      runSpacing: Gaps.sm,
      children: [
        for (final s in next)
          SecondaryButton(
            label: switch (s) {
              ActivityStatus.open => card.status == ActivityStatus.closed ? 'Reopen sign-up' : 'Open for sign-up',
              ActivityStatus.running => 'Start running',
              ActivityStatus.closed => 'Close it',
              ActivityStatus.draft => 'Back to draft',
            },
            onPressed: () async {
              final ok = await runWrite(context, ref, () async => await ref.read(activitiesRepositoryProvider).setStatus(card.id, s), success: 'Now ${s.label.toLowerCase()}.');
              if (ok) refreshActivities(ref, activityId: card.id);
            },
          ),
      ],
    );
  }
}
