import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/design.dart';
import '../../../core/network/app_exception.dart';
import '../../../core/util/format.dart';
import '../../../data/models/attendance.dart';
import '../../../data/models/staff/roll_call.dart';
import '../../workspace/workspace.dart';

/// The plain-language reason a roll call cannot be changed (a `blockedReason` or warning code from the API).
String rollCallReasonCopy(String code) {
  if (code == 'PRE_MARKED_FROM_LEAVE') return 'Students on approved leave were marked as Leave automatically.';
  return friendlyError(AppException(kind: ErrorKind.unknown, code: code, message: 'This roll call cannot be changed.'));
}

/// Light tap feedback; never delays the action.
void _tick() => HapticFeedback.selectionClick();

/// One round 48 dp toggle used in the roll call row (Present / Absent). Choosing it fills the circle with the status colour and pops it
/// slightly, with a check or cross that fades in (colour is never the only signal: the icon changes too). The label lives in the
/// tooltip and semantics. With reduce motion the change is instant.
class _StatusButton extends StatelessWidget {
  const _StatusButton({required this.status, required this.selected, required this.onTap, required this.semanticLabel});
  final AttendanceStatus status;
  final bool selected;
  final VoidCallback? onTap;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fill = switch (attendanceTone(status)) {
      StatusTone.success => t.success,
      StatusTone.danger => t.danger,
      StatusTone.warning => t.warning,
      _ => t.brand.solid,
    };
    final onFill = t.dark ? t.bg : Colors.white;
    final reduce = reduceMotion(context);
    final d = reduce ? Duration.zero : Motion.fast;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: semanticLabel,
      excludeSemantics: true,
      child: Tooltip(
        message: status.label,
        child: PressScale(
          onTap: onTap,
          scale: .86,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: AnimatedScale(
                scale: selected ? 1.06 : 1,
                duration: d,
                curve: Motion.pop,
                child: AnimatedContainer(
                  duration: d,
                  curve: Motion.standard,
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? fill : Colors.transparent,
                    border: Border.all(color: selected ? fill : t.borderStrong, width: selected ? 0 : 1.5),
                  ),
                  child: AnimatedSwitcher(
                    duration: d,
                    switchInCurve: Motion.emphasized,
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: ScaleTransition(scale: Tween<double>(begin: .6, end: 1).animate(a), child: c),
                    ),
                    child: Icon(attendanceIcon(status), key: ValueKey(selected), size: 22, color: selected ? onFill : t.textTertiary),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A roll call row (>= 64 dp): avatar, name, roll number, and one-hand controls: Present, Absent, and "more" (late / leave /
/// half-day / remark). Swipe right = Present, swipe left = Absent (the buttons do the same, so swiping is never required).
/// An absent student's row washes red so exceptions stand out; the status chip appears for the statuses the two buttons do not show.
class RollCallRow extends StatelessWidget {
  const RollCallRow({
    super.key,
    required this.student,
    required this.status,
    required this.remark,
    required this.editable,
    required this.locked,
    required this.onSet,
    required this.onMore,
    this.onCorrect,
    this.allowHalfDay = true,
  });

  final RosterStudent student;
  final AttendanceStatus? status;
  final String? remark;
  final bool editable;

  /// On approved leave: the API records Leave, the row cannot be changed.
  final bool locked;
  final ValueChanged<AttendanceStatus> onSet;
  final VoidCallback onMore;

  /// Closed roll call: ask for a correction (null when this student has no saved record).
  final VoidCallback? onCorrect;

  /// False when the school marks each half of the day on its own: there is no "Half day" status then.
  final bool allowHalfDay;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final showControls = editable && !locked;
    final exceptional = status == AttendanceStatus.late || status == AttendanceStatus.leave || status == AttendanceStatus.halfDay;
    final absent = status == AttendanceStatus.absent;
    final showChip = !showControls || exceptional;
    final meta = <Widget>[
      if (student.rollNo != null)
        Text(
          'Roll ${student.rollNo}',
          style: context.text.labelSmall?.copyWith(color: t.textSecondary, fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      if (showChip) AttendanceChip(status),
      if (locked) Text('On approved leave', style: context.text.labelSmall?.copyWith(color: t.textSecondary)),
      if (remark != null && remark!.isNotEmpty)
        Text(
          remark!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.labelSmall?.copyWith(color: t.textSecondary),
        ),
    ];
    final info = Expanded(
      child: MergeSemantics(
        child: Row(
          children: [
            ExcludeSemantics(child: UserAvatar(name: student.name, size: 40)),
            const SizedBox(width: Gaps.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    student.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (meta.isNotEmpty) ...[const SizedBox(height: 2), Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: meta)],
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final row = AnimatedContainer(
      duration: reduceMotion(context) ? Duration.zero : Motion.fast,
      curve: Motion.standard,
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.only(left: Gaps.md, right: Gaps.xs, top: 6, bottom: 6),
      decoration: BoxDecoration(
        color: absent ? t.dangerTint : t.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: absent ? t.danger.withValues(alpha: .3) : t.border),
      ),
      child: Row(
        children: [
          info,
          if (showControls) ...[
            _StatusButton(status: AttendanceStatus.present, selected: status == AttendanceStatus.present, semanticLabel: 'Mark ${student.name} present', onTap: () => _set(AttendanceStatus.present)),
            _StatusButton(status: AttendanceStatus.absent, selected: status == AttendanceStatus.absent, semanticLabel: 'Mark ${student.name} absent', onTap: () => _set(AttendanceStatus.absent)),
            Semantics(
              button: true,
              label: 'More options for ${student.name}: ${allowHalfDay ? 'late, leave, half day, remark' : 'late, leave, remark'}',
              excludeSemantics: true,
              child: Tooltip(
                message: allowHalfDay ? 'Late, leave, half day or a remark' : 'Late, leave or a remark',
                child: PressScale(
                  onTap: onMore,
                  scale: .86,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(
                      exceptional ? attendanceIcon(status) : Icons.more_horiz_rounded,
                      size: 22,
                      color: exceptional ? (status == AttendanceStatus.leave ? t.info : t.warning) : t.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ] else if (onCorrect != null)
            IconButton(
              tooltip: 'Request a correction for ${student.name}',
              onPressed: onCorrect,
              icon: const Icon(Icons.edit_note_rounded),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
        ],
      ),
    );

    Widget content = row;
    if (showControls) {
      content = Dismissible(
        key: ValueKey('swipe-${student.studentId}'),
        direction: DismissDirection.horizontal,
        confirmDismiss: (dir) async {
          _set(dir == DismissDirection.startToEnd ? AttendanceStatus.present : AttendanceStatus.absent);
          return false;
        },
        background: _SwipeHint(color: t.successTint, fg: t.success, icon: Icons.check_rounded, label: 'Present', alignment: Alignment.centerLeft),
        secondaryBackground: _SwipeHint(color: t.dangerTint, fg: t.danger, icon: Icons.close_rounded, label: 'Absent', alignment: Alignment.centerRight),
        child: row,
      );
    } else if (onCorrect != null) {
      content = PressScale(onTap: onCorrect, scale: .985, child: row);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.page, vertical: 3),
      child: content,
    );
  }

  void _set(AttendanceStatus s) {
    _tick();
    onSet(s);
  }
}

class _SwipeHint extends StatelessWidget {
  const _SwipeHint({required this.color, required this.fg, required this.icon, required this.label, required this.alignment});
  final Color color;
  final Color fg;
  final IconData icon;
  final String label;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Radii.lg)),
    alignment: alignment,
    padding: const EdgeInsets.symmetric(horizontal: Gaps.xl),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: fg),
        const SizedBox(width: 8),
        Text(label, style: context.text.labelLarge?.copyWith(color: fg)),
      ],
    ),
  );
}

/// All five statuses (four when [allowHalfDay] is false: halves mode) plus a remark, for the cases the two big buttons do not cover.
Future<void> showStatusSheet(
  BuildContext context, {
  required RosterStudent student,
  required AttendanceStatus? current,
  required String? remark,
  required void Function(AttendanceStatus status, String remark) onSave,
  bool allowHalfDay = true,
}) {
  return showAppSheet<void>(
    context,
    builder: (_) => _StatusSheet(student: student, current: current, remark: remark, onSave: onSave, allowHalfDay: allowHalfDay),
  );
}

class _StatusSheet extends StatefulWidget {
  const _StatusSheet({required this.student, required this.current, required this.remark, required this.onSave, required this.allowHalfDay});
  final RosterStudent student;
  final AttendanceStatus? current;
  final String? remark;
  final void Function(AttendanceStatus status, String remark) onSave;
  final bool allowHalfDay;

  @override
  State<_StatusSheet> createState() => _StatusSheetState();
}

class _StatusSheetState extends State<_StatusSheet> {
  // A saved "Half day" (from before the school switched to halves) is not offered any more: the teacher picks again.
  late AttendanceStatus? _status = !widget.allowHalfDay && widget.current == AttendanceStatus.halfDay ? null : widget.current;
  late final _remark = TextEditingController(text: widget.remark ?? '');

  @override
  void dispose() {
    _remark.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: EdgeInsets.only(bottom: KeyboardInset.of(context)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(widget.student.name, style: context.text.titleLarge)),
            if (widget.student.rollNo != null) Text('Roll no. ${widget.student.rollNo}', style: context.text.bodySmall),
            const SizedBox(height: Gaps.md),
            for (final s in AttendanceStatus.values.where((s) => widget.allowHalfDay || s != AttendanceStatus.halfDay))
              Semantics(
                button: true,
                selected: _status == s,
                child: PressScale(
                  onTap: () => setState(() => _status = s),
                  scale: .98,
                  child: AnimatedContainer(
                    duration: reduceMotion(context) ? Duration.zero : Motion.fast,
                    curve: Motion.standard,
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
                    margin: const EdgeInsets.only(bottom: 4),
                    decoration: BoxDecoration(
                      color: _status == s ? t.brand.soft : t.subtle,
                      borderRadius: BorderRadius.circular(Radii.md),
                      border: Border.all(color: _status == s ? t.brand.solid.withValues(alpha: .5) : Colors.transparent),
                    ),
                    child: Row(
                      children: [
                        Icon(attendanceIcon(s), color: _status == s ? t.brand.ink : t.textSecondary),
                        const SizedBox(width: Gaps.md),
                        Expanded(
                          child: Text(s.label, style: context.text.bodyLarge?.copyWith(fontWeight: _status == s ? FontWeight.w600 : FontWeight.w400)),
                        ),
                        if (_status == s) Icon(Icons.check_rounded, color: t.brand.ink),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: Gaps.md),
            TextField(
              controller: _remark,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Remark (optional)', hintText: 'For example: left at lunch'),
            ),
            const SizedBox(height: Gaps.sm),
            PrimaryButton(
              label: 'Save',
              onPressed: _status == null
                  ? null
                  : () {
                      widget.onSave(_status!, _remark.text);
                      Navigator.pop(context);
                    },
            ),
          ],
        ),
      ),
    );
  }
}

/// Counts as chips: Present 20, Absent 2 ... (only the non-zero ones) plus "Not marked n".
class CountChips extends StatelessWidget {
  const CountChips({super.key, required this.counts, this.showHalfDay = true});
  final StatusCounts counts;

  /// False in halves mode, where there is no "Half day" status.
  final bool showHalfDay;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final s in AttendanceStatus.values)
        if (counts.of(s) > 0 && (showHalfDay || s != AttendanceStatus.halfDay)) StatusChip('${s.label} ${counts.of(s)}', tone: attendanceTone(s), icon: attendanceIcon(s)),
      if (counts.unmarked > 0) StatusChip('Not marked ${counts.unmarked}', tone: StatusTone.neutral, icon: Icons.remove_rounded),
    ],
  );
}

/// "Submit roll call?" with a summary the teacher can check at a glance. Returns true to submit.
Future<bool> confirmSubmit(
  BuildContext context, {
  required Roster roster,
  required StatusCounts counts,
  required List<RosterStudent> absent,
  required List<RosterStudent> late,
  required List<RosterStudent> halfDay,
  required bool resubmit,
}) async {
  final ok = await showAppSheet<bool>(
    context,
    builder: (ctx) {
      String names(List<RosterStudent> l) {
        final shown = l.take(10).map((s) => s.name).join(', ');
        return l.length > 10 ? '$shown and ${l.length - 10} more' : shown;
      }

      Widget group(String label, List<RosterStudent> l) => l.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: Gaps.sm),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$label (${l.length}): ',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(text: names(l)),
                  ],
                ),
                style: ctx.text.bodyMedium,
              ),
            );
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(resubmit ? 'Submit your changes?' : 'Submit this roll call?', style: ctx.text.titleLarge)),
            const SizedBox(height: 2),
            Text('${roster.title} · ${fmtDay(roster.date)}${roster.slotName != null ? ' · ${roster.slotName}' : ''}', style: ctx.text.bodySmall),
            const SizedBox(height: Gaps.md),
            CountChips(counts: counts, showHalfDay: !roster.isHalvesMode),
            const SizedBox(height: Gaps.md),
            group('Absent', absent),
            group('Late', late),
            if (!roster.isHalvesMode) group('Half day', halfDay),
            Text(
              [
                if (counts.absent > 0) 'Guardians of absent students are notified.',
                if (resubmit) 'This replaces the roll call you submitted earlier.' else 'You can still change it until the edit window closes.',
              ].join(' '),
              style: ctx.text.bodySmall?.copyWith(color: ctx.tokens.textSecondary),
            ),
            const SizedBox(height: Gaps.lg),
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(label: 'Back', onPressed: () => Navigator.pop(ctx, false)),
                ),
                const SizedBox(width: Gaps.md),
                Expanded(
                  child: PrimaryButton(label: 'Submit', onPressed: () => Navigator.pop(ctx, true)),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return ok ?? false;
}

/// The summary strip of a roll call: Present, Absent, Late and Other as figures that count up as the teacher marks, with a thin
/// progress bar ("27 of 28 marked") underneath. Each tile is keyed (`count-present` ...) and announced as "Present 27".
class RollCallSummary extends StatelessWidget {
  const RollCallSummary({super.key, required this.counts, required this.total, required this.marked, this.showProgress = true, this.showHalfDay = true});
  final StatusCounts counts;
  final int total;
  final int marked;
  final bool showProgress;

  /// False in halves mode, where there is no "Half day" status.
  final bool showHalfDay;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final halfDay = showHalfDay ? counts.halfDay : 0;
    final other = counts.leave + halfDay;
    final tiles = [
      _CountTile(key: const ValueKey('count-present'), label: 'Present', value: counts.present, color: t.success, icon: Icons.check_rounded),
      _CountTile(key: const ValueKey('count-absent'), label: 'Absent', value: counts.absent, color: t.danger, icon: Icons.close_rounded),
      _CountTile(key: const ValueKey('count-late'), label: 'Late', value: counts.late, color: t.warning, icon: Icons.schedule_rounded),
      _CountTile(key: const ValueKey('count-other'), label: 'Other', value: other, color: t.infoBlue, icon: Icons.event_busy_rounded),
    ];
    final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.4;
    final breakdown = [if (counts.leave > 0) '${counts.leave} on leave', if (halfDay > 0) '$halfDay half day'].join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (large)
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.sm,
            children: [for (final tile in tiles) SizedBox(width: (MediaQuery.sizeOf(context).width - Gaps.page * 2 - Gaps.sm) / 2, child: tile)],
          )
        else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, tile) in tiles.indexed) ...[if (i > 0) const SizedBox(width: Gaps.sm), Expanded(child: tile)],
              ],
            ),
          ),
        if (breakdown.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Gaps.xs),
            child: Text('Other: $breakdown', style: context.text.labelSmall?.copyWith(color: t.textSecondary)),
          ),
        if (showProgress && total > 0) ...[const SizedBox(height: Gaps.md), MeterBar(value: total == 0 ? 0 : marked / total, label: '$marked of $total marked', semanticLabel: 'Students marked')],
      ],
    );
  }
}

class _CountTile extends StatelessWidget {
  const _CountTile({super.key, required this.label, required this.value, required this.color, required this.icon});
  final String label;
  final int value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = Tint(color);
    return Semantics(
      container: true,
      label: '$label $value',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: reduceMotion(context) ? Duration.zero : Motion.fast,
        padding: const EdgeInsets.symmetric(horizontal: Gaps.sm + 2, vertical: Gaps.sm),
        decoration: BoxDecoration(color: value > 0 ? tint.soft(t) : t.subtle, borderRadius: BorderRadius.circular(Radii.md + 2)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: AnimatedCount(
                value: value,
                style: figureStyle(context, size: 22, color: value > 0 ? tint.strong(t) : t.textTertiary),
                duration: Motion.base,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelSmall?.copyWith(color: t.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Mark all present" as a pill at the start of the filter row: one tap for the common case (a class where nearly everyone is in).
class MarkAllPill extends StatelessWidget {
  const MarkAllPill({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressScale(
      onTap: onTap,
      scale: .95,
      haptic: true,
      semanticLabel: 'Mark all present',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Center(
          widthFactor: 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(color: t.brand.soft, borderRadius: BorderRadius.circular(Radii.pill)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.done_all_rounded, size: 18, color: t.brand.ink),
                const SizedBox(width: 6),
                Text(
                  'Mark all present',
                  maxLines: 1,
                  style: context.text.labelMedium?.copyWith(color: t.brand.ink, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
