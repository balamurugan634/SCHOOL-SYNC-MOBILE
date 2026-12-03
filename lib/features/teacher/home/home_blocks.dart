import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/design.dart';
import '../../../core/util/format.dart';
import '../../../data/models/announcements.dart';
import '../../../data/models/schedule.dart' show CalendarItem, CalendarKind;
import '../../../data/models/staff/comms.dart';
import '../../../data/models/staff/dashboards.dart';
import '../../../data/models/staff/roll_call.dart';
import '../../../data/models/staff/teaching.dart';
import '../../../router/routes.dart';
import '../../../router/routes_teacher.dart';
import '../../workspace/workspace.dart';

/// Section headers sit inside the home's page padding, so they only need vertical space.
const _headerPad = EdgeInsets.fromLTRB(0, Gaps.xl, 0, Gaps.sm);

bool _large(BuildContext context) => MediaQuery.textScalerOf(context).scale(14) > 14 * 1.5;

// ───────────────────────────── hero: what needs attention ─────────────────────────────

/// One thing waiting for the teacher: shown in the hero summary and used for its call to action.
class _Task {
  const _Task({required this.detail, required this.cta, required this.onTap});
  final String detail;
  final String cta;
  final VoidCallback onTap;
}

/// The one hero of the teacher home: "3 pending tasks" when something waits (attendance still to mark, homework to review, marks to
/// enter, student leave to decide), otherwise the class in progress, the next class, or a calm "all caught up".
class TeacherHero extends StatelessWidget {
  const TeacherHero({super.key, required this.d, required this.canAttendance, required this.canHomework, required this.canMarks});
  final TeacherDashboard d;
  final bool canAttendance;
  final bool canHomework;
  final bool canMarks;

  @override
  Widget build(BuildContext context) {
    final att = d.attendance;
    final unmarked = att.items.where((i) => !i.marked).toList();
    final tasks = <_Task>[
      if (canAttendance && att.isWorkingDay && att.pendingCount > 0)
        _Task(
          detail: '${plural(att.pendingCount, 'class', 'classes')} to mark',
          cta: 'Mark attendance',
          onTap: () => unmarked.length == 1 ? context.push(TeacherRoutes.rollCall(unmarked.first.sectionId, periodId: unmarked.first.periodId, half: unmarked.first.half)) : context.go(Routes.tab(2)),
        ),
      if (canHomework && d.toReviewCount > 0) _Task(detail: '${plural(d.toReviewCount, 'submission')} to review', cta: 'Review submissions', onTap: () => context.go(Routes.tab(3))),
      if (canMarks && d.marksPending > 0) _Task(detail: '${plural(d.marksPending, 'mark sheet')} to fill', cta: 'Enter marks', onTap: () => context.push(TeacherRoutes.marks)),
      if (d.pendingLeaveCount > 0) _Task(detail: '${plural(d.pendingLeaveCount, 'leave request')} to decide', cta: 'Decide on leave', onTap: () => context.push(TeacherRoutes.studentLeave)),
    ];
    if (tasks.isNotEmpty) {
      return HeroCard(
        eyebrow: 'Needs your attention',
        title: plural(tasks.length, 'pending task'),
        subtitle: [...tasks.take(2).map((t) => t.detail), if (tasks.length > 2) '+${tasks.length - 2} more'].join('  ·  '),
        ctaLabel: tasks.first.cta,
        onCta: tasks.first.onTap,
        trailing: const HeroGlyph(icon: Icons.checklist_rounded),
        playOnceKey: 'teacher-home-hero',
      );
    }
    final day = d.timetable;
    final now = day.current;
    final p = now ?? day.next;
    if (p != null && !p.isBreak && !p.isFree) {
      final title = [p.subjectName ?? p.periodName, if (p.sectionName != null) p.sectionName!].join(' · ');
      final sectionId = p.sectionId;
      return HeroCard(
        eyebrow: now != null ? 'Happening now' : 'Up next',
        title: title,
        subtitle: [formatTimeRange(p.startTime, p.endTime), if (p.room != null) 'Room ${p.room}'].join('  ·  '),
        ctaLabel: sectionId == null ? null : 'Open class',
        onCta: sectionId == null ? null : () => context.push(TeacherRoutes.section(sectionId)),
        trailing: const HeroGlyph(icon: Icons.menu_book_rounded),
        playOnceKey: 'teacher-home-hero',
      );
    }
    return const HeroCard(
      tone: HeroTone.soft,
      eyebrow: 'All caught up',
      title: 'Nothing needs you right now',
      subtitle: 'Attendance, homework and marks are up to date.',
      trailing: HeroGlyph(icon: Icons.task_alt_rounded, tone: HeroTone.soft),
      playOnceKey: 'teacher-home-hero',
    );
  }
}

// ───────────────────────────── quick actions ─────────────────────────────

/// Shortcuts to the screens a teacher opens most. Each is shown only when the role may use it; counts come from the dashboard.
class TeacherQuickActions extends StatelessWidget {
  const TeacherQuickActions({super.key, required this.d, required this.canAttendance, required this.canHomework, required this.canHomeworkCreate, required this.canMarks});
  final TeacherDashboard d;
  final bool canAttendance;
  final bool canHomework;
  final bool canHomeworkCreate;
  final bool canMarks;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final actions = [
      if (canAttendance)
        QuickAction(
          icon: Icons.fact_check_rounded,
          label: 'Mark attendance',
          color: t.chart[0],
          badge: d.attendance.isWorkingDay ? d.attendance.pendingCount : 0,
          onTap: () => context.go(Routes.tab(2)),
        ),
      if (canHomeworkCreate) QuickAction(icon: Icons.edit_note_rounded, label: 'Create homework', color: t.chart[1], onTap: () => context.push(TeacherRoutes.homeworkNew)),
      if (canHomework) QuickAction(icon: Icons.rate_review_rounded, label: 'Review submissions', color: t.chart[2], badge: d.toReviewCount, onTap: () => context.go(Routes.tab(3))),
      if (canMarks) QuickAction(icon: Icons.grading_rounded, label: 'Enter marks', color: t.chart[3], badge: d.marksPending, onTap: () => context.push(TeacherRoutes.marks)),
      QuickAction(icon: Icons.calendar_view_week_rounded, label: 'Timetable', color: t.chart[4], onTap: () => context.push(TeacherRoutes.timetable)),
      QuickAction(icon: Icons.event_busy_rounded, label: 'Student leave', color: t.chart[5], badge: d.pendingLeaveCount, onTap: () => context.push(TeacherRoutes.studentLeave)),
    ];
    return QuickActionsGrid(actions: actions);
  }
}

// ───────────────────────────── attendance to mark ─────────────────────────────

/// Sections still to be marked today, one tap from the roll call.
class AttendanceDueCard extends StatelessWidget {
  const AttendanceDueCard({super.key, required this.attendance});
  final AttendanceToday attendance;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = [...attendance.items]..sort((a, b) => a.marked == b.marked ? 0 : (a.marked ? 1 : -1));
    final pending = attendance.pendingCount;
    final hasRows = attendance.isWorkingDay && items.isNotEmpty;
    final Widget body;
    if (!attendance.isWorkingDay) {
      body = QuietCard(
        attendance.holiday == null ? 'No school today. Attendance is not taken.' : 'Holiday: ${attendance.holiday}. Attendance is not taken.',
        icon: Icons.beach_access_outlined,
        color: t.chart[3],
      );
    } else if (items.isEmpty) {
      body = const QuietCard('You do not take attendance for any class today.', icon: Icons.fact_check_outlined);
    } else {
      body = TileStack(
        children: [for (final it in items) _AttendanceRow(item: it, date: attendance.date)],
      );
    }
    final chip = !hasRows
        ? null
        : (pending > 0
              ? StatusChip('$pending to mark', tone: StatusTone.warning, icon: Icons.pending_actions_rounded)
              : const StatusChip('All marked', tone: StatusTone.success, icon: Icons.check_rounded));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeadRow(title: 'Attendance', chip: chip, action: 'All', onAction: () => context.go(Routes.tab(2))),
        body,
      ],
    );
  }
}

class _AttendanceRow extends StatelessWidget {
  const _AttendanceRow({required this.item, required this.date});
  final AttendanceTodayItem item;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = item.counts;
    final detail = [
      if (item.periodLabel != null) item.periodLabel!,
      if (item.subjectName != null) item.subjectName!,
      if (item.marked && c != null) '${c.present + c.late + c.halfDay} here, ${c.absent} absent' else plural(item.strength, 'student'),
    ].join('  ·  ');
    return AppListTile(
      icon: item.marked ? Icons.check_circle_rounded : Icons.fact_check_outlined,
      color: item.marked ? t.success : null,
      title: item.title,
      subtitle: detail,
      semanticLabel: '${item.title}. ${item.marked ? 'Marked' : 'Not marked yet. Open the roll call'}. $detail',
      onTap: () => context.push(TeacherRoutes.rollCall(item.sectionId, periodId: item.periodId, half: item.half)),
      trailing: item.marked ? const StatusChip('Marked', tone: StatusTone.success, icon: Icons.check_rounded) : const _RollCallPill(),
    );
  }
}

class _RollCallPill extends StatelessWidget {
  const _RollCallPill();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      constraints: const BoxConstraints(minHeight: 36),
      padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
      decoration: BoxDecoration(color: t.brand.soft, borderRadius: BorderRadius.circular(Radii.pill)),
      alignment: Alignment.center,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.fact_check_outlined, size: 16, color: t.brand.ink),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Roll call',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelMedium?.copyWith(color: t.brand.ink, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────────── today's classes ─────────────────────────────

/// Today's lessons as cards. The class in progress carries a live dot and a brand wash; finished ones fade back.
class TodayTimetableCard extends StatelessWidget {
  const TodayTimetableCard({super.key, required this.day});
  final TeacherDay day;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final Widget body;
    if (!day.isWorkingDay) {
      body = QuietCard('No school today.', icon: Icons.beach_access_outlined, color: t.chart[3]);
    } else if (day.entries.isEmpty) {
      body = const QuietCard('You have no lessons today.', icon: Icons.event_available_outlined);
    } else {
      body = TileStack(
        children: [for (final e in day.entries) _PeriodRow(period: e, isNext: day.next != null && e.periodId == day.next!.periodId && !e.isBreak)],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: 'Today\'s classes', padding: _headerPad, action: 'Week', onAction: () => context.push(TeacherRoutes.timetable)),
        body,
      ],
    );
  }
}

class _PeriodRow extends StatelessWidget {
  const _PeriodRow({required this.period, required this.isNext});
  final TeacherPeriod period;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = period;
    final past = p.state == 'past';
    if (p.isBreak) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.free_breakfast_outlined, size: 16, color: t.textTertiary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '${p.periodName}  ·  ${formatClock(p.startTime)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelMedium?.copyWith(color: t.textTertiary),
              ),
            ),
          ],
        ),
      );
    }
    final title = [p.subjectName ?? p.periodName, if (p.sectionName != null) p.sectionName!].join(' · ');
    final note = p.isFree
        ? 'Free: ${p.substituteTeacherName ?? 'another teacher'} is covering your class'
        : p.isCovering
        ? 'You are covering this lesson'
        : [if (p.room != null) 'Room ${p.room}', if (p.substituted && p.substituteTeacherName != null) 'Cover: ${p.substituteTeacherName}'].join('  ·  ');
    final tappable = !p.isFree && p.sectionId != null;
    final large = _large(context);
    final Widget? trailing = p.isCurrent
        ? const NowPill()
        : isNext
        ? const StatusChip('Next', icon: Icons.schedule_rounded)
        : p.isFree
        ? const StatusChip('Free', tone: StatusTone.info, icon: Icons.free_breakfast_outlined)
        : null;
    final tile = AppListTile(
      leading: large ? null : _TimeBlock(start: p.startTime, end: p.endTime, current: p.isCurrent),
      title: title,
      subtitle: [if (large) formatTimeRange(p.startTime, p.endTime), if (note.isNotEmpty) note].join('\n'),
      selected: p.isCurrent,
      trailing: trailing,
      semanticLabel: tappable ? '$title, ${formatTimeRange(p.startTime, p.endTime)}. Open class' : null,
      onTap: tappable ? () => context.push(TeacherRoutes.section(p.sectionId!)) : null,
    );
    return past ? Opacity(opacity: .66, child: tile) : tile;
  }
}

class _TimeBlock extends StatelessWidget {
  const _TimeBlock({required this.start, required this.end, required this.current});
  final String start;
  final String end;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final style = context.text.labelMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return SizedBox(
      width: 62,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              formatClock(start),
              style: style?.copyWith(color: current ? t.brand.ink : t.text, fontWeight: FontWeight.w700),
            ),
            Text(formatClock(end), style: style?.copyWith(color: t.textTertiary)),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────────── to do ─────────────────────────────

class TodoCard extends StatelessWidget {
  const TodoCard({super.key, required this.d, required this.canMarks, required this.canHomework});
  final TeacherDashboard d;
  final bool canMarks;
  final bool canHomework;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final rows = <Widget>[
      if (canHomework && d.toReviewCount > 0)
        AppListTile(
          icon: Icons.rate_review_rounded,
          color: t.chart[2],
          title: 'Homework to review',
          subtitle: '${plural(d.toReviewCount, 'submission')} waiting',
          badge: d.toReviewCount,
          onTap: () => context.go(Routes.tab(3)),
        ),
      if (canMarks && d.marksPending > 0)
        AppListTile(
          icon: Icons.grading_rounded,
          color: t.chart[3],
          title: 'Marks to enter',
          subtitle: d.marksReturned > 0 ? '${d.marksPending} ${d.marksPending == 1 ? 'sheet' : 'sheets'}, ${d.marksReturned} returned with a note' : plural(d.marksPending, 'sheet'),
          badge: d.marksPending,
          onTap: () => context.push(TeacherRoutes.marks),
        ),
      if (d.pendingLeaveCount > 0)
        AppListTile(
          icon: Icons.event_busy_rounded,
          color: t.chart[5],
          title: 'Student leave to decide',
          subtitle: 'For the classes you lead',
          badge: d.pendingLeaveCount,
          onTap: () => context.push(TeacherRoutes.studentLeave),
        ),
      if (canMarks)
        for (final m in d.marks.take(3)) _MarksItemRow(m),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'To do', padding: _headerPad),
        rows.isEmpty ? const QuietCard('Nothing waiting for you. Nice.', icon: Icons.task_alt_rounded) : TileStack(children: rows),
      ],
    );
  }
}

class _MarksItemRow extends StatelessWidget {
  const _MarksItemRow(this.m);
  final MarksTodo m;

  @override
  Widget build(BuildContext context) => AppListTile(
    icon: Icons.edit_note_rounded,
    color: context.tokens.chart[3],
    title: '${m.subject} · ${m.sectionName}',
    subtitle: m.examName,
    onTap: () => context.push(TeacherRoutes.marksSheet(m.sheetId)),
    trailing: m.returned ? const StatusChip('Returned', tone: StatusTone.warning, icon: Icons.undo_rounded) : const StatusChip('Draft', icon: Icons.edit_outlined),
  );
}

// ───────────────────────────── homework due soon ─────────────────────────────

class DueSoonCard extends StatelessWidget {
  const DueSoonCard({super.key, required this.items});
  final List<HomeworkEntry> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(title: 'Homework due soon', padding: _headerPad, action: 'All', onAction: () => context.go(Routes.tab(3))),
      if (items.isEmpty)
        const QuietCard('Nothing of yours is due in the next three days.', icon: Icons.assignment_turned_in_outlined)
      else
        TileStack(
          children: [
            for (final h in items.take(3))
              AppListTile(
                icon: Icons.assignment_rounded,
                color: context.tokens.chart[1],
                title: h.title,
                subtitle: '${h.sectionTitle} · ${h.subjectName} · ${dueLabel(h.dueAt)}${h.stats == null ? '' : ' · ${h.stats!.handedIn} of ${h.stats!.totalStudents} handed in'}',
                onTap: () => context.push(TeacherRoutes.homework(h.id)),
                trailing: h.stats != null && h.stats!.toReview > 0 ? StatusChip('${h.stats!.toReview} to review', tone: StatusTone.brand) : null,
              ),
          ],
        ),
    ],
  );
}

// ───────────────────────────── meetings ─────────────────────────────

class MeetingsCard extends StatelessWidget {
  const MeetingsCard({super.key, required this.meetings});
  final List<StaffMeeting> meetings;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(title: 'Meetings', padding: _headerPad, action: 'All', onAction: () => context.push(TeacherRoutes.meetings)),
      if (meetings.isEmpty)
        const QuietCard('No meetings coming up.', icon: Icons.handshake_outlined)
      else
        TileStack(
          children: [
            for (final m in meetings.take(3))
              AppListTile(
                icon: Icons.handshake_rounded,
                color: context.tokens.chart[4],
                title: m.studentName,
                subtitle: [if (m.when != null) fmtDateTime(m.when!), m.modeLabel, m.topic].join('  ·  '),
                onTap: () => context.push(TeacherRoutes.meetings),
                trailing: m.status == 'requested'
                    ? const StatusChip('Needs a reply', tone: StatusTone.warning, icon: Icons.reply_rounded)
                    : const StatusChip('Confirmed', tone: StatusTone.success, icon: Icons.check_rounded),
              ),
          ],
        ),
    ],
  );
}

// ───────────────────────────── announcements and calendar ─────────────────────────────

class TeacherAnnouncementsCard extends StatelessWidget {
  const TeacherAnnouncementsCard({super.key, required this.block});
  final AnnouncementsBlock block;

  @override
  Widget build(BuildContext context) {
    final items = block.latest.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeadRow(
          title: 'Announcements',
          chip: block.unreadCount > 0 ? StatusChip('${block.unreadCount} unread', tone: StatusTone.brand) : null,
          action: 'All',
          onAction: () => context.push(TeacherRoutes.announcements),
        ),
        if (items.isEmpty)
          const QuietCard('No announcements yet.', icon: Icons.campaign_outlined)
        else
          TileStack(
            children: [
              for (final Announcement a in items)
                AppListTile(
                  icon: a.urgent ? Icons.priority_high_rounded : Icons.campaign_rounded,
                  color: a.urgent ? context.tokens.danger : context.tokens.chart[0],
                  title: a.title,
                  subtitle: [if (a.publishAt != null) fmtShort(a.publishAt!), ?a.authorName].join('  ·  '),
                  onTap: () => context.push(TeacherRoutes.announcements),
                  trailing: a.urgent ? const StatusChip('Urgent', tone: StatusTone.danger, icon: Icons.priority_high_rounded) : (!a.read ? const StatusChip('New', tone: StatusTone.brand) : null),
                ),
            ],
          ),
      ],
    );
  }
}

class ComingUpCard extends StatelessWidget {
  const ComingUpCard({super.key, required this.items});
  final List<CalendarItem> items;

  @override
  Widget build(BuildContext context) {
    // Own homework deadlines are already shown above; keep events, holidays and exams.
    final rows = items.where((c) => c.kind != CalendarKind.homeworkDue).take(4).toList();
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Coming up', padding: _headerPad),
        TileStack(
          children: [
            for (final c in rows)
              AppListTile(
                icon: Icons.event_rounded,
                color: context.tokens.chart[2],
                title: c.title,
                subtitle: [relativeDay(c.date), if (c.startTime != null) formatClock(c.startTime), if (c.location != null) c.location!].join('  ·  '),
                chevron: false,
                trailing: StatusChip(c.kind.label),
              ),
          ],
        ),
      ],
    );
  }
}
