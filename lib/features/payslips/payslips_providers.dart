import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/paged.dart' show CursorList;
import '../../data/models/payroll/my_payslips.dart';
import '../../data/repositories/my_payslips_repository.dart';

/// What the list of my payslips shows: the year it covers, the years to choose from, that year's totals and the payslips loaded so far.
class MyPayslipsState {
  const MyPayslipsState({required this.year, this.years = const [], this.cards = const MyPayslipCards(), this.items = const [], this.nextCursor, this.loadingMore = false, this.loadMoreError});

  final int year;
  final List<int> years;
  final MyPayslipCards cards;
  final List<MyPayslip> items;
  final String? nextCursor;
  final bool loadingMore;
  final Object? loadMoreError;

  bool get hasMore => nextCursor != null;

  /// The payslips as the list the shared "Load more" footer understands.
  CursorList<MyPayslip> get asCursorList => CursorList<MyPayslip>(items, nextCursor, loadingMore: loadingMore, loadMoreError: loadMoreError);

  /// The years for the chips, newest first. The year being shown is always one of them, even when it has no payslip yet.
  List<int> get yearChoices => ({...years, year}.toList()..sort((a, b) => b.compareTo(a)));

  MyPayslipsState copyWith({List<MyPayslip>? items, String? nextCursor, bool clearCursor = false, bool? loadingMore, Object? loadMoreError, bool clearError = false}) => MyPayslipsState(
    year: year,
    years: years,
    cards: cards,
    items: items ?? this.items,
    nextCursor: clearCursor ? null : (nextCursor ?? this.nextCursor),
    loadingMore: loadingMore ?? this.loadingMore,
    loadMoreError: clearError ? null : (loadMoreError ?? this.loadMoreError),
  );
}

/// My paid payslips for one year (null = the school's current year), newest month first, loaded a page at a time.
class MyPayslipsNotifier extends AsyncNotifier<MyPayslipsState> {
  MyPayslipsNotifier(this.year);
  final int? year;

  @override
  Future<MyPayslipsState> build() async {
    final p = await ref.read(myPayslipsRepositoryProvider).list(year: year);
    return MyPayslipsState(year: p.year, years: p.years, cards: p.cards, items: p.items, nextCursor: p.nextCursor);
  }

  Future<void> loadMore() async {
    final cur = state.value;
    if (cur == null || !cur.hasMore || cur.loadingMore) return;
    state = AsyncData(cur.copyWith(loadingMore: true, clearError: true));
    try {
      final p = await ref.read(myPayslipsRepositoryProvider).list(year: cur.year, cursor: cur.nextCursor);
      state = AsyncData(cur.copyWith(items: [...cur.items, ...p.items], nextCursor: p.nextCursor, clearCursor: p.nextCursor == null, loadingMore: false));
    } catch (e) {
      state = AsyncData(cur.copyWith(loadingMore: false, loadMoreError: e));
    }
  }
}

final myPayslipsProvider = AsyncNotifierProvider.autoDispose.family<MyPayslipsNotifier, MyPayslipsState, int?>(MyPayslipsNotifier.new);

/// One of my payslips with its lines.
final myPayslipProvider = FutureProvider.autoDispose.family<MyPayslipDetail, String>((ref, id) => ref.watch(myPayslipsRepositoryProvider).detail(id));
