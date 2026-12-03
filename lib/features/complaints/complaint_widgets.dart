import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../core/util/format.dart';
import '../../data/json.dart';
import '../../data/repositories/files_repository.dart';
import '../workspace/error_copy.dart';
import '../workspace/staff_context.dart' show readOnlyProvider;
import 'complaint_models.dart';

/// What a person is told when one of the complaints calls fails. The API's own sentence is kept whenever it is already written for
/// people (the reopen window, the daily limit), so only the codes that need plainer words are listed.
const _copy = <String, String>{
  'COMPLAINTS_DISABLED': 'The school is not taking new complaints here right now. Please speak to the school office.',
  'CATEGORY_INVALID': 'That category is no longer available. Choose another one.',
  'ABOUT_INVALID': 'That staff member was not found. Choose someone else, or pick "The school in general".',
  'ABOUT_SELF': 'You cannot raise a complaint about yourself.',
  'COMPLAINT_NOT_OPEN': 'This complaint is resolved. Reopen it if you want to add something.',
  'ATTACHMENT_NOT_FOUND': 'One of the files could not be found. Remove it and add it again.',
  'ATTACHMENT_IN_USE': 'A file can be attached once only. Add the file again.',
  'TOO_MANY_ATTACHMENTS': 'You can attach up to five files.',
  'ALREADY_RATED': 'You have already rated this complaint.',
  'INVALID_TRANSITION': 'That is not possible from where the complaint is now. Pull down to refresh and try again.',
  'ASSIGNEE_INVALID': 'That person cannot handle this complaint. Choose someone else.',
  'NOBODY_ABOVE': 'There is nobody above to pass this to.',
};

String complaintError(Object error) {
  final e = AppException.from(error);
  if (e.kind == ErrorKind.notFound) return 'That complaint is not available. It may have been removed, or it is outside your access.';
  // The API's sentence names the limit ("up to 5 complaints a day"), which the generic "too many requests" does not.
  if (e.code == 'COMPLAINT_RATE_LIMITED') return e.displayMessage;
  return _copy[e.code] ?? friendlyError(error);
}

/// A write whose failure the caller shows itself (the composer keeps the text and shows the message inline). Refuses at once while the
/// school is in view-only mode, with the same words the server would answer.
Future<void> runWriteOrThrow(WidgetRef ref, Future<Object?> Function() action) async {
  if (ref.read(readOnlyProvider)) {
    throw const AppException(kind: ErrorKind.subscriptionExpired, code: 'SUBSCRIPTION_EXPIRED', message: 'Your school is in view-only mode, so changes are switched off until the subscription is renewed.');
  }
  await action();
}

// ── badges ─────────────────────────────────────────────────────────────────────────────────────

StatusTone complaintStatusTone(ComplaintStatus s) => switch (s) {
  ComplaintStatus.open || ComplaintStatus.reopened => StatusTone.warning,
  ComplaintStatus.acknowledged || ComplaintStatus.inReview => StatusTone.brand,
  ComplaintStatus.resolved => StatusTone.success,
  ComplaintStatus.closed => StatusTone.neutral,
  ComplaintStatus.escalated => StatusTone.danger,
};

class ComplaintStatusChip extends StatelessWidget {
  const ComplaintStatusChip(this.c, {super.key});
  final ComplaintCore c;

  @override
  Widget build(BuildContext context) => StatusChip(c.statusLabel, tone: complaintStatusTone(c.status));
}

/// High and urgent only (unless [always]), so a list stays calm.
class ComplaintPriorityChip extends StatelessWidget {
  const ComplaintPriorityChip(this.priority, {super.key, this.always = false});
  final ComplaintPriority priority;
  final bool always;

  @override
  Widget build(BuildContext context) {
    if (!always && !priority.stands) return const SizedBox.shrink();
    return StatusChip(priority.label, tone: switch (priority) {
      ComplaintPriority.urgent => StatusTone.danger,
      ComplaintPriority.high => StatusTone.warning,
      _ => StatusTone.neutral,
    });
  }
}

/// "in 3 h", "2 days late", "10 min late".
String dueText(DateTime due, [DateTime? now]) {
  final diff = due.difference(now ?? DateTime.now());
  final a = diff.abs();
  final t = a.inMinutes < 60 ? '${a.inMinutes < 1 ? 1 : a.inMinutes} min' : (a.inHours < 48 ? '${a.inHours} h' : '${(a.inHours / 24).round()} days');
  return diff.isNegative ? '$t late' : 'in $t';
}

/// What a handler should know at a glance: a missed target, or the next one coming.
class ComplaintSlaChip extends StatelessWidget {
  const ComplaintSlaChip(this.c, {super.key, this.now});
  final ComplaintHandlerItem c;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final n = now;
    switch (c.overdue) {
      case ComplaintOverdue.firstResponse:
        return StatusChip(c.firstResponseDueAt == null ? 'Reply overdue' : 'Reply overdue, ${dueText(c.firstResponseDueAt!, n)}', tone: StatusTone.danger, icon: Icons.schedule_rounded);
      case ComplaintOverdue.resolution:
        return StatusChip(c.resolutionDueAt == null ? 'Past target' : 'Past target, ${dueText(c.resolutionDueAt!, n)}', tone: StatusTone.danger, icon: Icons.schedule_rounded);
      case null:
        break;
    }
    if (!c.status.isActive) return const SizedBox.shrink();
    if (c.firstRespondedAt == null && c.firstResponseDueAt != null) return StatusChip('Reply due ${dueText(c.firstResponseDueAt!, n)}', tone: StatusTone.neutral, icon: Icons.schedule_rounded);
    if (c.resolutionDueAt != null) return StatusChip('Resolve ${dueText(c.resolutionDueAt!, n)}', tone: StatusTone.neutral, icon: Icons.flag_outlined);
    return const SizedBox.shrink();
  }
}

/// "Reply expected by Wed, 3:40 pm" for a complaint nobody has answered yet; null otherwise. The list items do not carry the promised time,
/// so it is worked out from the school's service level (normal priority; an urgent one has a shorter promise that the detail shows).
String? respondByHint(ComplaintMineItem c, ComplaintConfig? config) {
  if (c.status != ComplaintStatus.open || c.schoolReplies > 0 || c.priority == ComplaintPriority.urgent) return null;
  final created = c.createdAt;
  if (created == null || config == null) return null;
  return 'Reply expected by ${fmtDateTime(created.add(Duration(hours: config.firstResponseHours)))}';
}

// ── rating ─────────────────────────────────────────────────────────────────────────────────────

/// 1-5 stars. With [onChanged] it is a picker (each star is a 48 dp target).
class ComplaintStars extends StatelessWidget {
  const ComplaintStars({super.key, required this.value, this.onChanged, this.size = 22});
  final int? value;
  final ValueChanged<int>? onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final v = value ?? 0;
    return Semantics(
      label: onChanged == null ? 'Rating: ${value ?? 'none'} out of 5' : 'Your rating',
      container: true,
      // A picker shares the width it is given (a dialog on a narrow phone is ~190 dp), 48 dp per star at most.
      child: LayoutBuilder(
        builder: (context, box) {
          final each = box.maxWidth.isFinite ? (box.maxWidth / 5).clamp(32.0, 48.0) : 48.0;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var n = 1; n <= 5; n++)
                onChanged == null
                    ? Icon(n <= v ? Icons.star_rounded : Icons.star_outline_rounded, size: size, color: n <= v ? t.warningBright : t.textTertiary)
                    : Tooltip(
                        message: '$n ${n == 1 ? 'star' : 'stars'}',
                        child: InkResponse(
                          onTap: () => onChanged!(n),
                          radius: 24,
                          child: SizedBox(width: each, height: 48, child: Center(child: Icon(n <= v ? Icons.star_rounded : Icons.star_outline_rounded, size: size + 6, color: n <= v ? t.warningBright : t.textTertiary))),
                        ),
                      ),
            ],
          );
        },
      ),
    );
  }
}

// ── files ──────────────────────────────────────────────────────────────────────────────────────

/// An attached photo or PDF: tap to download and open it (the API checks who may read it).
class ComplaintAttachmentTile extends ConsumerWidget {
  const ComplaintAttachmentTile(this.a, {super.key});
  final Attachment a;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPdf = (a.mimeType ?? '').contains('pdf') || a.name.toLowerCase().endsWith('.pdf');
    return ListRow(
      title: a.name,
      subtitle: a.sizeBytes == null ? null : fileSize(a.sizeBytes),
      leading: isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined,
      dense: true,
      chevron: false,
      trailing: const Icon(Icons.open_in_new_rounded, size: 18),
      onTap: () async {
        try {
          await ref.read(filesRepositoryProvider).openStored(a);
        } catch (e) {
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(complaintError(e))));
        }
      },
    );
  }
}

// ── the thread ─────────────────────────────────────────────────────────────────────────────────

/// Which side the person reading is on: the family's own messages are on the right, or the school's (a handler).
enum ComplaintViewer { family, handler }

class ComplaintThread extends StatelessWidget {
  const ComplaintThread({super.key, required this.entries, required this.viewer});
  final List<ComplaintEntry> entries;
  final ComplaintViewer viewer;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final e in entries) Padding(padding: const EdgeInsets.only(bottom: Gaps.sm), child: e.isEvent ? _EventLine(e) : _Bubble(e: e, viewer: viewer)),
      ],
    );
  }
}

class _EventLine extends StatelessWidget {
  const _EventLine(this.e);
  final ComplaintEntry e;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final when = e.createdAt == null ? '' : ' · ${fmtDateTime(e.createdAt!)}';
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: 4),
        decoration: BoxDecoration(color: t.sunken, borderRadius: BorderRadius.circular(Radii.pill)),
        child: Text('${e.body}$when', textAlign: TextAlign.center, style: context.text.labelSmall?.copyWith(color: t.textSecondary)),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.e, required this.viewer});
  final ComplaintEntry e;
  final ComplaintViewer viewer;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final note = e.isNote;
    final mine = viewer == ComplaintViewer.family ? e.fromMe : e.fromSchool;
    final who = e.fromMe ? 'You' : (e.authorName ?? (e.fromSchool ? 'The school' : 'Family'));
    final bg = note ? t.warningTint : (mine ? t.brand.soft : t.surface);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .88),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.sm),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Radii.lg), border: Border.all(color: note ? t.warning.withValues(alpha: .35) : t.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: Gaps.sm,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(who, style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
                  if (note) const StatusChip('Internal note', tone: StatusTone.warning, icon: Icons.lock_outline_rounded),
                  if (e.createdAt != null) Text(fmtDateTime(e.createdAt!), style: context.text.labelSmall?.copyWith(color: t.textSecondary)),
                ],
              ),
              if (e.body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(e.body, style: context.text.bodyMedium)),
              for (final a in e.attachments) ComplaintAttachmentTile(a),
            ],
          ),
        ),
      ),
    );
  }
}

/// A short "label  value" pair for the header of a complaint.
class ComplaintFact extends StatelessWidget {
  const ComplaintFact(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 92, child: Text(label, style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
          Expanded(child: Text(value, style: context.text.bodyMedium)),
        ],
      ),
    );
  }
}

/// Number, title, status and the few facts every view starts with.
class ComplaintHeader extends StatelessWidget {
  const ComplaintHeader({super.key, required this.c, this.extraChips = const [], this.children = const [], this.alwaysPriority = false});
  final ComplaintCore c;
  final List<Widget> extraChips;

  /// Show the priority even when it is normal (the handler's view).
  final bool alwaysPriority;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(c.number, style: context.text.labelMedium?.copyWith(color: t.textSecondary, fontFeatures: const [FontFeature.tabularFigures()])),
        const SizedBox(height: 2),
        Semantics(header: true, child: Text(c.subject, style: context.text.h3)),
        const SizedBox(height: Gaps.sm),
        Wrap(spacing: Gaps.sm, runSpacing: Gaps.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [ComplaintStatusChip(c), ComplaintPriorityChip(c.priority, always: alwaysPriority), ...extraChips]),
        ...children,
      ],
    );
  }
}

/// What was written first: the details and the files that went with them.
class ComplaintWrittenCard extends StatelessWidget {
  const ComplaintWrittenCard({super.key, required this.title, required this.c});
  final String title;
  final ComplaintDetail c;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: context.text.labelMedium?.copyWith(color: context.tokens.textSecondary)),
        const SizedBox(height: Gaps.xs),
        Text(c.details, style: context.text.bodyMedium),
        for (final a in c.attachments) ComplaintAttachmentTile(a),
      ],
    ),
  );
}
