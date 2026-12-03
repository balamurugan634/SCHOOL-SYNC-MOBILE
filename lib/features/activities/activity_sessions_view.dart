import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../workspace/workspace.dart';
import 'activity_logic.dart';
import 'activity_models.dart';
import 'activity_providers.dart';
import 'activity_repository.dart';
import 'activity_routes.dart';
import 'activity_widgets.dart';

/// The sessions of an activity. Staff in charge: schedule a session, open its roll call, cancel it. A member student: their own mark on each
/// session that was held.
class SessionsView extends ConsumerStatefulWidget {
  const SessionsView({super.key, required this.card, required this.canManage});
  final ActivityCard card;
  final bool canManage;
  @override
  ConsumerState<SessionsView> createState() => _SessionsViewState();
}

class _SessionsViewState extends ConsumerState<SessionsView> {
  String _when = 'all';

  Future<void> _new() async {
    final ok = await showAppSheet<bool>(context, builder: (_) => _NewSessionSheet(card: widget.card));
    if (ok == true) refreshActivities(ref, activityId: widget.card.id);
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final SessionsQuery q = (activityId: card.id, when: _when);
    final list = ref.watch(sessionsProvider(q));
    final readOnly = ref.watch(readOnlyProvider);
    final today = appNow();
    return Column(
      children: [
        FilterChips<String>(
          options: const ['all', 'upcoming', 'past'],
          selected: _when,
          onSelected: (w) => setState(() => _when = w),
          labelOf: (w) => switch (w) {
            'upcoming' => 'Coming up',
            'past' => 'Held',
            _ => 'All',
          },
        ),
        if (widget.canManage)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xs),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(onPressed: readOnly ? null : _new, icon: const Icon(Icons.add_rounded), label: const Text('Schedule a session')),
            ),
          ),
        Expanded(
          child: AsyncBody<CursorList<ActivitySession>>(
            value: list,
            onRetry: () => ref.invalidate(sessionsProvider(q)),
            isEmpty: (d) => d.items.isEmpty,
            empty: EmptyState(icon: Icons.event_outlined, title: 'No sessions yet', message: widget.canManage ? 'Schedule the first one, then take the roll call on the day.' : null, compact: true),
            data: (d) => RefreshScroll(
              onRefresh: () async {
                ref.invalidate(sessionsProvider(q));
                try {
                  await ref.read(sessionsProvider(q).future);
                } catch (_) {}
              },
              children: [
                for (final s in d.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.sm),
                    child: AppCard(
                      padding: const EdgeInsets.all(Gaps.md),
                      onTap: widget.canManage && !s.brief.cancelled ? () => context.push(ActivityRoutes.rollCall(card.id, s.id)) : null,
                      semanticLabel: sessionLine(s.brief),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ChipLine(
                            chip: _chip(s, today),
                            child: Text(sessionLine(s.brief), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                          ),
                          if (s.brief.topic != null && s.brief.topic!.isNotEmpty) Text(s.brief.topic!, style: context.text.bodySmall),
                          if (widget.canManage && s.attendanceTaken) Text('${s.presentCount} present, ${s.absentCount} absent', style: context.text.bodySmall),
                          if (widget.canManage && !s.attendanceTaken && !s.brief.cancelled && canTakeAttendance(s.brief, today))
                            Padding(
                              padding: const EdgeInsets.only(top: Gaps.sm),
                              child: SecondaryButton(label: 'Take the roll call', icon: Icons.fact_check_outlined, onPressed: () => context.push(ActivityRoutes.rollCall(card.id, s.id))),
                            ),
                        ],
                      ),
                    ),
                  ),
                CursorFooter(list: d, onMore: () => ref.read(sessionsProvider(q).notifier).loadMore()),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _chip(ActivitySession s, DateTime today) {
    if (s.brief.cancelled) return const StatusChip('Cancelled', tone: StatusTone.danger);
    if (!widget.canManage) {
      if (s.myMark != null) return StatusChip(s.myMark!.label, tone: s.myMark == Attendance.present ? StatusTone.success : StatusTone.warning);
      return StatusChip(canTakeAttendance(s.brief, today) ? 'Held' : 'Coming up', tone: StatusTone.neutral);
    }
    if (s.attendanceTaken) return const StatusChip('Roll call done', tone: StatusTone.success, icon: Icons.check_rounded);
    return StatusChip(canTakeAttendance(s.brief, today) ? 'Roll call due' : 'Coming up', tone: canTakeAttendance(s.brief, today) ? StatusTone.warning : StatusTone.neutral);
  }
}

class _NewSessionSheet extends ConsumerStatefulWidget {
  const _NewSessionSheet({required this.card});
  final ActivityCard card;
  @override
  ConsumerState<_NewSessionSheet> createState() => _NewSessionSheetState();
}

class _NewSessionSheetState extends ConsumerState<_NewSessionSheet> {
  DateTime? _date = appNow();
  TimeOfDay? _start;
  TimeOfDay? _end;
  final _topic = TextEditingController();
  final _venue = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _topic.dispose();
    _venue.dispose();
    super.dispose();
  }

  String? get _s => _start == null ? null : hhmm(_start!.hour, _start!.minute);
  String? get _e => _end == null ? null : hhmm(_end!.hour, _end!.minute);

  Future<void> _go() async {
    final problem = validateSession(date: _date, start: _s, end: _e);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await runWrite(
      context,
      ref,
      () async => await ref.read(activitiesRepositoryProvider).createSession(widget.card.id, date: _date!, startTime: _s, endTime: _e, topic: _topic.text, venue: _venue.text),
      success: 'Session scheduled.',
      onError: (e) => setState(() => _error = friendlyError(e)),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  Future<void> _pickTime(bool start) async {
    final t = await showTimePicker(context: context, initialTime: (start ? _start : _end) ?? const TimeOfDay(hour: 16, minute: 0));
    if (t != null) setState(() => start ? _start = t : _end = t);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: KeyboardInset.of(context)),
    child: SheetFrame(
      title: 'Schedule a session',
      subtitle: widget.card.name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: Gaps.sm),
          OutlinedButton.icon(
            onPressed: () async {
              final d = await pickDay(context, initial: _date, firstDate: DateTime(appNow().year - 1), lastDate: DateTime(appNow().year + 2));
              if (d != null) setState(() => _date = d);
            },
            icon: const Icon(Icons.event_outlined),
            label: Text(_date == null ? 'Pick the date' : fmtDayLong(_date!)),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          ),
          const SizedBox(height: Gaps.sm),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickTime(true),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                  child: Text(_start == null ? 'Starts' : _start!.format(context)),
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickTime(false),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                  child: Text(_end == null ? 'Ends' : _end!.format(context)),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gaps.md),
          TextField(
            controller: _topic,
            maxLength: 200,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Topic (optional)'),
          ),
          TextField(
            controller: _venue,
            maxLength: 120,
            decoration: InputDecoration(labelText: 'Where (optional)', hintText: widget.card.venue),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.sm),
              child: InfoBanner(tone: BannerTone.danger, message: _error!),
            ),
          const SizedBox(height: Gaps.lg),
          PrimaryButton(label: 'Schedule', loading: _busy, onPressed: _go),
        ],
      ),
    ),
  );
}
