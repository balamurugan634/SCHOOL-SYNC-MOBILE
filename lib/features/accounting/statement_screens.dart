import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/json.dart' show isoDay;
import '../workspace/workspace.dart';
import 'accounting_export.dart';
import 'accounting_logic.dart';
import 'accounting_models.dart';
import 'accounting_period.dart';
import 'accounting_pickers.dart';
import 'accounting_providers.dart';
import 'accounting_repository.dart';
import 'accounting_routes.dart';
import 'accounting_widgets.dart';
import 'statement_widgets.dart';

// ── profit and loss ───────────────────────────────────────────────────────────────────────────

/// Income, expenses and the surplus of a period, with the groups folded to the main heads, a comparison with the previous period or the same
/// dates last year, and a tap on an account to open its ledger. View only.
class ProfitLossScreen extends StatelessWidget {
  const ProfitLossScreen({super.key, this.initialPeriod = const AccountingPeriod.thisYear()});
  final AccountingPeriod initialPeriod;

  @override
  Widget build(BuildContext context) => AccountingGate(child: _ProfitLossBody(initialPeriod));
}

class _ProfitLossBody extends ConsumerStatefulWidget {
  const _ProfitLossBody(this.initialPeriod);
  final AccountingPeriod initialPeriod;

  @override
  ConsumerState<_ProfitLossBody> createState() => _ProfitLossBodyState();
}

class _ProfitLossBodyState extends ConsumerState<_ProfitLossBody> {
  late AccountingPeriod _period = widget.initialPeriod;
  CompareMode _compare = CompareMode.none;

  /// Null until the person folds or opens something: then the starting point (the main heads) applies.
  Set<String>? _collapsed;

  StatementQuery get _query => (period: _period, compare: _compare);

  Future<void> _pickPeriod() async {
    final p = await showPeriodSheet(context, selected: _period);
    if (p != null && mounted) setState(() => _period = p);
  }

  Future<void> _refresh() async {
    ref.invalidate(profitLossProvider);
    try {
      await ref.read(profitLossProvider(_query).future);
    } catch (_) {}
  }

  Set<String> _startingFolds(ProfitLoss pl) => {for (final s in pl.sections) ...defaultCollapsed(displayRows(s))};

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(profitLossProvider(_query));
    final data = value.value;
    final access = AccountingAccess.of(ref.watch(staffMeProvider));
    return StaffFrame(
      title: 'Profit and loss',
      actions: [
        if (access.export)
          ExportAction(
            statement: ExportStatement.profitLoss,
            filters: {..._period.query, 'compare': ?_compare.wire},
            subtitle: periodTitle(_period, fiscalYear: data?.fiscalYear),
          ),
      ],
      headerExtra: Column(
        children: [
          PeriodBar(
            title: periodTitle(_period, fiscalYear: data?.fiscalYear),
            subtitle: periodSubtitle(_period, from: data?.from, to: data?.to),
            onTap: _pickPeriod,
          ),
          CompareChips(selected: _compare, onSelected: (m) => setState(() => _compare = m)),
        ],
      ),
      body: AsyncBody<ProfitLoss>(value: value, onRetry: _refresh, loading: const AccountingSkeleton(), data: _body),
    );
  }

  Widget _body(ProfitLoss pl) {
    final currency = ref.watch(currencyProvider);
    final t = context.tokens;
    final collapsed = _collapsed ?? _startingFolds(pl);
    void toggle(String id) => setState(() => _collapsed = toggled(collapsed, id));
    final income = pl.section('income'), expense = pl.section('expense');
    final cmp = pl.compareSurplusMinor;
    final folds = {for (final s in pl.sections) ...groupIds(displayRows(s))};
    final allFolded = folds.isNotEmpty && folds.every(collapsed.contains);
    return AppRefresh(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.huge),
        children: [
          StatRow(
            children: [
              StatTile(
                label: 'Income',
                value: formatMinor(income?.totalMinor ?? 0, currency: currency),
                icon: Icons.trending_up_rounded,
                color: t.success,
                caption: income?.compareTotalMinor == null ? null : 'Before ${formatMinor(income!.compareTotalMinor!, currency: currency)}',
              ),
              StatTile(
                label: 'Expenses',
                value: formatMinor(expense?.totalMinor ?? 0, currency: currency),
                icon: Icons.trending_down_rounded,
                color: t.warning,
                caption: expense?.compareTotalMinor == null ? null : 'Before ${formatMinor(expense!.compareTotalMinor!, currency: currency)}',
              ),
            ],
          ),
          const SizedBox(height: Gaps.sm),
          AppCard(
            tone: CardTone.tinted,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(surplusLabel(pl.surplusMinor), style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formatMinor(pl.surplusMinor, currency: currency),
                          style: figureStyle(context, size: 26, color: resultColor(context, pl.surplusMinor)),
                          maxLines: 1,
                        ),
                      ),
                      if (cmp != null)
                        Text(
                          'Before ${formatMinor(cmp, currency: currency)}  ·  ${changeText(pl.surplusMinor, cmp, currency: currency)}',
                          style: context.text.labelSmall?.copyWith(color: t.textSecondary),
                        ),
                    ],
                  ),
                ),
                Icon(pl.surplusMinor < 0 ? Icons.south_east_rounded : Icons.north_east_rounded, color: resultColor(context, pl.surplusMinor)),
              ],
            ),
          ),
          if (pl.hasCompare)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.sm),
              child: Text('Compared with ${rangeText(pl.compareFrom!, pl.compareTo!)}.', style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
            ),
          if (folds.isNotEmpty) FoldAllButton(allFolded: allFolded, onPressed: () => setState(() => _collapsed = allFolded ? <String>{} : {...folds})),
          for (final s in pl.sections) ...[
            const SizedBox(height: Gaps.sm),
            StatementSectionCard(
              section: s,
              currency: currency,
              collapsed: collapsed,
              onToggle: toggle,
              hasCompare: pl.hasCompare,
              onOpenAccount: (r) => context.push(AccountingRoutes.ledger(r.accountId, _period)),
            ),
          ],
        ],
      ),
    );
  }
}

// ── balance sheet ─────────────────────────────────────────────────────────────────────────────

/// Assets, liabilities and equity as on a date, with the check that assets equal liabilities plus equity, a comparison with a year ago or
/// the end of the previous year, and a tap on an account to open its ledger. View only.
class BalanceSheetScreen extends StatelessWidget {
  const BalanceSheetScreen({super.key});

  @override
  Widget build(BuildContext context) => const AccountingGate(child: _BalanceSheetBody());
}

class _BalanceSheetBody extends ConsumerStatefulWidget {
  const _BalanceSheetBody();

  @override
  ConsumerState<_BalanceSheetBody> createState() => _BalanceSheetBodyState();
}

class _BalanceSheetBodyState extends ConsumerState<_BalanceSheetBody> {
  /// Null = today.
  DateTime? _asOn;
  CompareMode _compare = CompareMode.none;
  Set<String>? _collapsed;

  BalanceSheetQuery get _query => (asOn: _asOn, compare: _compare);

  static String _compareLabel(CompareMode m) => switch (m) {
    CompareMode.none => 'No comparison',
    CompareMode.year => 'A year earlier',
    CompareMode.previous => 'End of last year',
  };

  Future<void> _pickDate() async {
    final c = await showAsOnSheet(context, selected: _asOn);
    if (c != null && mounted) setState(() => _asOn = c.asOn);
  }

  Future<void> _refresh() async {
    ref.invalidate(balanceSheetProvider);
    try {
      await ref.read(balanceSheetProvider(_query).future);
    } catch (_) {}
  }

  Set<String> _startingFolds(BalanceSheet bs) => {for (final s in bs.sections) ...defaultCollapsed(displayRows(s))};

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(balanceSheetProvider(_query));
    final data = value.value;
    final access = AccountingAccess.of(ref.watch(staffMeProvider));
    final shown = data?.asOn ?? _asOn ?? appNow();
    final filters = {if (_asOn != null) 'asOn': isoDay(_asOn!), 'compare': ?_compare.wire};
    return StaffFrame(
      title: 'Balance sheet',
      actions: [if (access.export) ExportAction(statement: ExportStatement.balanceSheet, filters: filters, subtitle: 'As on ${fmtFull(shown)}')],
      headerExtra: Column(
        children: [
          PeriodBar(label: 'Date', title: 'As on ${fmtFull(shown)}', subtitle: _asOn == null ? 'Today' : null, onTap: _pickDate),
          CompareChips(selected: _compare, onSelected: (m) => setState(() => _compare = m), modes: const [CompareMode.none, CompareMode.year, CompareMode.previous], labelOf: _compareLabel),
        ],
      ),
      body: AsyncBody<BalanceSheet>(value: value, onRetry: _refresh, loading: const AccountingSkeleton(), data: _body),
    );
  }

  Widget _body(BalanceSheet bs) {
    final currency = ref.watch(currencyProvider);
    final t = context.tokens;
    final check = balanceSheetCheck(bs);
    final collapsed = _collapsed ?? _startingFolds(bs);
    void toggle(String id) => setState(() => _collapsed = toggled(collapsed, id));
    final folds = {for (final s in bs.sections) ...groupIds(displayRows(s))};
    final allFolded = folds.isNotEmpty && folds.every(collapsed.contains);
    final ca = bs.compareAssetsMinor, cl = bs.compareLiabilitiesAndEquityMinor;
    return AppRefresh(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.huge),
        children: [
          SideBySide(
            leftLabel: 'Assets',
            left: formatMinor(bs.assetsMinor, currency: currency),
            leftCaption: ca == null ? null : 'Before ${formatMinor(ca, currency: currency)}',
            rightLabel: 'Liabilities and equity',
            right: formatMinor(bs.liabilitiesAndEquityMinor, currency: currency),
            rightCaption: cl == null ? null : 'Before ${formatMinor(cl, currency: currency)}',
            badge: BalanceBadge(check: check, okLabel: 'Balanced: assets equal liabilities and equity', failLabel: 'Assets and liabilities do not agree', currency: currency),
          ),
          if (bs.hasCompare)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.sm),
              child: Text('Compared with the balance sheet as on ${fmtFull(bs.compareAsOn!)}.', style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
            ),
          if (bs.surplusMinor != 0)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.sm),
              child: Text(
                'Equity includes the ${surplusLabel(bs.surplusMinor).toLowerCase()} of the year, ${formatMinor(bs.surplusMinor, currency: currency)}, not yet moved to reserves.',
                style: context.text.bodySmall?.copyWith(color: t.textSecondary),
              ),
            ),
          if (folds.isNotEmpty) FoldAllButton(allFolded: allFolded, onPressed: () => setState(() => _collapsed = allFolded ? <String>{} : {...folds})),
          for (final s in bs.sections) ...[
            const SizedBox(height: Gaps.sm),
            StatementSectionCard(
              section: s,
              currency: currency,
              collapsed: collapsed,
              onToggle: toggle,
              hasCompare: bs.hasCompare,
              onOpenAccount: (r) => context.push(AccountingRoutes.ledger(r.accountId)),
            ),
          ],
        ],
      ),
    );
  }
}
