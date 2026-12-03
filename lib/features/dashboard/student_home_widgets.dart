import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/attendance.dart';
import '../../data/models/learner_dashboard.dart';
import '../../data/models/schedule.dart';
import '../../router/routes_shared.dart';
import '../learner/subject_style.dart';
import 'dashboard_widgets.dart' show HomeworkTile;

export '../../core/design/quick_actions.dart' show QuickAction, QuickActionsGrid;

// The student home, built from a few soft, tappable blocks:
//   UpNextCard (a HeroCard: what is on now, or the next lesson / exam) · QuickActionsGrid (what a student does)
//   StatsRow (attendance ring, homework, tasks) · TodayStrip (the day as a swipeable row of lesson cards) · ExamStrip
//   DueSoonCard · LatestNoticeCard.
// Colour comes from the theme's own palette (brand, accent and the chart hues) as a soft tint behind a strong icon, so it
// stays in step with light and dark mode. Motion is short and is skipped when the system asks for none.

int _minutes(String? hhmm) {
  final p = (hhmm ?? '').split(':');
  if (p.length < 2) return 0;
  return (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
}

/// The running period / the next one: the API's own fields, or else the per-entry state of today's feed.
TimetableEntry? _currentOf(TimetableDay d) => d.current ?? d.entries.where((e) => e.state == 'current').firstOrNull;
TimetableEntry? _nextOf(TimetableDay d) => d.next ?? d.entries.where((e) => e.state == 'upcoming' && !e.isBreak).firstOrNull;

String _homeworkTasks(int n) => n == 1 ? '1 homework task' : '$n homework tasks';

// ── what is happening now ──────────────────────────────────────────────────────────────────────

/// The hero of the home: the lesson in progress (with a live dot and a progress bar), the next lesson, or, when there is no
/// lesson to show, the next exam; otherwise a friendly "day off" / "all done" note. Tapping opens the timetable (the exam: the exams).
/// [who] ("Aarav") turns the wording into a parent's: "Aarav is in class".
class UpNextCard extends StatelessWidget {
  const UpNextCard({super.key, required this.day, required this.pendingHomework, this.exams = const [], this.who, this.playOnceKey = 'student-home-hero'});

  final TimetableDay? day;
  final int pendingHomework;
  final List<DashboardExam> exams;
  final String? who;
  final String? playOnceKey;

  /// True when the hero is about the next exam (no lesson is on or next), so the home need not repeat it further down.
  static bool showsExam(TimetableDay? d, List<DashboardExam> exams) {
    if (exams.isEmpty) return false;
    final working = d != null && d.isWorkingDay && d.entries.isNotEmpty;
    return !(working && (_currentOf(d) != null || _nextOf(d) != null));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final d = day;
    final now = appNow();
    final nowMin = now.hour * 60 + now.minute;
    final current = d == null ? null : _currentOf(d);
    final next = d == null ? null : _nextOf(d);
    final working = d != null && d.isWorkingDay && d.entries.isNotEmpty;

    late final String eyebrow;
    late final String title;
    late final String sub;
    late final IconData icon;
    var tone = HeroTone.brand;
    var route = SharedRoutes.timetable;
    String? cta;
    double? progress;
    var live = false;

    if (working && current != null) {
      live = true;
      eyebrow = who == null ? 'Happening now' : '$who is in class';
      title = current.subjectName ?? current.periodName;
      sub = [formatTimeRange(current.startTime, current.endTime), if (current.room != null) 'Room ${current.room}', if (current.teacherName != null) current.teacherName!].join('  ·  ');
      icon = current.isBreak ? Icons.free_breakfast_rounded : subjectIcon(current.subjectName);
      final s = _minutes(current.startTime), e = _minutes(current.endTime);
      progress = e > s ? ((nowMin - s) / (e - s)).clamp(0.0, 1.0) : null;
    } else if (working && next != null) {
      eyebrow = 'Up next';
      title = next.subjectName ?? next.periodName;
      final mins = _minutes(next.startTime) - nowMin;
      final when = mins > 0 && mins < 180 ? 'Starts in ${mins >= 60 ? '${mins ~/ 60} h ${mins % 60} min' : '$mins min'}' : 'At ${formatClock(next.startTime)}';
      sub = [when, if (next.room != null) 'Room ${next.room}'].join('  ·  ');
      icon = next.isBreak ? Icons.free_breakfast_rounded : subjectIcon(next.subjectName);
    } else if (exams.isNotEmpty) {
      final e = exams.first;
      tone = HeroTone.accent;
      route = SharedRoutes.exams;
      cta = 'View exams';
      eyebrow = 'Next exam';
      title = e.subject;
      sub = [e.examName, if (e.date != null) relativeDay(e.date!), if (e.startTime != null) formatClock(e.startTime), if (e.room != null) e.room!].join('  ·  ');
      icon = Icons.quiz_rounded;
    } else if (!working) {
      tone = HeroTone.soft;
      final off = d != null && !d.isWorkingDay;
      eyebrow = off ? 'No school today' : 'Today';
      title = off ? 'Enjoy the day off' : 'No classes today';
      sub = pendingHomework > 0 ? '${_homeworkTasks(pendingHomework)} still to do' : 'Nothing is due. You are all caught up.';
      icon = Icons.wb_sunny_rounded;
    } else {
      tone = HeroTone.soft;
      eyebrow = 'All done';
      title = 'That is all for today';
      sub = pendingHomework > 0 ? '${_homeworkTasks(pendingHomework)} to do this evening' : 'No homework due. Well done!';
      icon = Icons.celebration_rounded;
    }

    final brand = tone == HeroTone.brand;
    final on = brand ? t.brand.onSolid : t.text;
    final Widget tile = Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(color: brand ? on.withValues(alpha: .16) : Tint(tone == HeroTone.accent ? t.accent : t.brand.solid).soft(t), borderRadius: BorderRadius.circular(22)),
      child: Icon(icon, size: 34, color: brand ? on : (tone == HeroTone.accent ? Tint(t.accent).strong(t) : t.brand.ink)),
    );

    return HeroCard(
      eyebrow: eyebrow,
      title: title,
      subtitle: sub,
      tone: tone,
      trailing: tile,
      ctaLabel: cta,
      onTap: () => context.push(route),
      playOnceKey: playOnceKey,
      bottom: live ? _LiveBar(progress: progress, color: on) : null,
    );
  }
}

class _LiveBar extends StatelessWidget {
  const _LiveBar({required this.progress, required this.color});
  final double? progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            PulseDot(color: color, size: 8, semanticLabel: 'Live'),
            const SizedBox(width: 10),
            Text(
              'In progress',
              style: context.text.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        if (progress != null) ...[
          const SizedBox(height: Gaps.sm),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progress),
            duration: still ? Duration.zero : const Duration(milliseconds: 900),
            curve: Motion.emphasized,
            builder: (_, v, _) => ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: v, minHeight: 6, backgroundColor: color.withValues(alpha: .24), color: color),
            ),
          ),
        ],
      ],
    );
  }
}

// ── quick actions ──────────────────────────────────────────────────────────────────────────────
// QuickAction / QuickActionsGrid live in the design system now (lib/core/design/quick_actions.dart) and are re-exported here.

/// The rest of the destinations, in a sheet, so the home itself stays short.
Future<void> showMoreActions(BuildContext context, List<QuickAction> actions) => showAppSheet<void>(
  context,
  builder: (sheet) => SheetFrame(
    title: 'More',
    child: QuickActionsGrid(
      animate: false,
      actions: [
        for (final a in actions)
          QuickAction(
            icon: a.icon,
            label: a.label,
            color: a.color,
            badge: a.badge,
            onTap: () {
              Navigator.of(sheet).pop();
              a.onTap();
            },
          ),
      ],
    ),
  ),
);

// ── three numbers ──────────────────────────────────────────────────────────────────────────────

/// Attendance (an animated ring), homework to do and open tasks, as three soft tiles that count up on first show.
class StatsRow extends StatelessWidget {
  const StatsRow({super.key, required this.attendance, required this.today, required this.homework, required this.tasks, required this.overdueTasks});
  final AttendanceSummary? attendance;
  final AttendanceStatus? today;
  final HomeworkSnapshot homework;
  final int tasks;
  final int overdueTasks;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return StatRow(
      children: [
        AttendanceRingTile(summary: attendance, today: today, onTap: () => context.push(SharedRoutes.attendance)),
        StatTile(
          label: 'Homework',
          numeric: homework.pendingCount,
          icon: Icons.edit_note_rounded,
          color: t.chart[2],
          caption: homework.overdueCount > 0 ? '${homework.overdueCount} overdue' : 'To do · on track',
          captionColor: homework.overdueCount > 0 ? t.danger : null,
          onTap: () => context.push(SharedRoutes.homework),
        ),
        StatTile(
          label: 'My tasks',
          numeric: tasks,
          icon: Icons.checklist_rounded,
          color: t.chart[4],
          caption: overdueTasks > 0 ? '$overdueTasks overdue' : 'Open',
          captionColor: overdueTasks > 0 ? t.danger : null,
          onTap: () => context.go('/tab/1'),
        ),
      ],
    );
  }
}

/// A stat tile whose figure is a ring: the attendance percentage sweeps in and its number counts up.
class AttendanceRingTile extends StatelessWidget {
  const AttendanceRingTile({super.key, required this.summary, required this.today, this.onTap, this.label = 'Attendance'});
  final AttendanceSummary? summary;
  final AttendanceStatus? today;
  final VoidCallback? onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final pct = summary?.totals.percentage;
    final short = summary?.isShort ?? false;
    final hue = Tint(short ? t.warning : t.chart[5]);
    final ring = short ? t.warningBright : t.successBright;
    return AppCard(
      onTap: onTap,
      semanticLabel: '$label ${pct == null ? 'not available' : '${pct.round()} percent'}${today == null ? '' : ', ${today!.label} today'}',
      padding: const EdgeInsets.all(Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedRing(
            value: pct == null ? 0 : (pct / 100).clamp(0.0, 1.0),
            size: 56,
            strokeWidth: 6,
            color: ring,
            trackColor: hue.track(t),
            semanticLabel: pct == null ? 'No attendance yet' : '${pct.round()} percent',
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: FittedBox(fit: BoxFit.scaleDown, child: pct == null ? Text('-', style: figureStyle(context, size: 15)) : AnimatedCount(value: pct.round(), suffix: '%', style: figureStyle(context, size: 15))),
            ),
          ),
          const SizedBox(height: Gaps.sm),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(label, maxLines: 1, style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
          ),
          const SizedBox(height: 2),
          Text(
            today == null ? 'Not marked yet' : '${today!.label} today',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.labelSmall?.copyWith(color: t.textTertiary),
          ),
        ],
      ),
    );
  }
}

// ── the day as a row ───────────────────────────────────────────────────────────────────────────

/// "Today's schedule": a swipeable row of lesson cards (time, subject, room, a soft accent on the left, a live dot on the one in
/// progress), scrolled to the lesson that is on now or next.
class TodayStrip extends StatefulWidget {
  const TodayStrip({super.key, required this.day, this.title = 'Today’s schedule'});
  final TimetableDay? day;
  final String title;

  @override
  State<TodayStrip> createState() => _TodayStripState();
}

class _TodayStripState extends State<TodayStrip> {
  static const _lesson = 168.0, _brk = 96.0, _gap = 10.0;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusNow());
  }

  void _focusNow() {
    final d = widget.day;
    if (d == null || !_scroll.hasClients) return;
    var offset = 0.0;
    for (final e in d.entries) {
      if (e.state == 'current' || (_currentOf(d) == null && _nextOf(d) != null && e.ordinal == _nextOf(d)!.ordinal)) break;
      offset += (e.isBreak ? _brk : _lesson) + _gap;
    }
    _scroll.jumpTo(offset.clamp(0.0, _scroll.position.maxScrollExtent));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.day;
    if (d == null || !d.isWorkingDay || d.entries.isEmpty) return const SizedBox.shrink();
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.7).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: widget.title,
          action: 'View all',
          onAction: () => context.push(SharedRoutes.timetable),
          padding: const EdgeInsets.only(bottom: Gaps.xs),
        ),
        SizedBox(
          height: 104 * scale, // grows with the system text size
          child: ListView.separated(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none, // let the row run to the screen edge instead of stopping at the page margin
            physics: const BouncingScrollPhysics(),
            itemCount: d.entries.length,
            separatorBuilder: (_, _) => const SizedBox(width: _gap),
            itemBuilder: (_, i) => _LessonCard(entry: d.entries[i], isNext: _currentOf(d) == null && _nextOf(d) != null && d.entries[i].ordinal == _nextOf(d)!.ordinal),
          ),
        ),
      ],
    );
  }
}

class _LessonCard extends StatelessWidget {
  const _LessonCard({required this.entry, required this.isNext});
  final TimetableEntry entry;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final e = entry;
    final current = e.state == 'current';
    final past = e.state == 'past';

    if (e.isBreak) {
      final lunch = e.periodName.toLowerCase().contains('lunch');
      return Container(
        width: _TodayStripState._brk,
        padding: const EdgeInsets.all(Gaps.md),
        decoration: BoxDecoration(color: t.subtle, borderRadius: BorderRadius.circular(Radii.lg)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              formatClock(e.startTime),
              style: context.text.labelSmall?.copyWith(color: t.textSecondary, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Icon(lunch ? Icons.restaurant_rounded : Icons.free_breakfast_rounded, size: 20, color: t.textTertiary),
            Text(
              e.periodName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelMedium?.copyWith(color: t.textSecondary),
            ),
          ],
        ),
      );
    }

    final hue = subjectHue(t, e.subjectName ?? e.periodName);
    final accent = current ? t.brand.solid : Tint(hue).strong(t);
    final bg = current ? t.brand.soft : t.surface;
    final border = current ? t.brand.solid.withValues(alpha: .45) : (isNext ? t.brand.solid.withValues(alpha: .3) : t.border);
    final title = e.subjectName ?? e.periodName;
    final place = e.room == null ? (e.teacherName ?? '') : 'Room ${e.room}';
    return Semantics(
      container: true,
      label: '${current ? 'Now: ' : (isNext ? 'Next: ' : '')}$title, ${formatTimeRange(e.startTime, e.endTime)}${place.isEmpty ? '' : ', $place'}',
      child: Opacity(
        opacity: past ? .62 : 1,
        child: PressScale(
          onTap: () => context.push(SharedRoutes.timetable),
          scale: .97,
          child: Container(
            width: _TodayStripState._lesson,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(Radii.lg),
              border: Border.all(color: border),
              boxShadow: current ? const [] : t.shadowCard,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.lg - 1),
              child: Row(
                children: [
                  Container(width: 4, color: accent.withValues(alpha: current ? 1 : .55)),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.md, Gaps.md, Gaps.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  formatClock(e.startTime),
                                  maxLines: 1,
                                  style: context.text.labelMedium?.copyWith(
                                    color: current ? t.brand.ink : t.textSecondary,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: 18,
                                child: current
                                    ? Center(
                                        child: PulseDot(color: t.accent, size: 8, semanticLabel: 'In progress'),
                                      )
                                    : Icon(past ? Icons.check_circle_rounded : subjectIcon(e.subjectName), size: 16, color: past ? t.success : Tint(hue).strong(t)),
                              ),
                            ],
                          ),
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.titleSmall?.copyWith(color: t.text, fontWeight: FontWeight.w600, height: 1.15),
                          ),
                          Text(
                            place,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.labelSmall?.copyWith(color: t.textSecondary),
                          ),
                        ],
                      ),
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

// ── one reminder, one due list, one notice ─────────────────────────────────────────────────────

/// The next exam as a soft tile (shown when the hero is about a lesson).
class ExamStrip extends StatelessWidget {
  const ExamStrip({super.key, required this.exams});
  final List<DashboardExam> exams;

  @override
  Widget build(BuildContext context) {
    if (exams.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final e = exams.first;
    final when = [if (e.date != null) relativeDay(e.date!), if (e.startTime != null) formatClock(e.startTime), if (e.room != null) e.room!].join('  ·  ');
    return AppListTile(icon: Icons.quiz_rounded, color: t.chart[3], title: 'Next exam · ${e.subject}', subtitle: when, onTap: () => context.push(SharedRoutes.exams));
  }
}

/// "Due soon": the next two homework items as tinted rows, or a calm "all caught up".
class DueSoonCard extends StatelessWidget {
  const DueSoonCard({super.key, required this.snapshot, this.limit = 2});
  final HomeworkSnapshot snapshot;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = snapshot.items.take(limit).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Due soon',
          action: 'All homework',
          onAction: () => context.push(SharedRoutes.homework),
          padding: const EdgeInsets.only(bottom: Gaps.xs),
        ),
        if (items.isEmpty)
          AppCard(
            tone: CardTone.subtle,
            child: Row(
              children: [
                Icon(Icons.check_circle_rounded, color: t.success, size: 22),
                const SizedBox(width: Gaps.md),
                Expanded(
                  child: Text('Nothing is due. You are all caught up.', style: context.text.bodyMedium?.copyWith(color: t.textSecondary)),
                ),
              ],
            ),
          )
        else
          for (final (i, h) in items.indexed) ...[if (i > 0) const SizedBox(height: Gaps.sm), HomeworkTile(h)],
      ],
    );
  }
}

/// The latest notice from the school.
class LatestNoticeCard extends StatelessWidget {
  const LatestNoticeCard({super.key, required this.snapshot});
  final AnnouncementsSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    if (snapshot.latest.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final a = snapshot.latest.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Latest notice',
          action: 'All notices',
          onAction: () => context.push(SharedRoutes.announcements),
          padding: const EdgeInsets.only(bottom: Gaps.xs),
        ),
        AppListTile(
          icon: Icons.campaign_rounded,
          color: a.urgent ? t.danger : t.accent,
          title: a.title,
          subtitle: snapshot.unreadCount > 1 ? '${snapshot.unreadCount} unread announcements' : a.body.replaceAll(RegExp(r'\s+'), ' '),
          titleMaxLines: 1,
          trailing: snapshot.unreadCount > 0 ? StatusChip('${snapshot.unreadCount} new', tone: StatusTone.accent) : null,
          onTap: () => context.push(SharedRoutes.announcementDetail(a.id)),
        ),
      ],
    );
  }
}
