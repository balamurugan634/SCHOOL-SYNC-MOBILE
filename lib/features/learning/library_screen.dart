import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/learner_extras.dart';
import '../auth/session.dart';
import '../learner/screen_frame.dart';
import 'learning_providers.dart';

/// Books on loan, with due dates and any fine.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(libraryLoansProvider);
    final currency = ref.watch(sessionProvider.select((s) => s.siteInfo?.currency ?? 'INR'));
    final t = context.tokens;
    Future<void> refresh() async {
      ref.invalidate(libraryLoansProvider);
      try {
        await ref.read(libraryLoansProvider.future);
      } catch (_) {}
    }

    return ScreenFrame(
      title: 'Library',
      body: AsyncBody<List<LibraryLoan>>(
        value: v,
        onRetry: refresh,
        loading: const _LibrarySkeleton(),
        isEmpty: (l) => l.isEmpty,
        empty: const EmptyState(illo: Illo.emptyGeneric, title: 'No books on loan', message: 'Books borrowed from the school library appear here.'),
        data: (loans) {
          final onLoan = loans.where((l) => l.returnedOn == null).toList();
          final late = onLoan.where((l) => l.overdue).length;
          return RefreshScroll(
            onRefresh: refresh,
            children: [
              FadeSlideIn(
                once: 'library-stats',
                child: StatRow(
                  children: [
                    StatTile(label: 'On loan', numeric: onLoan.length, icon: Icons.menu_book_rounded, color: t.chart[2]),
                    StatTile(label: 'Overdue', numeric: late, icon: late > 0 ? Icons.schedule_rounded : Icons.check_circle_outline_rounded, color: late > 0 ? t.danger : t.success),
                  ],
                ),
              ),
              const SectionHeader(title: 'Your books', padding: EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm)),
              ...Staggered.wrap([
                for (final l in loans)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.sm),
                    child: AppListTile(
                      icon: Icons.menu_book_outlined,
                      color: l.overdue ? t.danger : (l.returnedOn != null ? t.textTertiary : t.chart[2]),
                      title: l.title,
                      subtitle: [if (l.author != null) l.author!, if (l.dueOn != null) 'Due ${fmtShort(l.dueOn!)}'].join('  ·  '),
                      trailing: l.overdue ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [StatusChip('${plural(l.daysOverdue, 'day')} late', tone: StatusTone.danger), if (l.fineMinor > 0) Padding(padding: const EdgeInsets.only(top: 2), child: Text('Fine ${formatMinor(l.fineMinor, currency: currency)}', style: context.text.labelSmall))]) : (l.returnedOn != null ? const StatusChip('Returned') : null),
                    ),
                  ),
              ], once: 'library'),
            ],
          );
        },
      ),
    );
  }
}

class _LibrarySkeleton extends StatelessWidget {
  const _LibrarySkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        child: Column(
          children: [
            Row(children: [Expanded(child: Shimmer(child: SkeletonBox(height: 96, radius: Radii.lg))), SizedBox(width: Gaps.md), Expanded(child: Shimmer(child: SkeletonBox(height: 96, radius: Radii.lg)))]),
            SizedBox(height: Gaps.xl),
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonTile()),
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonTile()),
            Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonTile()),
          ],
        ),
      ),
    ),
  );
}
