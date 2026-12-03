import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/exams.dart';
import '../learner/screen_frame.dart';
import '../learner/subject_style.dart';
import 'exams_providers.dart';

/// Upcoming and published exams, with each exam's paper schedule (subject, date, time, room).
class ExamsScreen extends ConsumerWidget {
  const ExamsScreen({super.key, this.embedded = false, this.bare = false});
  final bool embedded;
  final bool bare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(examsProvider);
    Future<void> refresh() async {
      ref.invalidate(examsProvider);
      try {
        await ref.read(examsProvider.future);
      } catch (_) {}
    }

    return ScreenFrame(
      title: 'Exams',
      embedded: embedded,
      bare: bare,
      body: AsyncBody<List<Exam>>(
        value: v,
        onRetry: refresh,
        isEmpty: (l) => l.isEmpty,
        empty: const EmptyState(illo: Illo.emptyEvents, title: 'No exams scheduled', message: 'Exam schedules appear here once the school publishes them.'),
        data: (exams) => RefreshScroll(onRefresh: refresh, children: Staggered.wrap([for (final e in exams) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: _ExamCard(exam: e))], once: 'exams-list')),
      ),
    );
  }
}

class _ExamCard extends ConsumerStatefulWidget {
  const _ExamCard({required this.exam});
  final Exam exam;

  @override
  ConsumerState<_ExamCard> createState() => _ExamCardState();
}

class _ExamCardState extends ConsumerState<_ExamCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.exam;
    final t = context.tokens;
    final tone = e.status == 'published' ? StatusTone.success : StatusTone.neutral;
    final results = e.status == 'published';
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.all(Gaps.lg),
                child: Row(
                  children: [
                    IconTile(icon: results ? Icons.workspace_premium_rounded : Icons.quiz_rounded, color: results ? t.success : t.accent, size: 48),
                    const SizedBox(width: Gaps.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.name, style: context.text.titleMedium),
                          const SizedBox(height: 2),
                          Text([if (e.termName != null) e.termName!, if (e.startDate != null) '${fmtShort(e.startDate!)}${e.endDate == null ? '' : ' to ${fmtShort(e.endDate!)}'}'].join('  ·  '), style: context.text.bodySmall),
                          const SizedBox(height: Gaps.xs),
                          StatusChip(results ? 'Results out' : (e.status == 'scheduled' ? 'Scheduled' : e.status.replaceAll('_', ' ')), tone: tone),
                        ],
                      ),
                    ),
                    AnimatedRotation(turns: _open ? .5 : 0, duration: Motion.base, curve: Motion.emphasized, child: Icon(Icons.expand_more_rounded, color: t.textTertiary)),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: Motion.base,
            curve: Motion.emphasized,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : ref.watch(examPapersProvider(e.id)).when(
                    loading: () => const Padding(padding: EdgeInsets.fromLTRB(Gaps.md, 0, Gaps.md, Gaps.md), child: SkeletonList(count: 2, padding: EdgeInsets.zero)),
                    error: (er, _) => ErrorState(error: er, compact: true, onRetry: () => ref.invalidate(examPapersProvider(e.id))),
                    data: (papers) => papers.isEmpty
                        ? Padding(padding: const EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, Gaps.lg), child: Text('The papers have not been scheduled yet.', style: context.text.bodyMedium?.copyWith(color: t.textSecondary)))
                        : Column(
                            children: [
                              const Divider(height: 1),
                              for (final p in papers)
                                AppListTile(
                                  card: false,
                                  icon: subjectIcon(p.subjectName),
                                  color: subjectHue(t, p.subjectName),
                                  title: p.subjectName,
                                  subtitle: [if (p.examDate != null) fmtDay(p.examDate!), formatTimeRange(p.startTime, p.endTime), if (p.room != null) p.room!].where((x) => x.isNotEmpty).join('  ·  '),
                                  trailing: p.maxMarks == null ? null : Text('${p.maxMarks!.toStringAsFixed(0)} marks', style: context.text.labelMedium),
                                ),
                            ],
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}
