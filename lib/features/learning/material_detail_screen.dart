import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../core/util/format.dart';
import '../../data/models/materials.dart';
import '../../data/repositories/materials_repository.dart';
import '../auth/session.dart';
import '../home/child_selector.dart';
import '../learner/learner_context.dart';
import '../learner/subject_style.dart';
import 'material_open.dart';

/// One study material, as opened from the "New study material for you" notification (`/materials/<id>`).
/// A parent may have several children and the notification does not say which one it was for, so the selected child is
/// tried first and then the others; the first one the school shared it with wins.
final materialDetailProvider = FutureProvider.autoDispose.family<StudyMaterial, String>((ref, id) async {
  final repo = ref.watch(materialsRepositoryProvider);
  if (!ref.watch(isParentProvider)) return repo.material(id);
  final children = ref.watch(sessionProvider.select((s) => s.me?.profile.children)) ?? const [];
  final selected = ref.watch(selectedChildIdProvider);
  final order = [...children.where((c) => c.studentId == selected), ...children.where((c) => c.studentId != selected)];
  if (order.isEmpty) return repo.material(id);
  Object? last;
  for (final c in order) {
    try {
      return await repo.material(id, studentId: c.studentId);
    } catch (e) {
      final k = AppException.from(e).kind;
      if (k != ErrorKind.notFound && k != ErrorKind.forbidden) rethrow;
      last = e;
    }
  }
  throw last!;
});

class MaterialDetailScreen extends ConsumerWidget {
  const MaterialDetailScreen({super.key, required this.materialId});
  final String materialId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(materialDetailProvider(materialId));
    final t = context.tokens;
    final firstName = ref.watch(isParentProvider) ? ref.watch(selectedChildProvider)?.firstName : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Study material')),
      body: AsyncBody<StudyMaterial>(
        value: v,
        onRetry: () => ref.invalidate(materialDetailProvider(materialId)),
        data: (m) {
          final audience = m.audienceLabel(firstName: firstName);
          return RefreshScroll(
            onRefresh: () async => ref.invalidate(materialDetailProvider(materialId)),
            children: [
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(Gaps.lg),
                      color: Tint(m.fileId != null ? subjectHue(t, m.subjectName) : t.chart[2]).soft(t),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(width: 52, height: 52, decoration: BoxDecoration(color: t.surface.withValues(alpha: t.dark ? .5 : .8), borderRadius: BorderRadius.circular(Radii.tile)), child: Icon(m.fileId != null ? Icons.insert_drive_file_rounded : Icons.link_rounded, size: 28, color: Tint(m.fileId != null ? subjectHue(t, m.subjectName) : t.chart[2]).strong(t))),
                          const SizedBox(width: Gaps.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(spacing: Gaps.xs, runSpacing: Gaps.xs, children: [StatusChip(m.subjectName, tone: StatusTone.neutral), if (m.sharedWithMe) const StatusChip('Shared with you', tone: StatusTone.brand, icon: Icons.person_outline_rounded)]),
                                const SizedBox(height: Gaps.sm),
                                Text(m.title, style: context.text.headlineSmall),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(Gaps.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text([?m.createdByName, if (m.createdAt != null) fmtFull(m.createdAt!)].join('  ·  '), style: context.text.bodySmall),
                          if (audience != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(audience, style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
                          if (m.description != null && m.description!.trim().isNotEmpty) ...[const SizedBox(height: Gaps.lg), Text(m.description!, style: context.text.bodyLarge)],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gaps.xl),
              PrimaryButton(label: m.fileId != null ? 'Open file' : 'Open link', icon: m.fileId != null ? Icons.insert_drive_file_outlined : Icons.open_in_new_rounded, haptic: true, onPressed: m.fileId == null && m.url == null ? null : () => openStudyMaterial(context, ref, m)),
            ],
          );
        },
      ),
    );
  }
}
