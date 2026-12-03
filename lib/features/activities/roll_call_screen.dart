import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../workspace/workspace.dart';
import 'activity_logic.dart';
import 'activity_models.dart';
import 'activity_providers.dart';
import 'activity_repository.dart';
import 'activity_widgets.dart';

/// The roll call of one session, built like the class attendance: everybody starts as PRESENT, tap a name to mark that student absent, then
/// save once. It is information only: nobody is notified of an absence. Only the staff in charge can open it.
class RollCallScreen extends ConsumerStatefulWidget {
  const RollCallScreen({super.key, required this.activityId, required this.sessionId});
  final String activityId;
  final String sessionId;
  @override
  ConsumerState<RollCallScreen> createState() => _RollCallScreenState();
}

class _RollCallScreenState extends ConsumerState<RollCallScreen> {
  final Map<String, Attendance> _changes = {};
  bool _saving = false;
  String? _error;

  ({String activityId, String sessionId}) get _key => (activityId: widget.activityId, sessionId: widget.sessionId);

  void _toggle(RosterRow r) => setState(() {
    final now = effectiveMark(r, _changes);
    _changes[r.studentId] = now == Attendance.present ? Attendance.absent : Attendance.present;
  });

  Future<void> _save(Roster roster) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final body = attendanceBody(roster.students, _changes);
    final counts = rollCounts(roster.students, _changes);
    final ok = await runWrite(
      context,
      ref,
      () async => await ref.read(activitiesRepositoryProvider).saveAttendance(widget.activityId, widget.sessionId, body),
      onError: (e) => setState(() => _error = friendlyError(e)),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      refreshActivities(ref, activityId: widget.activityId);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Roll call saved: ${counts.present} present, ${counts.absent} absent.')));
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(rosterProvider(_key));
    return value.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('Roll call')),
        body: const SkeletonList(count: 6),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: const Text('Roll call')),
        body: ErrorState(error: e, onRetry: () => ref.invalidate(rosterProvider(_key))),
      ),
      data: (roster) {
        final s = roster.session.brief;
        final today = appNow();
        final allowed = canTakeAttendance(s, today);
        final counts = rollCounts(roster.students, _changes);
        final changed = rollHasChanges(roster, _changes);
        return PopScope(
          canPop: _changes.isEmpty || _saving,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            final leave = await confirmAction(context, title: 'Leave without saving?', message: 'The marks you made are not saved yet.', confirmLabel: 'Leave', destructive: true);
            if (leave && context.mounted) Navigator.of(context).pop();
          },
          child: Scaffold(
            appBar: AppBar(title: const Text('Roll call')),
            body: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(sessionLine(s), style: context.text.titleMedium),
                      if (s.topic != null && s.topic!.isNotEmpty) Text(s.topic!, style: context.text.bodySmall),
                      const SizedBox(height: Gaps.sm),
                      Row(
                        children: [
                          StatusChip('${counts.present} present', tone: StatusTone.success),
                          const SizedBox(width: Gaps.sm),
                          StatusChip('${counts.absent} absent', tone: counts.absent > 0 ? StatusTone.warning : StatusTone.neutral),
                          const Spacer(),
                          TextButton(
                            onPressed: allowed && counts.absent > 0
                                ? () => setState(() {
                                    for (final r in roster.students) {
                                      _changes[r.studentId] = Attendance.present;
                                    }
                                  })
                                : null,
                            child: const Text('Mark all present'),
                          ),
                        ],
                      ),
                      if (!allowed)
                        Padding(
                          padding: const EdgeInsets.only(top: Gaps.sm),
                          child: InfoBanner(tone: BannerTone.warning, message: s.cancelled ? 'This session was cancelled.' : 'The roll call opens on the day of the session.'),
                        ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: Gaps.sm),
                          child: InfoBanner(tone: BannerTone.danger, message: _error!),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: roster.students.isEmpty
                      ? const EmptyState(icon: Icons.groups_outlined, title: 'No members yet', message: 'Add students to the activity first.', compact: true)
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, 120),
                          itemCount: roster.students.length,
                          separatorBuilder: (_, _) => const SizedBox(height: Gaps.xs),
                          itemBuilder: (_, i) {
                            final r = roster.students[i];
                            final m = effectiveMark(r, _changes);
                            final absent = m == Attendance.absent;
                            return Semantics(
                              button: true,
                              label: '${r.studentName}, ${m.label}. Tap to change.',
                              excludeSemantics: true,
                              child: AppCard(
                                onTap: allowed && !_saving ? () => _toggle(r) : null,
                                tone: absent ? CardTone.tinted : CardTone.surface,
                                padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.sm),
                                child: Row(
                                  children: [
                                    UserAvatar(name: r.studentName, size: 36),
                                    const SizedBox(width: Gaps.md),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            r.studentName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                                          ),
                                          if ((r.className ?? '').isNotEmpty) Text(r.className!, style: context.text.labelSmall),
                                        ],
                                      ),
                                    ),
                                    StatusChip(m.label, tone: absent ? StatusTone.danger : StatusTone.success, icon: absent ? Icons.close_rounded : Icons.check_rounded),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
            bottomNavigationBar: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.sm),
                child: PrimaryButton(
                  label: roster.session.attendanceTaken && !changed ? 'Saved' : 'Save roll call',
                  loading: _saving,
                  icon: Icons.check_rounded,
                  onPressed: allowed && changed && roster.students.isNotEmpty ? () => _save(roster) : null,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
