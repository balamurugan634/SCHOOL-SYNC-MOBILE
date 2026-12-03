import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../management/academics/academics_providers.dart' show managementSectionsProvider;
import '../workspace/workspace.dart';
import 'activity_logic.dart';
import 'activity_models.dart';
import 'activity_providers.dart';
import 'activity_repository.dart';
import 'activity_widgets.dart';

const List<(String, String)> _filters = [('current', 'Members'), ('pending', 'Waiting for approval'), ('waitlisted', 'Waiting list'), ('all', 'Everyone')];

/// The participants of an activity for the staff in charge: the member list with attendance %, approve / reject for requests, remove, and
/// adding whole classes.
class MembersView extends ConsumerStatefulWidget {
  const MembersView({super.key, required this.card});
  final ActivityCard card;
  @override
  ConsumerState<MembersView> createState() => _MembersViewState();
}

class _MembersViewState extends ConsumerState<MembersView> {
  int _filter = 0;

  void _changed() => refreshActivities(ref, activityId: widget.card.id);

  Future<void> _decide(Participant p, bool approve) async {
    final repo = ref.read(activitiesRepositoryProvider);
    if (!approve) {
      final ok = await confirmAction(context, title: 'Reject ${p.studentName}?', message: 'The family is told it was not accepted, without a reason.', confirmLabel: 'Reject', destructive: true);
      if (!ok || !mounted) return;
    }
    ParticipantStatus? out;
    final ok = await runWrite(context, ref, () async => out = approve ? await repo.approve(widget.card.id, p.id) : await repo.reject(widget.card.id, p.id));
    if (ok && mounted && approve) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(out == ParticipantStatus.waitlisted ? '${p.studentName} is on the waiting list: the activity is full.' : '${p.studentName} joined.')));
    }
    _changed();
  }

  Future<void> _remove(Participant p) async {
    final ok = await confirmAction(
      context,
      title: 'Remove ${p.studentName}?',
      message: 'The next student on the waiting list gets the place. ${p.studentName.split(' ').first} can only ask to join again, with approval.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final done = await runWrite(context, ref, () async => await ref.read(activitiesRepositoryProvider).remove(widget.card.id, [p.studentId]), success: '${p.studentName} was removed.');
    if (done) _changed();
  }

  Future<void> _addClass() async {
    final added = await showAppSheet<AddResult>(context, builder: (_) => _AddClassSheet(activityId: widget.card.id));
    if (added == null || !mounted) return;
    _changed();
    final skipped = added.skipped.length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${plural(added.added, 'student')} added${skipped > 0 ? ', $skipped skipped (not eligible, already in, or no place)' : ''}.'), duration: const Duration(seconds: 6)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final MembersQuery q = (activityId: card.id, status: _filters[_filter].$1);
    final list = ref.watch(membersProvider(q));
    final readOnly = ref.watch(readOnlyProvider);
    return Column(
      children: [
        FilterChips<int>(options: List.generate(_filters.length, (i) => i), selected: _filter, onSelected: (i) => setState(() => _filter = i), labelOf: (i) => _filters[i].$2),
        Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xs),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: readOnly ? null : _addClass, icon: const Icon(Icons.group_add_outlined), label: const Text('Add a class')),
          ),
        ),
        Expanded(
          child: AsyncBody<CursorList<Participant>>(
            value: list,
            onRetry: () => ref.invalidate(membersProvider(q)),
            isEmpty: (d) => d.items.isEmpty,
            empty: const EmptyState(icon: Icons.groups_outlined, title: 'Nobody here', message: 'Students who join, or are added, show up here.', compact: true),
            data: (d) => RefreshScroll(
              onRefresh: () async {
                ref.invalidate(membersProvider(q));
                try {
                  await ref.read(membersProvider(q).future);
                } catch (_) {}
              },
              children: [
                for (final p in d.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.sm),
                    child: _MemberTile(p: p, readOnly: readOnly, onDecide: (a) => _decide(p, a), onRemove: () => _remove(p)),
                  ),
                CursorFooter(list: d, onMore: () => ref.read(membersProvider(q).notifier).loadMore()),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({required this.p, required this.readOnly, required this.onDecide, required this.onRemove});
  final Participant p;
  final bool readOnly;
  final ValueChanged<bool> onDecide;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final removable = p.status == ParticipantStatus.active || p.status == ParticipantStatus.waitlisted || p.status == ParticipantStatus.pending;
    return AppCard(
      padding: const EdgeInsets.all(Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UserAvatar(name: p.studentName, size: 40),
              const SizedBox(width: Gaps.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.studentName, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                    Text([p.className, p.admissionNo].where((e) => e.isNotEmpty).join('  ·  '), style: context.text.bodySmall),
                    const SizedBox(height: Gaps.xs),
                    Wrap(
                      spacing: Gaps.sm,
                      runSpacing: Gaps.xs,
                      children: [
                        StatusChip(p.status == ParticipantStatus.waitlisted && p.waitlistPosition != null ? 'Waiting list: ${p.waitlistPosition}' : p.status.label, tone: participantTone(p.status)),
                        if (p.status == ParticipantStatus.active && p.sessionsMarked > 0)
                          StatusChip('Attendance ${pctText(p.attendancePct)}', tone: (p.attendancePct ?? 100) < 60 ? StatusTone.warning : StatusTone.neutral),
                        if (p.feeInvoiceStatus != null && p.feeInvoiceStatus != 'paid') StatusChip('Fee ${p.feeInvoiceStatus}', tone: StatusTone.warning),
                      ],
                    ),
                    if (p.consentBy != null && p.status != ParticipantStatus.rejected)
                      Padding(
                        padding: const EdgeInsets.only(top: Gaps.xs),
                        child: Text(
                          p.source == 'staff' ? 'Added by ${p.consentBy}' : 'Joined by ${p.consentBy}${p.consentAt == null ? '' : ', ${fmtShort(p.consentAt!)}'}',
                          style: context.text.labelSmall,
                        ),
                      ),
                  ],
                ),
              ),
              if (removable)
                PopupMenuButton<String>(
                  tooltip: 'More for ${p.studentName}',
                  onSelected: (_) => onRemove(),
                  itemBuilder: (_) => const [PopupMenuItem(value: 'remove', child: Text('Remove from the activity'))],
                ),
            ],
          ),
          if (p.status == ParticipantStatus.pending) ...[
            const SizedBox(height: Gaps.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: readOnly ? null : () => onDecide(false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      foregroundColor: context.tokens.danger,
                      side: BorderSide(color: context.tokens.danger.withValues(alpha: .5)),
                    ),
                    child: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: Gaps.sm),
                Expanded(
                  child: PrimaryButton(label: 'Approve', onPressed: readOnly ? null : () => onDecide(true)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Add every student of a class (eligible grade and capacity still apply: the ones that cannot be added are skipped).
class _AddClassSheet extends ConsumerStatefulWidget {
  const _AddClassSheet({required this.activityId});
  final String activityId;
  @override
  ConsumerState<_AddClassSheet> createState() => _AddClassSheetState();
}

class _AddClassSheetState extends ConsumerState<_AddClassSheet> {
  String? _section;
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    if (_section == null) {
      setState(() => _error = 'Choose a class.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref.read(activitiesRepositoryProvider).addClasses(widget.activityId, [_section!]);
      if (mounted) Navigator.pop(context, r);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sections = ref.watch(managementSectionsProvider);
    return Padding(
      padding: EdgeInsets.only(bottom: KeyboardInset.of(context)),
      child: SheetFrame(
        title: 'Add a class',
        subtitle: 'Every student of the class who is eligible and fits is added. Their families are told.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: Gaps.sm),
            sections.when(
              data: (list) => DropdownButtonFormField<String>(
                initialValue: _section,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Class'),
                items: [
                  for (final s in list)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text('${s.title}  (${s.studentCount})', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _section = v),
              ),
              loading: () => const LinearProgressIndicator(minHeight: 3),
              error: (_, _) => const InfoBanner(tone: BannerTone.warning, message: 'Could not load the classes. Your role may not be allowed to list them.'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: Gaps.md),
                child: InfoBanner(tone: BannerTone.danger, message: _error!),
              ),
            const SizedBox(height: Gaps.lg),
            PrimaryButton(label: 'Add the class', loading: _busy, onPressed: _go),
          ],
        ),
      ),
    );
  }
}
