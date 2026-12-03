import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../data/models/exams.dart';
import '../../data/repositories/exams_repository.dart';
import '../../data/repositories/files_repository.dart';
import '../learner/learner_context.dart';
import '../learner/subject_style.dart';
import '../security/secure_scope.dart';
import 'exams_providers.dart';

/// A published report card: overall result, subject marks, attendance, teacher remarks, grade scale, PDF.
class ReportCardScreen extends ConsumerStatefulWidget {
  const ReportCardScreen({super.key, required this.examId});
  final String examId;

  @override
  ConsumerState<ReportCardScreen> createState() => _ReportCardScreenState();
}

class _ReportCardScreenState extends ConsumerState<ReportCardScreen> {
  bool _downloading = false;

  Future<void> _pdf(ReportCard rc) async {
    final studentId = ref.read(learnerStudentIdProvider);
    if (studentId == null) return;
    setState(() => _downloading = true);
    try {
      await ref.read(filesRepositoryProvider).openFile(ref.read(examsRepositoryProvider).reportCardPdfPath(widget.examId, studentId), fileName: 'report-card-${rc.result.examName}.pdf');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppException.from(e).displayMessage)));
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(reportCardProvider(widget.examId));
    Future<void> refresh() async {
      ref.invalidate(reportCardProvider(widget.examId));
      try {
        await ref.read(reportCardProvider(widget.examId).future);
      } catch (_) {}
    }

    return SecureScope(
      child: Scaffold(
        appBar: AppBar(title: const Text('Report card')),
        body: AsyncBody<ReportCard>(
          value: v,
          onRetry: refresh,
          loading: const SingleChildScrollView(
            physics: NeverScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
            child: ShimmerScope(child: Column(children: [SkeletonCard(lines: 3, leading: SkeletonLeading.circle, padding: EdgeInsets.all(Gaps.xl)), SizedBox(height: Gaps.lg), SkeletonCard(lines: 4)])),
          ),
          data: (rc) => RefreshScroll(
            onRefresh: refresh,
            children: [
              _Overall(rc: rc),
              const GroupLabel('Subjects'),
              _SubjectTable(subjects: rc.result.subjects),
              if (rc.attendancePercent != null) ...[
                const GroupLabel('Attendance'),
                AppCard(child: Column(children: [FactRow('Attendance', '${rc.attendancePercent!.toStringAsFixed(0)}%', bold: true), if (rc.attendanceDays != null) FactRow('Days present', '${rc.presentDays ?? 0} of ${rc.attendanceDays}')])),
              ],
              if (rc.teacherRemark != null || rc.areasToImprove != null || rc.conduct != null) ...[
                const GroupLabel('Class teacher\'s remarks'),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (rc.teacherRemark != null) Text(rc.teacherRemark!, style: context.text.bodyMedium),
                      if (rc.areasToImprove != null) ...[const SizedBox(height: Gaps.md), Text('To work on', style: context.text.labelMedium?.copyWith(color: context.tokens.textSecondary)), Text(rc.areasToImprove!, style: context.text.bodyMedium)],
                      if (rc.conduct != null) ...[const SizedBox(height: Gaps.md), FactRow('Conduct', rc.conduct!)],
                    ],
                  ),
                ),
              ],
              if (rc.gradeScale.isNotEmpty) ...[const GroupLabel('Grade scale'), _Scale(bands: rc.gradeScale)],
              const SizedBox(height: Gaps.lg),
              SecondaryButton(label: _downloading ? 'Preparing PDF' : 'Open as PDF', icon: Icons.picture_as_pdf_outlined, onPressed: _downloading ? null : () => _pdf(rc)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Overall extends StatelessWidget {
  const _Overall({required this.rc});
  final ReportCard rc;

  @override
  Widget build(BuildContext context) {
    final r = rc.result;
    final t = context.tokens;
    final pct = r.percent;
    final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.4;
    final ring = pct == null
        ? null
        : AnimatedRing(
            value: (pct / 100).clamp(0.0, 1.0),
            size: 104,
            strokeWidth: 11,
            color: r.result == null || r.passed ? t.brand.bright : t.dangerBright,
            trackColor: t.brand.soft,
            semanticLabel: '${pct.toStringAsFixed(1)} percent',
            child: Column(mainAxisSize: MainAxisSize.min, children: [AnimatedCount(value: pct, decimals: 1, suffix: '%', style: figureStyle(context, size: 20)), Text(r.grade == null ? 'Overall' : 'Grade ${r.grade}', style: context.text.labelSmall)]),
          );
    final titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (rc.schoolName != null) Text(rc.schoolName!, style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
        Text(r.examName, style: context.text.headlineSmall),
        Text([if (r.termName != null) r.termName!, if (rc.academicYear != null) rc.academicYear!].join('  ·  '), style: context.text.bodySmall),
        if (r.grade != null && r.gradeRemark != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: StatusChip('Grade ${r.grade}  ·  ${r.gradeRemark}', tone: StatusTone.brand)),
      ],
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (large || ring == null)
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [titles, if (ring != null) ...[const SizedBox(height: Gaps.md), Center(child: ring)]])
          else
            Row(children: [ring, const SizedBox(width: Gaps.lg), Expanded(child: titles)]),
          const Divider(height: Gaps.xl),
          if (r.totalMarks != null && r.maxTotal != null) FactRow('Total', '${r.totalMarks!.toStringAsFixed(r.totalMarks! % 1 == 0 ? 0 : 1)} / ${r.maxTotal!.toStringAsFixed(0)}'),
          if (r.rank != null) FactRow('Class rank', '${r.rank}${r.classSize == null ? '' : ' of ${r.classSize}'}'),
          if (r.result != null) FactRow('Result', r.passed ? 'Pass' : 'Fail', valueColor: r.passed ? t.success : t.danger, bold: true),
        ],
      ),
    );
  }
}

/// One row per subject: tinted icon, name, marks and grade, with a bar that grows to the subject's percentage.
class _SubjectTable extends StatelessWidget {
  const _SubjectTable({required this.subjects});
  final List<SubjectResult> subjects;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reduce = reduceMotion(context);
    return RowGroup(
      children: [
        for (final s in subjects)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconTile(icon: subjectIcon(s.subjectName), color: subjectHue(t, s.subjectName), size: 36, iconSize: 20),
                    const SizedBox(width: Gaps.md),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s.subjectName, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)), if (s.remarks != null) Text(s.remarks!, style: context.text.bodySmall)])),
                    const SizedBox(width: Gaps.sm),
                    Text(s.isAbsent ? 'Absent' : '${s.marksObtained?.toStringAsFixed(s.marksObtained! % 1 == 0 ? 0 : 1) ?? '-'} / ${s.maxMarks.toStringAsFixed(0)}', textAlign: TextAlign.end, style: context.text.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()], color: s.isAbsent ? t.danger : null)),
                    if (s.grade != null) ...[const SizedBox(width: Gaps.sm), StatusChip(s.grade!, tone: s.passed == false ? StatusTone.danger : StatusTone.neutral)],
                  ],
                ),
                if (!s.isAbsent && s.percent != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Gaps.sm, left: 36 + Gaps.md),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: (s.percent! / 100).clamp(0.0, 1.0)),
                      duration: reduce ? Duration.zero : Motion.slow,
                      curve: Motion.emphasized,
                      builder: (_, v, _) => ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: v, minHeight: 6, backgroundColor: t.sunken, color: s.passed == false ? t.dangerBright : subjectHue(t, s.subjectName))),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Scale extends StatelessWidget {
  const _Scale({required this.bands});
  final List<GradeBand> bands;

  @override
  Widget build(BuildContext context) => RowGroup(
    children: [
      for (final b in bands.reversed)
        ListRow(title: 'Grade ${b.label}', subtitle: b.remark, dense: true, chevron: false, trailing: Text('${b.minPercent.toStringAsFixed(0)}% - ${b.maxPercent.toStringAsFixed(0)}%', style: context.text.labelMedium)),
    ],
  );
}
