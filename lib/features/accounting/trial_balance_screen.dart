import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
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

/// The trial balance of a period: every account's opening balance, debits, credits and closing balance, with the check that the debit and
/// credit totals match. Groups fold to their subtotal; a tap on an account opens its ledger. View only.
class TrialBalanceScreen extends StatelessWidget {
  const TrialBalanceScreen({super.key, this.initialPeriod = const AccountingPeriod.thisYear()});
  final AccountingPeriod initialPeriod;

  @override
  Widget build(BuildContext context) => AccountingGate(child: _TrialBalanceBody(initialPeriod));
}

class _TrialBalanceBody extends ConsumerStatefulWidget {
  const _TrialBalanceBody(this.initialPeriod);
  final AccountingPeriod initialPeriod;

  @override
  ConsumerState<_TrialBalanceBody> createState() => _TrialBalanceBodyState();
}

class _TrialBalanceBodyState extends ConsumerState<_TrialBalanceBody> {
  late AccountingPeriod _period = widget.initialPeriod;

  /// Null until the person folds or opens something: then the starting point (the main heads) applies.
  Set<String>? _collapsed;

  Future<void> _pickPeriod() async {
    final p = await showPeriodSheet(context, selected: _period);
    if (p != null && mounted) setState(() => _period = p);
  }

  Future<void> _refresh() async {
    ref.invalidate(trialBalanceProvider);
    try {
      await ref.read(trialBalanceProvider(_period).future);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(trialBalanceProvider(_period));
    final data = value.value;
    final access = AccountingAccess.of(ref.watch(staffMeProvider));
    return StaffFrame(
      title: 'Trial balance',
      actions: [
        if (access.export)
          ExportAction(
            statement: ExportStatement.trialBalance,
            filters: _period.query,
            subtitle: periodTitle(_period, fiscalYear: data?.fiscalYear),
          ),
      ],
      headerExtra: PeriodBar(
        title: periodTitle(_period, fiscalYear: data?.fiscalYear),
        subtitle: periodSubtitle(_period, from: data?.from, to: data?.to),
        onTap: _pickPeriod,
      ),
      body: AsyncBody<TrialBalance>(
        value: value,
        onRetry: _refresh,
        loading: const AccountingSkeleton(),
        isEmpty: (d) => d.rows.isEmpty,
        empty: const EmptyState(illo: Illo.emptyGeneric, title: 'No postings in this period', message: 'Choose another period to see the trial balance.', compact: true),
        data: _body,
      ),
    );
  }

  /// The rows split into one card per top-level account (Assets, Liabilities, ...).
  static List<List<TrialBalanceRow>> _byRoot(List<TrialBalanceRow> rows) {
    final out = <List<TrialBalanceRow>>[];
    for (final r in rows) {
      if (r.level == 0 || out.isEmpty) {
        out.add([r]);
      } else {
        out.last.add(r);
      }
    }
    return out;
  }

  Widget _body(TrialBalance tb) {
    final currency = ref.watch(currencyProvider);
    final collapsed = _collapsed ?? defaultCollapsed(tb.rows);
    void toggle(String id) => setState(() => _collapsed = toggled(collapsed, id));
    final folds = groupIds(tb.rows);
    final allFolded = folds.isNotEmpty && folds.every(collapsed.contains);
    final roots = _byRoot(tb.rows);
    return AppRefresh(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, 0),
            sliver: SliverList.list(
              children: [
                _TotalsCard(tb: tb, currency: currency),
                if (folds.isNotEmpty) FoldAllButton(allFolded: allFolded, onPressed: () => setState(() => _collapsed = allFolded ? <String>{} : {...folds})),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
            sliver: SliverList.builder(
              itemCount: roots.length,
              itemBuilder: (context, i) {
                final all = roots[i];
                final rows = visibleRows(all, collapsed);
                return Padding(
                  padding: const EdgeInsets.only(bottom: Gaps.sm),
                  child: AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final (j, r) in rows.indexed) ...[
                          if (j > 0) const Divider(height: 1),
                          _TrialRow(
                            row: r,
                            currency: currency,
                            expanded: !collapsed.contains(r.accountId),
                            hidden: r.isGroup ? hiddenUnder(all, r.accountId) : 0,
                            onToggle: () => toggle(r.accountId),
                            onOpen: () => context.push(AccountingRoutes.ledger(r.accountId, _period)),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: Gaps.huge)),
        ],
      ),
    );
  }
}

/// The totals of the three columns with the verdict: they must match.
class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.tb, required this.currency});
  final TrialBalance tb;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final check = trialBalanceCheck(tb);
    final x = tb.totals;
    String m(int v) => formatMinor(v, currency: currency);
    Widget line(String label, int debit, int credit) {
      final style = moneyStyle(context, base: context.text.bodyMedium);
      return Semantics(
        container: true,
        label: '$label: debit ${m(debit)}, credit ${m(credit)}',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(label, style: context.text.bodyMedium?.copyWith(color: t.textSecondary)),
              ),
              Expanded(
                flex: 4,
                child: Text(m(debit), textAlign: TextAlign.end, style: style),
              ),
              const SizedBox(width: Gaps.sm),
              Expanded(
                flex: 4,
                child: Text(m(credit), textAlign: TextAlign.end, style: style),
              ),
            ],
          ),
        ),
      );
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Totals', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: Gaps.xs),
          Row(
            children: [
              const Expanded(flex: 3, child: SizedBox.shrink()),
              Expanded(
                flex: 4,
                child: Text(
                  'Debit',
                  textAlign: TextAlign.end,
                  style: context.text.labelMedium?.copyWith(color: t.textTertiary),
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Expanded(
                flex: 4,
                child: Text(
                  'Credit',
                  textAlign: TextAlign.end,
                  style: context.text.labelMedium?.copyWith(color: t.textTertiary),
                ),
              ),
            ],
          ),
          line('Opening', x.openingDebitMinor, x.openingCreditMinor),
          line('This period', x.periodDebitMinor, x.periodCreditMinor),
          line('Closing', x.closingDebitMinor, x.closingCreditMinor),
          const SizedBox(height: Gaps.sm),
          BalanceBadge(check: check, okLabel: 'Totals match', failLabel: 'Totals do not match', currency: currency),
        ],
      ),
    );
  }
}

/// One account or group of the trial balance: the name and the closing balance, and under it the opening balance and the period's debits and credits.
class _TrialRow extends StatelessWidget {
  const _TrialRow({required this.row, required this.currency, required this.expanded, required this.hidden, required this.onToggle, required this.onOpen});
  final TrialBalanceRow row;
  final String currency;
  final bool expanded;
  final int hidden;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final closing = balanceText(r.closingMinor, currency: currency);
    final opening = balanceText(r.openingMinor, currency: currency);
    final debit = columnText(r.periodDebitMinor, currency: currency);
    final credit = columnText(r.periodCreditMinor, currency: currency);
    // an open group shows only its name and subtotal: its accounts carry the detail
    final detail = !r.isGroup || !expanded;
    return TreeRowFrame(
      level: r.level,
      isGroup: r.isGroup,
      expanded: expanded,
      onToggle: onToggle,
      onOpen: onOpen,
      semanticLabel: '${r.name}, code ${r.code}, closing $closing, opening $opening, debits $debit, credits $credit${r.isGroup ? (expanded ? ', open' : ', folded') : ''}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AccountTitle(name: r.name, code: r.code, note: r.isGroup && !expanded && hidden > 0 ? plural(hidden, 'account') : null, bold: r.isGroup),
              ),
              const SizedBox(width: Gaps.sm),
              Text(closing, style: moneyStyle(context, bold: r.isGroup)),
            ],
          ),
          if (detail)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(spacing: Gaps.md, runSpacing: 2, children: [MiniFigure('Opening', opening), MiniFigure('Debit', debit), MiniFigure('Credit', credit)]),
            ),
        ],
      ),
    );
  }
}
