import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../../data/models/attendance.dart';
import '../../router/routes_shared.dart';
import '../learner/learner_context.dart';
import '../learner/screen_frame.dart';
import '../learner/segmented.dart';
import 'attendance_providers.dart';

/// Attendance: running percentage, per-month trend (chart + table view) and the day-by-day history.
class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({super.key, this.embedded = false});
  final bool embedded;

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

enum _Tab { overview, history }

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  AttendanceStatus? _status;
  bool _table = false;
  _Tab _tab = _Tab.overview;

  @override
  Widget build(BuildContext context) {
    final studentId = ref.watch(learnerStudentIdProvider);
    final summary = ref.watch(attendanceSummaryProvider);
    final recQuery = studentId == null ? null : (studentId: studentId, status: _status);
    final records = recQuery == null ? null : ref.watch(attendanceRecordsProvider(recQuery));
    final isParent = ref.watch(isParentProvider);

    Future<void> refresh() async {
      ref.invalidate(attendanceSummaryProvider);
      if (recQuery != null) ref.invalidate(attendanceRecordsProvider(recQuery));
      try {
        await ref.read(attendanceSummaryProvider.future);
      } catch (_) {}
    }

    final leave = SecondaryButton(label: isParent ? 'Apply for leave' : 'Request leave', icon: Icons.event_busy_outlined, onPressed: () => context.push(SharedRoutes.leave));

    return ScreenFrame(
      title: 'Attendance',
      subtitle: widget.embedded ? (isParent ? 'Presence, absences and leave for your child.' : 'Your presence and absences.') : null,
      embedded: widget.embedded,
      body: studentId == null
          ? const EmptyState(illo: Illo.emptyGeneric, title: 'No student selected')
          : AsyncBody<AttendanceSummary?>(
              value: summary,
              onRetry: refresh,
              loading: const _AttendanceSkeleton(),
              data: (s) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.sm),
                    child: SegmentedTabs<_Tab>(
                      options: _Tab.values,
                      selected: _tab,
                      onChanged: (x) => setState(() => _tab = x),
                      labelOf: (x) => x == _Tab.overview ? 'Overview' : 'History',
                      iconOf: (x) => x == _Tab.overview ? Icons.donut_large_rounded : Icons.history_rounded,
                    ),
                  ),
                  Expanded(
                    child: FadeSwitcher(
                      stateKey: _tab,
                      child: RefreshScroll(
                        key: PageStorageKey<_Tab>(_tab),
                        onRefresh: refresh,
                        children: _tab == _Tab.overview
                            ? [
                                if (s != null) _SummaryCard(s: s),
                                if (s != null) ...[
                                  const SizedBox(height: Gaps.md),
                                  StatRow(
                                    children: [
                                      StatTile(label: 'Total days', numeric: s.totals.total, icon: Icons.calendar_month_rounded, color: context.tokens.chart[0]),
                                      StatTile(label: 'Present', numeric: s.totals.present + s.totals.late + s.totals.halfDay, icon: Icons.check_circle_rounded, color: context.tokens.chart[5]),
                                    ],
                                  ),
                                ],
                                if (s != null && s.months.isNotEmpty) ...[
                                  GroupLabel(
                                    'Monthly attendance',
                                    trailing: TextButton(onPressed: () => setState(() => _table = !_table), child: Text(_table ? 'Show chart' : 'Show table')),
                                  ),
                                  FadeSwitcher(
                                    stateKey: _table,
                                    animateSize: true,
                                    child: _table ? _MonthTable(months: s.months) : _MonthChart(months: s.months),
                                  ),
                                ],
                                const SizedBox(height: Gaps.lg),
                                leave,
                              ]
                            : [
                                FilterChips<AttendanceStatus?>(
                                  options: [null, ...AttendanceStatus.values],
                                  selected: _status,
                                  onSelected: (x) => setState(() => _status = x),
                                  labelOf: (x) => x == null ? 'All' : x.label,
                                  padding: EdgeInsets.zero,
                                ),
                                const SizedBox(height: Gaps.sm),
                                _Records(value: records!, query: recQuery!, statusKey: _status),
                                const SizedBox(height: Gaps.lg),
                                leave,
                              ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _AttendanceSkeleton extends StatelessWidget {
  const _AttendanceSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, 0), child: ShimmerScopeColumn());
}

/// Skeleton with the footprint of the overview: the segmented switch, the ring card, two tiles.
class ShimmerScopeColumn extends StatelessWidget {
  const ShimmerScopeColumn({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: Column(
        children: [
          Shimmer(child: SkeletonBox(height: 52, radius: 999)),
          SizedBox(height: Gaps.md),
          SkeletonCard(lines: 3, leading: SkeletonLeading.circle, padding: EdgeInsets.all(Gaps.xl)),
          SizedBox(height: Gaps.md),
          Row(
            children: [
              Expanded(child: SkeletonCard(lines: 1)),
              SizedBox(width: Gaps.sm),
              Expanded(child: SkeletonCard(lines: 1)),
            ],
          ),
        ],
      ),
    ),
  );
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.s});
  final AttendanceSummary s;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = s.totals;
    final pct = c.percentage;
    final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.4;
    final ring = AnimatedRing(
      value: (pct / 100).clamp(0.0, 1.0),
      size: 124,
      strokeWidth: 12,
      color: s.isShort ? t.warningBright : t.successBright,
      trackColor: Tint(s.isShort ? t.warning : t.chart[5]).track(t),
      semanticLabel: '${pct.toStringAsFixed(pct % 1 == 0 ? 0 : 1)} percent attendance this year',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedCount(value: pct, decimals: pct % 1 == 0 ? 0 : 1, suffix: '%', style: figureStyle(context, size: 28)),
          Text('Present', style: context.text.labelSmall),
        ],
      ),
    );
    final legend = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Legend('Present', c.present, t.successBright),
        _Legend('Late', c.late, t.warningBright),
        _Legend('Absent', c.absent, t.dangerBright),
        _Legend('Leave', c.leave, t.infoBright),
        if (c.halfDay > 0) _Legend('Half day', c.halfDay, t.warningBright),
      ],
    );
    return AppCard(
      padding: const EdgeInsets.all(Gaps.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (large)
            Column(
              children: [
                Center(child: ring),
                const SizedBox(height: Gaps.lg),
                legend,
              ],
            )
          else
            Row(
              children: [
                ring,
                const SizedBox(width: Gaps.xl),
                Expanded(child: legend),
              ],
            ),
          if (s.isShort)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.md),
              child: InfoBanner(tone: BannerTone.danger, icon: Icons.warning_amber_rounded, message: 'Attendance is below the ${s.thresholdPercent.toStringAsFixed(0)}% the school requires.'),
            ),
          if (s.from != null && s.to != null)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.md),
              child: Text('${fmtShort(s.from!)} to ${fmtShort(s.to!)}  ·  ${plural(c.total, 'school day')}', style: context.text.bodySmall),
            ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.days, this.color);
  final String label;
  final int days;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Semantics(
      label: '$label, ${plural(days, 'day')}',
      excludeSemantics: true,
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: Gaps.sm),
          Expanded(child: Text(label, style: context.text.bodyMedium)),
          const SizedBox(width: Gaps.sm),
          Text(
            plural(days, 'day'),
            style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    ),
  );
}

/// Monthly percentage bars that grow up from the baseline when they first show (the latest month in the solid brand colour).
class _MonthChart extends StatelessWidget {
  const _MonthChart({required this.months});
  final List<AttendanceMonth> months;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final list = months.length > 8 ? months.sublist(months.length - 8) : months;
    const barArea = 132.0;
    final reduce = reduceMotion(context);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.lg, Gaps.md, Gaps.md),
      child: Semantics(
        label: 'Attendance by month. ${list.map((m) => '${_monthLabel(m.month)} ${m.counts.percentage.toStringAsFixed(0)} percent').join(', ')}.',
        excludeSemantics: true,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: reduce ? Duration.zero : const Duration(milliseconds: 800),
          curve: Motion.emphasized,
          builder: (_, grow, _) => Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, m) in list.indexed)
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: Text(
                          m.counts.percentage.toStringAsFixed(0),
                          style: context.text.labelSmall?.copyWith(color: t.textSecondary, fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: barArea,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: 22,
                            height: (barArea * (m.counts.percentage / 100).clamp(0.0, 1.0) * grow).clamp(4.0, barArea).toDouble(),
                            decoration: BoxDecoration(
                              color: i == list.length - 1 ? t.brand.solid : t.brand.bright.withValues(alpha: .45),
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(8), bottom: Radius.circular(4)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: Text(
                          _monthLabel(m.month),
                          maxLines: 1,
                          style: context.text.labelSmall?.copyWith(color: i == list.length - 1 ? t.text : t.textSecondary, fontWeight: i == list.length - 1 ? FontWeight.w600 : FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _monthLabel(String ym) {
  final p = ym.split('-');
  if (p.length < 2) return ym;
  return DateFormat('MMM').format(DateTime(int.tryParse(p[0]) ?? 2000, int.tryParse(p[1]) ?? 1));
}

class _MonthTable extends StatelessWidget {
  const _MonthTable({required this.months});
  final List<AttendanceMonth> months;

  @override
  Widget build(BuildContext context) => RowGroup(
    children: [
      for (final m in months.reversed)
        ListRow(
          title: DateFormat('MMMM y').format(DateTime(int.tryParse(m.month.split('-').first) ?? 2000, int.tryParse(m.month.split('-').last) ?? 1)),
          subtitle: '${m.counts.present} present, ${m.counts.late} late, ${m.counts.absent} absent, ${m.counts.leave} leave',
          dense: true,
          chevron: false,
          trailing: Text('${m.counts.percentage.toStringAsFixed(0)}%', style: figureStyle(context, size: 20)),
        ),
    ],
  );
}

/// One day of the history. In halves mode a second line below the tile says how each half was marked; it wraps, so it
/// reads in full at 360 dp and with large text.
class _RecordRow extends StatelessWidget {
  const _RecordRow(this.r);
  final AttendanceRecord r;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (tone, icon, color) = _Records._look(t, r.status);
    final halves = r.halvesLabel;
    final tile = AppListTile(
      card: false,
      icon: icon,
      color: color,
      title: fmtDay(r.date),
      subtitle: [if (r.periodName != null) r.periodName!, if (r.subjectName != null) r.subjectName!, if (r.remarks != null) r.remarks!, if (r.correctionPending) 'Correction requested'].join('  ·  '),
      trailing: StatusChip(r.status.label, tone: tone, icon: icon),
    );
    if (halves == null) return tile;
    // Lines up with the tile's text: tile padding, the 44 dp icon, and the gap after it.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        tile,
        Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.lg + 44 + Gaps.md, 0, Gaps.lg, Gaps.md),
          child: Text(halves, key: const ValueKey('record-halves'), style: context.text.bodySmall),
        ),
      ],
    );
  }
}

class _Records extends ConsumerWidget {
  const _Records({required this.value, required this.query, required this.statusKey});
  final AsyncValue<CursorList<AttendanceRecord>> value;
  final RecordsQuery query;
  final AttendanceStatus? statusKey;

  static (StatusTone, IconData, Color) _look(SchoolSyncTheme t, AttendanceStatus s) => switch (s) {
    AttendanceStatus.present => (StatusTone.success, Icons.check_rounded, t.success),
    AttendanceStatus.late => (StatusTone.warning, Icons.schedule_rounded, t.warning),
    AttendanceStatus.halfDay => (StatusTone.warning, Icons.timelapse_rounded, t.warning),
    AttendanceStatus.absent => (StatusTone.danger, Icons.close_rounded, t.danger),
    AttendanceStatus.leave => (StatusTone.info, Icons.event_busy_rounded, t.infoBlue),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final Widget body;
    final String key;
    if (value.hasError && !value.hasValue) {
      key = 'error';
      body = ErrorState(error: value.error!, compact: true, onRetry: () => ref.invalidate(attendanceRecordsProvider(query)));
    } else if (!value.hasValue) {
      key = 'loading';
      body = const SkeletonList(count: 3, padding: EdgeInsets.zero);
    } else {
      final l = value.requireValue;
      key = 'data:${statusKey?.name}';
      body = l.items.isEmpty
          ? const EmptyState(illo: Illo.noResults, title: 'No records', message: 'There is no attendance to show for this filter.', compact: true)
          : Column(
              children: [
                RowGroup(children: [for (final r in l.items) _RecordRow(r)]),
                CursorFooter(list: l, onMore: () => ref.read(attendanceRecordsProvider(query).notifier).loadMore()),
                if (!l.hasMore)
                  Padding(
                    padding: const EdgeInsets.only(top: Gaps.xs),
                    child: Text('That is everything', style: context.text.bodySmall?.copyWith(color: t.textTertiary)),
                  ),
              ],
            );
    }
    return FadeSwitcher(stateKey: key, animateSize: true, child: body);
  }
}
