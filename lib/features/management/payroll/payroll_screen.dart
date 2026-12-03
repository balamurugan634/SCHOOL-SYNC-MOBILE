import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/paged.dart';
import '../../../core/util/format.dart';
import '../../../core/util/payroll_format.dart';
import '../../../data/models/payroll/payroll_run.dart';
import '../../../data/repositories/payroll_repository.dart';
import '../../security/secure_scope.dart';
import '../../workspace/workspace.dart';
import 'payroll_logic.dart';
import 'payroll_providers.dart';
import 'payroll_sheets.dart';
import 'payroll_widgets.dart';
import 'payslip_sheet.dart';

/// Payroll for the accountant, principal and administrator: pick a month, then Prepare, Review, Approve and Pay it. The setup screens
/// (salary components, structures, each person's salary) stay on the website; this is the monthly flow.
class PayrollScreen extends StatelessWidget {
  const PayrollScreen({super.key});

  @override
  Widget build(BuildContext context) => const SecureScope(
    // Nothing is asked of the server until the gate has let the person in.
    child: FeatureGate(label: 'Payroll', anyPermission: ['payroll:view'], child: _PayrollBody()),
  );
}

class _PayrollBody extends ConsumerStatefulWidget {
  const _PayrollBody();

  @override
  ConsumerState<_PayrollBody> createState() => _PayrollBodyState();
}

class _PayrollBodyState extends ConsumerState<_PayrollBody> {
  final DateTime _now = appNow();
  late DateTime _month = DateTime(_now.year, _now.month);
  final _search = TextEditingController();
  Timer? _debounce;
  String _q = '';
  SlipStatus? _status;

  /// A run action (prepare, approve, pay ...) is being sent.
  bool _busy = false;

  /// Payslips whose loss of pay is being saved.
  final Set<String> _saving = {};

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _setMonth(DateTime m) {
    if (m == _month) return;
    _debounce?.cancel();
    _search.clear();
    setState(() {
      _month = DateTime(m.year, m.month);
      _q = '';
      _status = null;
    });
  }

  Future<void> _pickMonth() async {
    final m = await showMonthSheet(context, selected: _month, now: _now);
    if (m != null && mounted) _setMonth(m);
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted && text.trim() != _q) setState(() => _q = text.trim());
    });
  }

  Future<void> _refresh() async {
    refreshPayroll(ref);
    try {
      await ref.read(payrollOverviewProvider(_month).future);
    } catch (_) {}
  }

  // ── run actions ───────────────────────────────────────────────────────────────────────────

  /// Runs one write for the month, then reads the server again whatever happened (a stale screen is the usual reason for a refusal).
  Future<bool> _write(Future<void> Function() action, {String? success}) async {
    setState(() => _busy = true);
    final ok = await runWrite(context, ref, action, success: success);
    if (mounted) refreshPayroll(ref);
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  Future<void> _onAction(PayrollAction a, PayrollOverview o, PayrollRunDetail? run) async {
    final repo = ref.read(payrollRepositoryProvider);
    final name = monthTitle(_month);
    final first = name.split(' ').first;
    switch (a) {
      case PayrollAction.prepare:
        final ok = await confirmAction(
          context,
          title: 'Prepare payroll for $name?',
          message: 'This creates a draft payslip for every staff member with a salary, using $first\'s staff attendance for loss of pay days. Nothing is approved or paid yet, and you can prepare it again before approving.',
          confirmLabel: 'Prepare payroll',
        );
        if (ok && mounted) await _write(() async => repo.createRun(_month), success: 'Payroll for $first is ready to review.');
      case PayrollAction.regenerate:
        final keep = await askKeepEdits(context, monthName: first);
        if (keep != null && mounted) await _write(() async => repo.createRun(_month, keepEdits: keep), success: 'Payroll for $first was prepared again.');
      case PayrollAction.approve:
        if (run == null) return;
        final held = run.cards.byStatus.held;
        final ok = await confirmAction(
          context,
          title: 'Approve ${plural(run.cards.byStatus.draft, 'payslip')} for $name?',
          message:
              'Approved payslips can no longer be edited. ${held > 0 ? '$held on hold ${held == 1 ? 'stays' : 'stay'} on hold. ' : ''}You can reopen the payroll for changes until a salary is marked as paid.',
          confirmLabel: 'Approve',
        );
        if (ok && mounted) await _write(() async => repo.approve(run.id), success: 'Payroll approved. Download the bank advice, then mark it as paid.');
      case PayrollAction.reopen:
        if (run == null) return;
        final ok = await confirmAction(
          context,
          title: 'Reopen this payroll for changes?',
          message: 'The approved payslips go back to draft, so you can change loss of pay days or prepare it again. You will need to approve it again.',
          confirmLabel: 'Reopen payroll',
        );
        if (ok && mounted) await _write(() async => repo.reopen(run.id), success: 'Payroll reopened.');
      case PayrollAction.pay:
        if (run == null) return;
        final n = run.cards.byStatus.approved;
        final held = run.cards.byStatus.held;
        final input = await showPaySheet(
          context,
          title: 'Mark ${plural(n, 'payslip')} as paid?',
          message: 'Each staff member gets a notification that the salary for $first has been paid (without the amount).${held > 0 ? ' $held on hold ${held == 1 ? 'is' : 'are'} not paid.' : ''}',
        );
        if (input == null || !mounted) return;
        PayResult? result;
        final ok = await _write(() async => result = await repo.pay(run.id, mode: input.mode, paidOn: input.paidOn, reference: input.reference));
        if (ok && mounted && result != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${plural(result!.paid, 'salary', 'salaries')} marked as paid.')));
      case PayrollAction.delete:
        if (run == null) return;
        final ok = await confirmAction(
          context,
          title: 'Delete the draft payroll for $name?',
          message: 'Its payslips are removed. Salaries, attendance and adjustments are not touched, and you can prepare the payroll again.',
          confirmLabel: 'Delete draft',
          destructive: true,
        );
        if (ok && mounted) await _write(() async => repo.deleteRun(run.id), success: 'Draft deleted.');
      case PayrollAction.nextMonth:
        _setMonth(addMonths(_month, 1));
      case PayrollAction.download:
        if (run == null) return;
        final access = PayrollAccess.of(ref.read(staffMeProvider));
        await showExportSheet(context, runId: run.id, month: _month, payslips: access.export && run.headcount > 0, bankAdvice: access.export && run.status != RunStatus.draft);
    }
  }

  // ── inline loss of pay ────────────────────────────────────────────────────────────────────

  /// Applies [change] to the loaded list of [key] when it is still on screen (it can be gone if the filter changed meanwhile).
  void _patchList(RunPayslipsQuery key, void Function(RunPayslipsNotifier n) change) {
    if (!ref.exists(runPayslipsProvider(key))) return;
    try {
      change(ref.read(runPayslipsProvider(key).notifier));
    } catch (_) {
      // the list was disposed while the answer was on its way: the next read gets the server's version anyway
    }
  }

  Future<void> _changeLop(RunPayslipsQuery key, RunPayslip p, double days) async {
    final repo = ref.read(payrollRepositoryProvider);
    setState(() => _saving.add(p.id));
    _patchList(key, (n) => n.replace(p.withLopDays(days)));
    final ok = await runWrite(context, ref, () async {
      final saved = await repo.editPayslip(p.id, lopDays: days);
      _patchList(key, (n) => n.replace(saved.asListItem));
    });
    if (!ok) _patchList(key, (n) => n.replace(p));
    if (!mounted) return;
    // the figures of the run (net pay, loss of pay) changed too
    ref.invalidate(payrollRunProvider(p.runId));
    ref.invalidate(payrollOverviewProvider(_month));
    ref.invalidate(payslipDetailProvider(p.id));
    setState(() => _saving.remove(p.id));
  }

  // ── build ─────────────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(payrollOverviewProvider(_month));
    return StaffFrame(
      title: 'Payroll',
      headerExtra: MonthStepper(month: _month, now: _now, onChanged: _setMonth, onPick: _pickMonth),
      body: AsyncBody<PayrollOverview>(value: overview, onRetry: _refresh, loading: const _PayrollSkeleton(), data: _body),
    );
  }

  Widget _body(PayrollOverview o) {
    final currency = ref.watch(currencyProvider);
    final access = PayrollAccess.of(ref.watch(staffMeProvider));
    final readOnly = ref.watch(readOnlyProvider);
    final runId = o.run?.id;
    final runAsync = runId == null ? null : ref.watch(payrollRunProvider(runId));
    final run = runAsync?.value;
    final actions = runActions(access: access, overview: o, run: run, futureMonth: isFutureMonth(_month, _now));
    final listKey = runId == null ? null : (runId: runId, q: _q, status: _status);
    final list = listKey == null ? null : ref.watch(runPayslipsProvider(listKey));

    final notReady = !o.setupDone && o.run == null;
    final head = <Widget>[
      const ReadOnlyBanner(),
      if (notReady)
        const EmptyState(icon: Icons.settings_suggest_outlined, title: 'Payroll is not set up yet', message: 'On the website, open HRMS / Payroll, add the standard salary template and set each staff member\'s salary. Then prepare the month here.', compact: true)
      else
        RunPanel(month: _month, overview: o, run: run, actions: readOnly ? const RunActions() : actions, busy: _busy, onAction: (a) => _onAction(a, o, run)),
      if (runAsync != null) ...[
        const SizedBox(height: Gaps.md),
        if (run != null)
          RunSummary(run: run, currency: currency)
        else if (runAsync.hasError)
          ErrorState(error: runAsync.error!, compact: true, onRetry: () => ref.invalidate(payrollRunProvider(runId!)))
        else
          const ShimmerScope(child: Column(children: [SkeletonCard(lines: 1), SizedBox(height: Gaps.sm), SkeletonCard(lines: 1), SizedBox(height: Gaps.sm), SkeletonCard(lines: 1)])),
      ],
      if (run != null && run.status != RunStatus.paid && run.issues.isNotEmpty) ...[
        const SizedBox(height: Gaps.md),
        IssuesCard(
          issues: run.issues,
          onShowHeld: () => setState(() => _status = SlipStatus.held),
          onPrepareAgain: actions.regenerate && !readOnly ? () => _onAction(PayrollAction.regenerate, o, run) : null,
        ),
      ],
      if (runId != null) ...[
        const GroupLabel('Payslips'),
        AppSearchField(controller: _search, hint: 'Search name or employee ID', onChanged: _onSearch),
        const SizedBox(height: Gaps.xs),
        FilterChips<SlipStatus?>(options: payslipFilters, selected: _status, onSelected: (s) => setState(() => _status = s), labelOf: payslipFilterLabel, padding: EdgeInsets.zero),
        const SizedBox(height: Gaps.xs),
      ],
    ];

    final items = list?.value?.items ?? const <RunPayslip>[];
    return AppRefresh(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0), sliver: SliverList.list(children: head)),
          if (list != null) ...[
            if (list.hasValue && items.isEmpty)
              SliverToBoxAdapter(child: _EmptyList(filtered: _q.isNotEmpty || _status != null))
            else if (list.hasValue)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
                sliver: SliverList.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final p = items[i];
                    final editable = !readOnly && canEditPayslip(access: access, runStatus: o.run!.status, status: p.status);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: Gaps.sm),
                      child: RunPayslipTile(payslip: p, currency: currency, editable: editable, saving: _saving.contains(p.id), onOpen: () => showPayslipSheet(context, payslip: p), onLopChanged: (days) => _changeLop(listKey!, p, days)),
                    );
                  },
                ),
              )
            else if (list.hasError)
              SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.symmetric(horizontal: Gaps.page), child: ErrorState(error: list.error!, compact: true, onRetry: () => ref.invalidate(runPayslipsProvider(listKey!)))))
            else
              const SliverPadding(padding: EdgeInsets.symmetric(horizontal: Gaps.page), sliver: SliverToBoxAdapter(child: ShimmerScope(child: Column(children: [SkeletonCard(lines: 2), SizedBox(height: Gaps.sm), SkeletonCard(lines: 2)])))),
            if (list.hasValue) SliverToBoxAdapter(child: CursorFooter(list: list.requireValue, onMore: () => ref.read(runPayslipsProvider(listKey!).notifier).loadMore())),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: Gaps.huge)),
        ],
      ),
    );
  }
}

class _EmptyList extends StatelessWidget {
  const _EmptyList({required this.filtered});
  final bool filtered;

  @override
  Widget build(BuildContext context) => filtered
      ? const EmptyState(illo: Illo.noResults, title: 'No payslips match', message: 'Try another name or clear the filter.', compact: true)
      : const EmptyState(illo: Illo.emptyGeneric, title: 'No payslips in this payroll', message: 'Staff without a salary are left out. Set their salaries on the website, then prepare the payroll again.', compact: true);
}

class _PayrollSkeleton extends StatelessWidget {
  const _PayrollSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        child: Column(children: [SkeletonCard(lines: 4), SizedBox(height: Gaps.md), SkeletonCard(lines: 1), SizedBox(height: Gaps.sm), SkeletonCard(lines: 1), SizedBox(height: Gaps.sm), SkeletonCard(lines: 2)]),
      ),
    ),
  );
}
