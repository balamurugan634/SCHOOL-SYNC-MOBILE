import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/paged.dart';
import '../../../data/json.dart';
import '../../../data/models/payroll/payroll_run.dart';
import '../../../data/repositories/payroll_repository.dart';

/// The month's overview: setup state, the run (if any), staff missing a salary, the next action. [month] is the first of the month.
final payrollOverviewProvider = FutureProvider.autoDispose.family<PayrollOverview, DateTime>((ref, month) => ref.watch(payrollRepositoryProvider).overview(month));

/// A run with its cards, issues and what can be done next.
final payrollRunProvider = FutureProvider.autoDispose.family<PayrollRunDetail, String>((ref, runId) => ref.watch(payrollRepositoryProvider).run(runId));

/// The recent runs, newest first (the month sheet marks the months that have one). A failure only means no marks.
final payrollRunsProvider = FutureProvider.autoDispose<List<PayrollRun>>((ref) => ref.watch(payrollRepositoryProvider).runs());

/// Which payslips of a run: the search text and the status filter (null = all).
typedef RunPayslipsQuery = ({String runId, String q, SlipStatus? status});

/// The payslips of a run, by name, a page at a time. An edited payslip is put back in place without reloading the list, and a refresh
/// (pull down, a live-sync event) reads again as many pages as were loaded, so the list does not jump back to the top.
class RunPayslipsNotifier extends CursorNotifier<RunPayslip, RunPayslipsQuery> {
  RunPayslipsNotifier(super.arg);

  /// Pages shown so far; kept across refreshes (the notifier object outlives a rebuild).
  int _pages = 1;
  static const _maxPages = 6;

  @override
  Future<CursorPage<RunPayslip>> fetch(String? cursor) => ref.read(payrollRepositoryProvider).payslips(arg.runId, q: arg.q, status: arg.status?.name, cursor: cursor);

  @override
  Future<CursorList<RunPayslip>> build() async {
    var page = await fetch(null);
    final items = [...page.items];
    for (var i = 1; i < _pages && page.nextCursor != null; i++) {
      page = await fetch(page.nextCursor);
      items.addAll(page.items);
    }
    return CursorList(items, page.nextCursor);
  }

  @override
  Future<void> loadMore() async {
    final before = state.value?.items.length ?? 0;
    await super.loadMore();
    final after = state.value;
    if (after != null && after.items.length > before && _pages < _maxPages) _pages++;
  }

  /// Swaps in the server's version of one payslip.
  void replace(RunPayslip payslip) => edit((items) => [for (final p in items) p.id == payslip.id ? payslip : p]);
}

final runPayslipsProvider = AsyncNotifierProvider.autoDispose.family<RunPayslipsNotifier, CursorList<RunPayslip>, RunPayslipsQuery>(RunPayslipsNotifier.new);

/// One payslip with its lines.
final payslipDetailProvider = FutureProvider.autoDispose.family<PayslipDetail, String>((ref, id) => ref.watch(payrollRepositoryProvider).payslip(id));

/// Makes the payroll screens read the server again after a change to a payslip or a run (or a live-sync event).
void refreshPayroll(WidgetRef ref) {
  ref.invalidate(payrollOverviewProvider);
  ref.invalidate(payrollRunProvider);
  ref.invalidate(payrollRunsProvider);
  ref.invalidate(runPayslipsProvider);
  ref.invalidate(payslipDetailProvider);
}
