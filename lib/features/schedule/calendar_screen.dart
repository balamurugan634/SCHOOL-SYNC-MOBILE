import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/schedule.dart';
import '../dashboard/dashboard_widgets.dart';
import '../learner/screen_frame.dart';
import '../learner/segmented.dart';
import 'schedule_providers.dart';
import 'timetable_view.dart';

enum _Mode { agenda, timetable }

/// Calendar (events, holidays, exam papers, homework due) and the weekly timetable.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key, this.embedded = false, this.initialTimetable = false, this.agendaOnly = false});
  final bool embedded;
  final bool initialTimetable;

  /// Staff: no Timetable switch (a teacher's week lives in the teacher timetable).
  final bool agendaOnly;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  late _Mode _mode = widget.initialTimetable && !widget.agendaOnly ? _Mode.timetable : _Mode.agenda;
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _day;
  CalendarKind? _kind;

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: _mode == _Mode.timetable ? 'Timetable' : 'Calendar',
      subtitle: widget.embedded ? 'Timetable, exams, holidays and events.' : null,
      embedded: widget.embedded,
      body: Column(
        children: [
          if (!widget.agendaOnly)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.sm),
              child: SegmentedTabs<_Mode>(
                options: _Mode.values,
                selected: _mode,
                onChanged: (m) => setState(() => _mode = m),
                labelOf: (m) => m == _Mode.agenda ? 'Calendar' : 'Timetable',
                iconOf: (m) => m == _Mode.agenda ? Icons.calendar_month_rounded : Icons.schedule_rounded,
              ),
            ),
          Expanded(
            child: FadeSwitcher(stateKey: _mode, child: _mode == _Mode.timetable ? const TimetableView() : _agenda(context)),
          ),
        ],
      ),
    );
  }

  Widget _agenda(BuildContext context) {
    final t = context.tokens;
    final v = ref.watch(calendarMonthProvider(_month));
    Future<void> refresh() async {
      ref.invalidate(calendarMonthProvider(_month));
      try {
        await ref.read(calendarMonthProvider(_month).future);
      } catch (_) {}
    }

    return AsyncBody<List<CalendarItem>>(
      value: v,
      onRetry: refresh,
      data: (all) {
        final items = all.where((c) => (_kind == null || c.kind == _kind) && (_day == null || c.occursOn(_day!))).toList();
        return RefreshScroll(
          onRefresh: refresh,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: () => setState(() {
                    _month = DateTime(_month.year, _month.month - 1);
                    _day = null;
                  }),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Center(child: Text(DateFormat('MMMM y').format(_month), style: context.text.titleLarge)),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: () => setState(() {
                    _month = DateTime(_month.year, _month.month + 1);
                    _day = null;
                  }),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            AppCard(
              padding: const EdgeInsets.all(Gaps.sm),
              child: _MonthGrid(month: _month, items: all, selected: _day, onSelect: (d) => setState(() => _day = sameDayN(_day, d) ? null : d)),
            ),
            const SizedBox(height: Gaps.md),
            FilterChips<CalendarKind?>(
              options: [
                null,
                CalendarKind.event,
                CalendarKind.holiday,
                if (all.any((c) => c.kind == CalendarKind.workingDay)) CalendarKind.workingDay,
                CalendarKind.exam,
                CalendarKind.homeworkDue,
                if (all.any((c) => c.kind == CalendarKind.birthday)) CalendarKind.birthday,
              ],
              selected: _kind,
              onSelected: (k) => setState(() => _kind = k),
              labelOf: (k) => k == null ? 'All' : (k == CalendarKind.homeworkDue ? 'Homework' : (k == CalendarKind.birthday ? 'Birthdays' : '${k.label}s')),
              padding: EdgeInsets.zero,
            ),
            GroupLabel(
              _day == null ? 'This month' : fmtDayLong(_day!),
              trailing: _day == null ? null : TextButton(onPressed: () => setState(() => _day = null), child: const Text('Show all')),
            ),
            FadeSwitcher(
              stateKey: '${_day?.toIso8601String()}|${_kind?.name}|${items.isEmpty}',
              animateSize: true,
              child: items.isEmpty
                  ? EmptyState(
                      illo: all.isEmpty ? Illo.emptyEvents : Illo.noResults,
                      title: all.isEmpty ? 'Nothing scheduled' : 'Nothing matches',
                      message: all.isEmpty ? 'No events, holidays or deadlines in ${DateFormat('MMMM').format(_month)}.' : 'Try another day or filter.',
                      compact: true,
                    )
                  : RowGroup(children: [for (final c in items) CalendarRow(c)]),
            ),
            if (_kind == null && _day == null)
              Padding(
                padding: const EdgeInsets.only(top: Gaps.md),
                child: Text('Dots show days with something on: ${_legend(t)}', style: context.text.bodySmall),
              ),
          ],
        );
      },
    );
  }

  static String _legend(SchoolSyncTheme t) => 'coral = exam, green = holiday, teal = event or homework.';

  bool sameDayN(DateTime? a, DateTime b) => a != null && sameDay(a, b);
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.month, required this.items, required this.selected, required this.onSelect});
  final DateTime month;
  final List<CalendarItem> items;
  final DateTime? selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final first = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday - 1; // Monday first
    final today = DateTime.now();
    final cells = <Widget>[
      for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
        Center(
          child: Text(d, style: context.text.labelSmall?.copyWith(color: t.textTertiary)),
        ),
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var day = 1; day <= daysInMonth; day++) _cell(context, DateTime(month.year, month.month, day), today),
    ];
    return GridView.count(crossAxisCount: 7, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: 1.05, children: cells);
  }

  Widget _cell(BuildContext context, DateTime d, DateTime today) {
    final t = context.tokens;
    final on = items.where((c) => c.occursOn(d)).toList();
    final isToday = sameDay(d, today);
    final sel = selected != null && sameDay(selected!, d);
    final dots = <Color>[
      if (on.any((c) => c.kind == CalendarKind.exam)) t.accentBright,
      if (on.any((c) => c.kind == CalendarKind.holiday)) t.successBright,
      if (on.any((c) => c.kind != CalendarKind.exam && c.kind != CalendarKind.holiday)) t.brand.bright,
    ];
    return Semantics(
      button: true,
      selected: sel,
      label: '${fmtDayLong(d)}${on.isEmpty ? '' : ', ${plural(on.length, 'item')}'}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(d),
        child: AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.standard,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: sel ? t.brand.solid : (isToday ? t.brand.soft : null),
            borderRadius: BorderRadius.circular(Radii.md),
            border: isToday && !sel ? Border.all(color: t.brand.solid) : null,
          ),
          // A calendar cell has a fixed shape: keep its digits readable but never let them outgrow it.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${d.day}',
                    style: context.text.bodyMedium?.copyWith(fontWeight: isToday || sel ? FontWeight.w600 : FontWeight.w400, color: sel ? t.brand.onSolid : null),
                  ),
                  const SizedBox(height: 3),
                  SizedBox(
                    height: 6,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final c in dots)
                          Container(
                            width: 5,
                            height: 5,
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            decoration: BoxDecoration(color: sel ? t.brand.onSolid : c, shape: BoxShape.circle),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
