import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../workspace/write_action.dart';
import 'complaint_composer.dart';
import 'complaint_dialogs.dart';
import 'complaint_handler_view.dart';
import 'complaint_models.dart';
import 'complaint_providers.dart';
import 'complaint_widgets.dart';

/// One complaint with its conversation. The server picks the view: the person who raised it gets their own (public thread only, the
/// buttons follow the `can*` flags), a handler gets the handler's (internal notes, assignment, status). A complaint the person may not see
/// (or that does not exist) is the same "not available" message. This is where every `complaint.*` notification opens.
class ComplaintDetailScreen extends ConsumerWidget {
  const ComplaintDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = complaintDetailProvider(id);
    final v = ref.watch(provider);
    Future<void> refresh() async {
      ref.invalidate(provider);
      ref.invalidate(complaintConfigProvider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return Scaffold(
      appBar: AppBar(title: Text(v.value?.number ?? 'Complaint')),
      body: v.hasError && !v.hasValue
          ? ErrorState(error: v.error!, onRetry: refresh, title: 'Complaint not available', message: complaintError(v.error!))
          : AsyncBody<ComplaintDetail>(
              value: v,
              onRetry: refresh,
              loading: const _DetailSkeleton(),
              data: (d) => switch (d) {
                final ComplaintHandlerDetail h => ComplaintHandlerView(h, onRefresh: refresh),
                final ComplaintMineDetail m => ComplaintMineView(m, onRefresh: refresh),
                _ => const SizedBox.shrink(),
              },
            ),
    );
  }
}

class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) => const SingleChildScrollView(
    physics: NeverScrollableScrollPhysics(),
    padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
    child: Column(children: [SkeletonCard(lines: 3), SizedBox(height: Gaps.md), SkeletonCard(lines: 4), SizedBox(height: Gaps.md), SkeletonCard(lines: 2)]),
  );
}

// ── the person who raised it ───────────────────────────────────────────────────────────────────

/// The complaint as the person who raised it sees it: the public thread, the status and what they can do next. The buttons are driven by the
/// `can*` flags of the server and nothing else. Never internal notes, never who handles it.
class ComplaintMineView extends ConsumerStatefulWidget {
  const ComplaintMineView(this.c, {super.key, required this.onRefresh});
  final ComplaintMineDetail c;
  final Future<void> Function() onRefresh;

  @override
  ConsumerState<ComplaintMineView> createState() => _ComplaintMineViewState();
}

class _ComplaintMineViewState extends ConsumerState<ComplaintMineView> {
  bool _busy = false;

  ComplaintMineDetail get c => widget.c;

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

  Future<void> _close() async {
    final out = await askCloseComplaint(context, rateOnly: false);
    if (out == null) return;
    await _do(() => ref.read(complaintActionsProvider).close(c.id, rating: out.rating, comment: out.comment), done: 'Closed. Thank you for telling us.');
  }

  Future<void> _rate() async {
    final out = await askCloseComplaint(context, rateOnly: true);
    if (out == null || out.rating == null) return;
    await _do(() => ref.read(complaintActionsProvider).rate(c.id, out.rating!, comment: out.comment), done: 'Thank you for your feedback.');
  }

  Future<void> _reopen() async {
    final reason = await askReopenReason(context);
    if (reason == null) return;
    await _do(() => ref.read(complaintActionsProvider).reopen(c.id, reason), done: 'Reopened. The school has been told.');
  }

  Future<void> _withdraw() async {
    final ok = await confirmAction(context, title: 'Withdraw this complaint?', message: 'The school will stop working on it. You can reopen it within a few days if you change your mind.', confirmLabel: 'Withdraw', destructive: true);
    if (!ok) return;
    await _do(() => ref.read(complaintActionsProvider).close(c.id), done: 'Withdrawn.');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final config = ref.watch(complaintConfigProvider).value;
    final resolved = c.status == ComplaintStatus.resolved;
    final closed = c.status == ComplaintStatus.closed;
    final sorted = [
      c.categoryName,
      c.about == null ? 'About the school' : 'About ${c.about!.name}',
      if (c.createdAt != null) 'Raised ${fmtShort(c.createdAt!)}',
    ].where((e) => e.isNotEmpty).join('  ·  ');
    return RefreshScroll(
      onRefresh: widget.onRefresh,
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
      children: [
        ComplaintHeader(c: c, children: [Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Text(sorted, style: context.text.bodySmall))]),
        if (c.respondBy != null && c.status.isActive) Padding(padding: const EdgeInsets.only(top: Gaps.md), child: InfoBanner(icon: Icons.schedule_rounded, message: 'The school will reply by ${fmtDateTime(c.respondBy!)}.')),
        const SizedBox(height: Gaps.lg),
        ComplaintWrittenCard(title: 'What you wrote', c: c),
        if (c.entries.isNotEmpty) ...[const SizedBox(height: Gaps.lg), ComplaintThread(entries: c.entries, viewer: ComplaintViewer.family)],
        if (resolved) ...[
          const SizedBox(height: Gaps.md),
          AppCard(
            tone: CardTone.tinted,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('The school marked this as resolved', style: context.text.titleSmall),
                const SizedBox(height: 2),
                Text(c.canReopen ? 'Is it sorted? If it is, close it. If not, reopen it and tell us what is still wrong.' : 'The time to reopen this has passed. If the problem is back, raise a new complaint.', style: context.text.bodyMedium),
                if (c.canClose || c.canReopen) const SizedBox(height: Gaps.md),
                if (c.canClose) PrimaryButton(label: 'Yes, close it', icon: Icons.check_circle_outline_rounded, loading: _busy, onPressed: _close),
                if (c.canClose && c.canReopen) const SizedBox(height: Gaps.sm),
                if (c.canReopen) SecondaryButton(label: 'Reopen', icon: Icons.replay_rounded, onPressed: _busy ? null : _reopen),
              ],
            ),
          ),
        ],
        if (closed) ...[
          const SizedBox(height: Gaps.md),
          AppCard(
            tone: CardTone.subtle,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('This complaint is closed', style: context.text.titleSmall),
                if (c.rating != null) Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: Row(children: [ComplaintStars(value: c.rating), const SizedBox(width: Gaps.sm), Expanded(child: Text(c.ratingComment ?? 'Your rating', style: context.text.bodySmall?.copyWith(color: t.textSecondary)))])),
                if (!c.canReopen) Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: Text('The time to reopen this has passed. If the problem is back, raise a new complaint.', style: context.text.bodySmall)),
                if (c.canRate || c.canReopen) const SizedBox(height: Gaps.md),
                if (c.canRate) SecondaryButton(label: 'Rate how it was handled', icon: Icons.star_outline_rounded, onPressed: _busy ? null : _rate),
                if (c.canRate && c.canReopen) const SizedBox(height: Gaps.sm),
                if (c.canReopen) SecondaryButton(label: 'Reopen', icon: Icons.replay_rounded, onPressed: _busy ? null : _reopen),
              ],
            ),
          ),
        ],
        if (c.canReply) ...[
          const SizedBox(height: Gaps.lg),
          Text('Add a message', style: context.text.titleSmall),
          const SizedBox(height: Gaps.sm),
          ComplaintComposer(
            label: 'Message to the school',
            hint: 'Write here',
            submitLabel: 'Send',
            limits: config?.limits ?? const ComplaintLimits(),
            onSend: (body, ids, clientId) async {
              await runWriteOrThrow(ref, () => ref.read(complaintActionsProvider).reply(c.id, body: body, attachmentFileIds: ids, clientId: clientId));
            },
          ),
        ],
        if (c.canClose && !resolved) ...[const SizedBox(height: Gaps.lg), GhostButton(label: 'Withdraw this complaint', onPressed: _busy ? null : _withdraw)],
      ],
    );
  }
}
