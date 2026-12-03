import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../workspace/workspace.dart';
import 'accounting_logic.dart';
import 'accounting_models.dart';
import 'accounting_providers.dart';
import 'accounting_routes.dart';
import 'accounting_widgets.dart';

/// The chart of accounts as a tree with the balance of every account as on today (a group carries the total of what is inside it). Groups fold;
/// a tap on an account opens its ledger. View only: accounts are added and changed on the website.
class ChartScreen extends StatelessWidget {
  const ChartScreen({super.key});

  @override
  Widget build(BuildContext context) => const AccountingGate(child: _ChartBody());
}

class _ChartBody extends ConsumerStatefulWidget {
  const _ChartBody();

  @override
  ConsumerState<_ChartBody> createState() => _ChartBodyState();
}

class _ChartBodyState extends ConsumerState<_ChartBody> {
  /// Null until the person folds or opens something: then the starting point (the main heads) applies.
  Set<String>? _collapsed;

  Future<void> _refresh() async {
    ref.invalidate(chartProvider);
    try {
      await ref.read(chartProvider.future);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(chartProvider);
    return StaffFrame(
      title: 'Chart of accounts',
      body: AsyncBody<ChartOfAccounts>(value: value, onRetry: _refresh, loading: const AccountingSkeleton(), isEmpty: (d) => d.accounts.isEmpty, empty: const NotSetUpState(), data: _body),
    );
  }

  /// The tree split into one card per top-level account (Assets, Liabilities, ...).
  static List<List<ChartRow>> _byRoot(List<ChartRow> rows) {
    final out = <List<ChartRow>>[];
    for (final r in rows) {
      if (r.level == 0 || out.isEmpty) {
        out.add([r]);
      } else {
        out.last.add(r);
      }
    }
    return out;
  }

  Widget _body(ChartOfAccounts chart) {
    final currency = ref.watch(currencyProvider);
    final tree = buildChart(chart.accounts);
    final collapsed = _collapsed ?? defaultCollapsed(tree);
    void toggle(String id) => setState(() => _collapsed = toggled(collapsed, id));
    final folds = groupIds(tree);
    final allFolded = folds.isNotEmpty && folds.every(collapsed.contains);
    final roots = _byRoot(tree);
    return AppRefresh(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, 0),
            sliver: SliverList.list(
              children: [
                Text(
                  chart.asOn == null ? 'Balances as on today. Tap an account for its statement.' : 'Balances as on ${fmtFull(chart.asOn!)}. Tap an account for its statement.',
                  style: context.text.bodySmall?.copyWith(color: context.tokens.textSecondary),
                ),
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
                          _ChartLine(
                            row: r,
                            currency: currency,
                            expanded: !collapsed.contains(r.treeId),
                            hidden: r.isGroup ? hiddenUnder(all, r.treeId) : 0,
                            onToggle: () => toggle(r.treeId),
                            onOpen: () => context.push(AccountingRoutes.ledger(r.account.id)),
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

/// One account of the chart: name, code and kind, and its balance with the side it is on.
class _ChartLine extends StatelessWidget {
  const _ChartLine({required this.row, required this.currency, required this.expanded, required this.hidden, required this.onToggle, required this.onOpen});
  final ChartRow row;
  final String currency;
  final bool expanded;
  final int hidden;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final a = row.account;
    final balance = a.balanceMinor == null ? null : balanceText(a.balanceMinor!, currency: currency);
    final note = [
      if (a.isGroup && !expanded && hidden > 0) plural(hidden, 'account') else if (!a.isGroup) accountTypeLabel(a.accountType),
      if (!a.isActive) 'Switched off',
    ].where((e) => e.isNotEmpty).join('  ·  ');
    return TreeRowFrame(
      level: row.level,
      isGroup: a.isGroup,
      expanded: expanded,
      onToggle: onToggle,
      onOpen: onOpen,
      tint: row.level == 0,
      semanticLabel: [a.name, 'code ${a.code}', if (note.isNotEmpty) note, ?balance, if (a.isGroup) (expanded ? 'open' : 'folded')].join(', '),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: AccountTitle(name: a.name, code: a.code, note: note.isEmpty ? null : note, bold: a.isGroup),
          ),
          const SizedBox(width: Gaps.sm),
          if (balance != null) Text(balance, style: moneyStyle(context, bold: a.isGroup)),
        ],
      ),
    );
  }
}
