import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/exams.dart';
import '../../router/routes_shared.dart';
import '../learner/screen_frame.dart';
import '../security/secure_scope.dart';
import 'exams_providers.dart';

/// Published results and the progress trend across exams.
class ResultsScreen extends ConsumerWidget {
  const ResultsScreen({super.key, this.embedded = false, this.bare = false});
  final bool embedded;
  final bool bare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(resultsProvider);
    final progress = ref.watch(progressProvider);
    Future<void> refresh() async {
      ref.invalidate(resultsProvider);
      ref.invalidate(progressProvider);
      try {
        await ref.read(resultsProvider.future);
      } catch (_) {}
    }

    return SecureScope(
      child: ScreenFrame(
        title: 'Results',
        embedded: embedded,
        bare: bare,
        body: AsyncBody<List<ExamResult>>(
          value: v,
          onRetry: refresh,
          isEmpty: (l) => l.isEmpty,
          empty: const EmptyState(illo: Illo.emptyGeneric, title: 'No results published yet', message: 'Marks and report cards appear here after the school publishes them.'),
          data: (results) => RefreshScroll(
            onRefresh: refresh,
            children: [
              if ((progress.value?.length ?? 0) >= 2) _ProgressChart(points: progress.value!),
              const GroupLabel('Exams'),
              ...Staggered.wrap([for (final r in results) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: _ResultCard(r: r))], once: 'results-list'),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.r});
  final ExamResult r;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final pct = r.percent;
    final good = r.result == null || r.passed;
    final ring = pct == null
        ? null
        : AnimatedRing(
            value: (pct / 100).clamp(0.0, 1.0),
            size: 76,
            strokeWidth: 8,
            color: good ? t.brand.bright : t.dangerBright,
            trackColor: good ? t.brand.soft : Tint(t.danger).track(t),
            semanticLabel: '${pct.toStringAsFixed(1)} percent',
            child: AnimatedCount(value: pct, decimals: 0, suffix: '%', style: figureStyle(context, size: 18)),
          );
    return AppCard(
      onTap: () => context.push(SharedRoutes.reportCard(r.examId)),
      child: Row(
        children: [
          if (ring != null) ...[ring, const SizedBox(width: Gaps.lg)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.examName, style: context.text.titleMedium),
                Text([if (r.termName != null) r.termName!, if (r.startDate != null) fmtShort(r.startDate!)].join('  ·  '), style: context.text.bodySmall),
                const SizedBox(height: Gaps.sm),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (pct != null) Text('${pct.toStringAsFixed(1)}%', style: figureStyle(context, size: 16)),
                    if (r.grade != null) StatusChip('Grade ${r.grade}', tone: StatusTone.brand),
                    if (r.result != null) StatusChip(r.passed ? 'Pass' : 'Fail', tone: r.passed ? StatusTone.success : StatusTone.danger, icon: r.passed ? Icons.check_rounded : Icons.close_rounded),
                  ],
                ),
                if (r.rank != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Rank ${r.rank}${r.classSize == null ? '' : ' of ${r.classSize}'}', style: context.text.labelMedium?.copyWith(color: t.textSecondary))),
                if (!r.complete) Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: Text('Some subjects are still being published.', style: context.text.bodySmall?.copyWith(color: t.warning))),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: t.textTertiary),
        ],
      ),
    );
  }
}

class _ProgressChart extends StatelessWidget {
  const _ProgressChart({required this.points});
  final List<ProgressPoint> points;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final spots = [for (final (i, p) in points.indexed) FlSpot(i.toDouble(), p.percent)];
    return AppCard(
      padding: const EdgeInsets.fromLTRB(Gaps.sm, Gaps.lg, Gaps.lg, Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(left: Gaps.md), child: Text('Progress', style: context.text.titleMedium)),
          const SizedBox(height: Gaps.md),
          Semantics(
            label: 'Overall percentage by exam. ${points.map((p) => '${p.name} ${p.percent.toStringAsFixed(0)} percent').join(', ')}.',
            child: SizedBox(
              height: 160,
              child: LineChart(
                LineChartData(
                  minY: 0,
                  maxY: 100,
                  gridData: FlGridData(drawVerticalLine: false, horizontalInterval: 25, getDrawingHorizontalLine: (_) => FlLine(color: t.border, strokeWidth: 1)),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 34, interval: 25, getTitlesWidget: (v, _) => Text('${v.toInt()}%', style: TextStyle(fontSize: 11, color: t.textTertiary)))),
                    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, interval: 1, getTitlesWidget: (v, _) => v % 1 == 0 && v.toInt() < points.length ? Padding(padding: const EdgeInsets.only(top: 6), child: Text(_short(points[v.toInt()].name), style: TextStyle(fontSize: 11, color: t.textSecondary))) : const SizedBox.shrink())),
                  ),
                  lineTouchData: LineTouchData(touchTooltipData: LineTouchTooltipData(getTooltipColor: (_) => t.text, getTooltipItems: (spots) => [for (final s in spots) LineTooltipItem('${points[s.x.toInt()].name}\n${s.y.toStringAsFixed(1)}%${points[s.x.toInt()].grade == null ? '' : '  ·  Grade ${points[s.x.toInt()].grade}'}', TextStyle(color: t.surface, fontSize: 12, fontWeight: FontWeight.w500))])),
                  lineBarsData: [LineChartBarData(spots: spots, isCurved: true, curveSmoothness: .2, preventCurveOverShooting: true, color: t.brand.solid, barWidth: 3, belowBarData: BarAreaData(show: true, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [t.brand.bright.withValues(alpha: .22), t.brand.bright.withValues(alpha: 0)])), dotData: FlDotData(getDotPainter: (_, _, _, _) => FlDotCirclePainter(radius: 4, color: t.brand.solid, strokeWidth: 2, strokeColor: t.surface)))],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _short(String name) => name.length <= 10 ? name : '${name.substring(0, 9)}…';
}
