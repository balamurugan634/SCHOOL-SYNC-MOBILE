import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session.dart';
import 'accounting_models.dart';
import 'accounting_period.dart';
import 'accounting_repository.dart';

/// The home cards: cash and bank, receivables, payables, this year's surplus, the books-balanced check. Also behind the card on the
/// management home, so it only asks while somebody is signed in.
final accountingOverviewProvider = FutureProvider.autoDispose<AccountingOverview>((ref) {
  if (!ref.watch(sessionProvider.select((s) => s.signedIn))) throw StateError('Not signed in');
  return ref.watch(accountingRepositoryProvider).overview();
});

/// The financial years, for the period pickers. A failure only means the picker offers this year and custom dates.
final fiscalYearsProvider = FutureProvider.autoDispose<List<FiscalYear>>((ref) => ref.watch(accountingRepositoryProvider).fiscalYears());

final trialBalanceProvider = FutureProvider.autoDispose.family<TrialBalance, AccountingPeriod>((ref, period) => ref.watch(accountingRepositoryProvider).trialBalance(period));

/// A period and what to compare it with.
typedef StatementQuery = ({AccountingPeriod period, CompareMode compare});

final profitLossProvider = FutureProvider.autoDispose.family<ProfitLoss, StatementQuery>((ref, q) => ref.watch(accountingRepositoryProvider).profitLoss(q.period, compare: q.compare));

/// A date (null = today) and what to compare it with.
typedef BalanceSheetQuery = ({DateTime? asOn, CompareMode compare});

final balanceSheetProvider = FutureProvider.autoDispose.family<BalanceSheet, BalanceSheetQuery>((ref, q) => ref.watch(accountingRepositoryProvider).balanceSheet(asOn: q.asOn, compare: q.compare));

/// The chart of accounts with the balance of each account as on today.
final chartProvider = FutureProvider.autoDispose<ChartOfAccounts>((ref) => ref.watch(accountingRepositoryProvider).chart());

/// An account and the period of its statement.
typedef LedgerQuery = ({String accountId, AccountingPeriod period});

/// The lines loaded so far of an account's statement, with the account, the period, the opening balance and the totals of the first page.
class LedgerState {
  const LedgerState({required this.head, required this.rows, this.nextCursor, this.loadingMore = false, this.loadMoreError});
  final LedgerPage head;
  final List<LedgerRow> rows;
  final String? nextCursor;
  final bool loadingMore;
  final Object? loadMoreError;

  bool get hasMore => nextCursor != null;

  LedgerState copyWith({List<LedgerRow>? rows, String? nextCursor, bool clearCursor = false, bool? loadingMore, Object? loadMoreError, bool clearError = false}) => LedgerState(
    head: head,
    rows: rows ?? this.rows,
    nextCursor: clearCursor ? null : (nextCursor ?? this.nextCursor),
    loadingMore: loadingMore ?? this.loadingMore,
    loadMoreError: clearError ? null : (loadMoreError ?? this.loadMoreError),
  );
}

/// The statement of one account, a page at a time (the server keeps the running balance in the page cursor, so a late page costs what the
/// first does). A refresh (pull down, a live-sync event) reads again as many pages as were loaded, up to [_maxPages], so the list does not
/// jump back to the top.
class LedgerNotifier extends AsyncNotifier<LedgerState> {
  LedgerNotifier(this.arg);
  final LedgerQuery arg;

  /// Pages shown so far; kept across refreshes (the notifier object outlives a rebuild).
  int _pages = 1;
  static const _maxPages = 6;
  static const pageSize = 50;

  Future<LedgerPage> _fetch(String? cursor) => ref.read(accountingRepositoryProvider).ledger(arg.accountId, arg.period, cursor: cursor, limit: pageSize);

  @override
  Future<LedgerState> build() async {
    final head = await _fetch(null);
    var page = head;
    final rows = [...head.rows];
    for (var i = 1; i < _pages && page.nextCursor != null; i++) {
      page = await _fetch(page.nextCursor);
      rows.addAll(page.rows);
    }
    return LedgerState(head: head, rows: rows, nextCursor: page.nextCursor);
  }

  Future<void> loadMore() async {
    final cur = state.value;
    if (cur == null || !cur.hasMore || cur.loadingMore) return;
    state = AsyncData(cur.copyWith(loadingMore: true, clearError: true));
    try {
      final p = await _fetch(cur.nextCursor);
      state = AsyncData(cur.copyWith(rows: [...cur.rows, ...p.rows], nextCursor: p.nextCursor, clearCursor: p.nextCursor == null, loadingMore: false, clearError: true));
      if (_pages < _maxPages) _pages++;
    } catch (e) {
      state = AsyncData(cur.copyWith(loadingMore: false, loadMoreError: e));
    }
  }
}

final ledgerProvider = AsyncNotifierProvider.autoDispose.family<LedgerNotifier, LedgerState, LedgerQuery>(LedgerNotifier.new);

/// A period and which accounts: `all`, `cash` or `bank`.
typedef CashBookQuery = ({AccountingPeriod period, String kind});

final cashBookProvider = FutureProvider.autoDispose.family<CashBook, CashBookQuery>((ref, q) => ref.watch(accountingRepositoryProvider).cashBook(q.period, kind: q.kind));

/// One voucher with its lines (the sheet opened from a ledger line).
final voucherProvider = FutureProvider.autoDispose.family<VoucherDetail, String>((ref, id) => ref.watch(accountingRepositoryProvider).voucher(id));

/// Makes the accounting screens read the server again (a pull to refresh, or a live-sync `accounting` event).
void refreshAccounting(WidgetRef ref) {
  ref.invalidate(accountingOverviewProvider);
  ref.invalidate(fiscalYearsProvider);
  ref.invalidate(trialBalanceProvider);
  ref.invalidate(profitLossProvider);
  ref.invalidate(balanceSheetProvider);
  ref.invalidate(chartProvider);
  ref.invalidate(ledgerProvider);
  ref.invalidate(cashBookProvider);
  ref.invalidate(voucherProvider);
}
