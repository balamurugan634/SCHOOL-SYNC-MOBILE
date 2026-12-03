import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../workspace/write_action.dart';
import 'complaint_composer.dart';
import 'complaint_dialogs.dart';
import 'complaint_models.dart';
import 'complaint_providers.dart';
import 'complaint_widgets.dart';

/// "Handled by" choice: a record so that "nobody yet" (a null id) is a value of its own.
typedef _Who = (String?,);

/// The handler's view (`complaints:manage` at school scope): the whole thread with internal notes, assignment, status, priority, category
/// and the service-level clock. A complaint about the handler, or raised by them, is never delivered to this screen (the API answers 404).
class ComplaintHandlerView extends ConsumerStatefulWidget {
  const ComplaintHandlerView(this.c, {super.key, required this.onRefresh});
  final ComplaintHandlerDetail c;
  final Future<void> Function() onRefresh;

  @override
  ConsumerState<ComplaintHandlerView> createState() => _ComplaintHandlerViewState();
}

class _ComplaintHandlerViewState extends ConsumerState<ComplaintHandlerView> {
  bool _busy = false;
  bool _note = false;

  ComplaintHandlerDetail get c => widget.c;

  Future<void> _do(Future<Object?> Function() action, {String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await runWrite(
        context,
        ref,
        () async {
          await action();
        },
        success: done,
        onError: (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(complaintError(e)), duration: const Duration(seconds: 6)));
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _move(ComplaintStatus to) async {
    final actions = ref.read(complaintActionsProvider);
    if (to == ComplaintStatus.resolved) {
      final message = await askResolveMessage(context);
      if (message == null) return;
      await _do(() => actions.patch(c.id, status: to, message: message), done: 'Marked as resolved. The family has been told.');
      return;
    }
    if (to == ComplaintStatus.escalated) {
      final ok = await confirmAction(context, title: 'Pass this to the next level?', message: 'It moves up to the next handler (principal, administrator, super administrator) and you may no longer be the one handling it.', confirmLabel: 'Escalate');
      if (!ok) return;
    }
    await _do(() => actions.patch(c.id, status: to), done: to == ComplaintStatus.escalated ? 'Passed to the next level.' : 'Marked as ${to.label.toLowerCase()}.');
  }

  Future<void> _assign() async {
    final who = await pickOne<_Who>(
      context,
      title: 'Handled by',
      selected: (c.assignedTo?.userId,),
      choices: [
        const ComplaintChoice<_Who>((null,), 'Nobody yet'),
        for (final a in c.assignable) ComplaintChoice<_Who>((a.userId,), a.name, caption: a.role),
        // the current handler stays visible even when no longer assignable
        if (c.assignedTo != null && !c.assignable.any((a) => a.userId == c.assignedTo!.userId)) ComplaintChoice<_Who>((c.assignedTo!.userId,), c.assignedTo!.name),
      ],
    );
    if (who == null || who.$1 == c.assignedTo?.userId) return;
    await _do(() => ref.read(complaintActionsProvider).patch(c.id, assigneeId: who.$1, unassign: who.$1 == null), done: who.$1 == null ? 'Unassigned.' : 'Assigned.');
  }

  Future<void> _priority() async {
    final p = await pickOne<ComplaintPriority>(context, title: 'Priority', selected: c.priority, choices: [for (final p in ComplaintPriority.values) ComplaintChoice(p, p.label)]);
    if (p == null || p == c.priority) return;
    await _do(() => ref.read(complaintActionsProvider).patch(c.id, priority: p), done: 'Priority changed.');
  }

  Future<void> _category(List<ComplaintCategory> categories) async {
    final id = await pickOne<String>(context, title: 'Category', selected: c.categoryId, choices: [for (final k in categories) ComplaintChoice(k.id, k.name)]);
    if (id == null || id == c.categoryId) return;
    await _do(() => ref.read(complaintActionsProvider).patch(c.id, categoryId: id), done: 'Category changed.');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final config = ref.watch(complaintConfigProvider).value;
    final closed = c.status == ComplaintStatus.closed;
    final primary = c.status.primaryMove;
    final others = [for (final m in c.status.handlerMoves) if (m != primary) m];
    return RefreshScroll(
      onRefresh: widget.onRefresh,
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
      children: [
        ComplaintHeader(
          c: c,
          alwaysPriority: true,
          extraChips: [
            ComplaintSlaChip(c),
            if (c.escalationLevel > 0) StatusChip('Escalated ${c.escalationLevel}x', tone: StatusTone.danger),
            if (c.reopenCount > 0) StatusChip('Reopened ${c.reopenCount}x', tone: StatusTone.warning),
          ],
        ),
        const SizedBox(height: Gaps.md),
        AppCard(
          tone: CardTone.subtle,
          child: Column(
            children: [
              ComplaintFact('Raised by', c.raisedBy.label + (c.raisedBy.admissionNo != null && !c.raisedBy.isStaff ? ' · ${c.raisedBy.admissionNo}' : '')),
              ComplaintFact('About', c.about?.label ?? 'The school in general'),
              ComplaintFact('Category', c.categoryName),
              ComplaintFact('Handled by', c.assignedTo?.name ?? 'Nobody yet'),
              if (c.createdAt != null) ComplaintFact('Raised', fmtDateTime(c.createdAt!)),
              if (c.firstRespondedAt != null) ComplaintFact('First reply', fmtDateTime(c.firstRespondedAt!)),
              if (c.rating != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(width: 92, child: Text('Rating', style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
                      ComplaintStars(value: c.rating, size: 18),
                      if (c.ratingComment != null) Expanded(child: Padding(padding: const EdgeInsets.only(left: Gaps.sm), child: Text(c.ratingComment!, style: context.text.bodySmall))),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (c.about != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Row(children: [Icon(Icons.lock_outline_rounded, size: 16, color: t.textSecondary), const SizedBox(width: 6), Expanded(child: Text('${c.about!.name} cannot see this complaint, its replies or notes.', style: context.text.bodySmall?.copyWith(color: t.textSecondary)))])),
        if (!closed) ...[
          const SizedBox(height: Gaps.lg),
          Text('Handle', style: context.text.titleSmall),
          const SizedBox(height: Gaps.sm),
          if (primary != null && c.status.handlerMoves.contains(primary)) PrimaryButton(label: _moveLabel(primary), icon: _moveIcon(primary), loading: _busy, onPressed: () => _move(primary)),
          if (others.isNotEmpty) ...[
            const SizedBox(height: Gaps.sm),
            Wrap(spacing: Gaps.sm, runSpacing: Gaps.sm, children: [for (final m in others) SizedBox(width: _halfWidth(context), child: SecondaryButton(label: _moveLabel(m), icon: _moveIcon(m), onPressed: _busy ? null : () => _move(m)))]),
          ],
          const SizedBox(height: Gaps.md),
          RowGroup(
            children: [
              ListRow(title: 'Handled by', subtitle: c.assignedTo?.name ?? 'Nobody yet', leading: Icons.person_outline_rounded, onTap: _busy ? null : _assign),
              ListRow(title: 'Priority', subtitle: c.priority.label, leading: Icons.flag_outlined, onTap: _busy ? null : _priority),
              ListRow(title: 'Category', subtitle: c.categoryName, leading: Icons.label_outline_rounded, onTap: _busy || config == null ? null : () => _category(config.categories)),
            ],
          ),
        ],
        const SizedBox(height: Gaps.lg),
        ComplaintWrittenCard(title: 'What was written', c: c),
        if (c.entries.isNotEmpty) ...[const SizedBox(height: Gaps.lg), ComplaintThread(entries: c.entries, viewer: ComplaintViewer.handler)],
        const SizedBox(height: Gaps.md),
        if (closed)
          InfoBanner(message: 'This complaint is closed${c.closedAt == null ? '' : ' (${fmtShort(c.closedAt!)})'}. You can still read it here.')
        else ...[
          FilterChips<bool>(options: const [false, true], selected: _note, onSelected: (n) => setState(() => _note = n), labelOf: (n) => n ? 'Internal note' : 'Reply to the family', padding: EdgeInsets.zero),
          if (_note) Padding(padding: const EdgeInsets.only(bottom: Gaps.sm), child: Text('Only handlers see internal notes. The family and the staff member concerned never do.', style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
          ComplaintComposer(
            key: ValueKey(_note),
            note: _note,
            label: _note ? 'Internal note' : 'Reply to the family',
            hint: _note ? 'Write a note for the other handlers' : 'Write your reply',
            submitLabel: _note ? 'Save note' : 'Send reply',
            limits: config?.limits ?? const ComplaintLimits(),
            onSend: (body, ids, clientId) async {
              final actions = ref.read(complaintActionsProvider);
              final messenger = ScaffoldMessenger.of(context);
              final note = _note;
              await runWriteOrThrow(ref, () => note ? actions.note(c.id, body: body, attachmentFileIds: ids, clientId: clientId) : actions.reply(c.id, body: body, attachmentFileIds: ids, clientId: clientId));
              messenger.showSnackBar(SnackBar(content: Text(note ? 'Note saved. The family cannot see it.' : 'Reply sent to the family.')));
            },
          ),
        ],
      ],
    );
  }

  double _halfWidth(BuildContext context) => (MediaQuery.sizeOf(context).width - Gaps.page * 2 - Gaps.sm) / 2;

  String _moveLabel(ComplaintStatus m) => switch (m) {
    ComplaintStatus.acknowledged => 'Acknowledge',
    ComplaintStatus.inReview => c.status == ComplaintStatus.resolved ? 'Back to review' : 'Start review',
    ComplaintStatus.resolved => 'Resolve',
    ComplaintStatus.escalated => 'Escalate',
    ComplaintStatus.closed => 'Close',
    _ => m.label,
  };

  IconData _moveIcon(ComplaintStatus m) => switch (m) {
    ComplaintStatus.acknowledged => Icons.thumb_up_alt_outlined,
    ComplaintStatus.inReview => Icons.play_circle_outline_rounded,
    ComplaintStatus.resolved => Icons.check_circle_outline_rounded,
    ComplaintStatus.escalated => Icons.arrow_circle_up_rounded,
    ComplaintStatus.closed => Icons.cancel_outlined,
    _ => Icons.circle_outlined,
  };
}
