import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../../data/models/materials.dart';
import '../home/child_selector.dart';
import '../learner/learner_context.dart';
import '../learner/screen_frame.dart';
import '../learner/subject_style.dart';
import 'learning_providers.dart';
import 'material_open.dart';

/// Study materials shared by teachers (files or links), searchable.
class MaterialsScreen extends ConsumerStatefulWidget {
  const MaterialsScreen({super.key});

  @override
  ConsumerState<MaterialsScreen> createState() => _MaterialsScreenState();
}

class _MaterialsScreenState extends ConsumerState<MaterialsScreen> {
  final _search = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _open(StudyMaterial m) => openStudyMaterial(context, ref, m);

  @override
  Widget build(BuildContext context) {
    final q = (studentId: ref.watch(learnerQueryIdProvider), q: _q);
    final childFirstName = ref.watch(isParentProvider) ? ref.watch(selectedChildProvider)?.firstName : null;
    final provider = materialsProvider(q);
    final v = ref.watch(provider);
    Future<void> refresh() async {
      ref.invalidate(provider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return ScreenFrame(
      title: 'Study materials',
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.sm),
            child: AppSearchField(
              controller: _search,
              hint: 'Search materials',
              onSubmitted: (s) => setState(() => _q = s.trim()),
              onClear: () => setState(() {
                _q = '';
                _search.clear();
              }),
            ),
          ),
          Expanded(
            child: AsyncBody<PagedList<StudyMaterial>>(
              value: v,
              onRetry: refresh,
              isEmpty: (p) => p.items.isEmpty,
              empty: EmptyState(illo: _q.isEmpty ? Illo.emptyGeneric : Illo.noResults, title: _q.isEmpty ? 'No materials yet' : 'No materials match "$_q"', message: _q.isEmpty ? 'Notes and resources from your teachers will appear here.' : null),
              data: (p) => RefreshScroll(
                onRefresh: refresh,
                children: [
                  ...Staggered.wrap([
                    for (final m in p.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gaps.sm),
                        child: AppListTile(
                          icon: m.fileId != null ? Icons.insert_drive_file_rounded : Icons.link_rounded,
                          color: m.fileId != null ? subjectHue(context.tokens, m.subjectName) : context.tokens.chart[2],
                          title: m.title,
                          subtitle: [m.subjectName, if (m.createdByName != null) m.createdByName!, if (m.createdAt != null) fmtShort(m.createdAt!), ?m.audienceLabel(firstName: childFirstName)].join('  ·  '),
                          trailing: m.sharedWithMe ? StatusChip(childFirstName == null ? 'Shared with you' : 'Shared with $childFirstName', tone: StatusTone.brand, icon: Icons.person_outline_rounded) : Icon(Icons.open_in_new_rounded, size: 18, color: context.tokens.textTertiary),
                          onTap: () => _open(m),
                        ),
                      ),
                  ], once: 'materials-list'),
                  LoadMoreFooter(paged: p, onMore: () => ref.read(provider.notifier).loadMore()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
