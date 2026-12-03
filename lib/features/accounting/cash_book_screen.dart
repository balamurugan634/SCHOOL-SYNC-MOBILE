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

/// The cash and bank book of a period: the cash and bank accounts with their opening and closing balances, and day by day what came in, what
/// went out and what was left. A tap on an account opens its ledger. View only.
class CashBookScreen extends StatelessWidget {
  const CashBookScreen({super.key, this.initialPeriod = const AccountingPeriod.thisYear()});
  final AccountingPeriod initialPeriod;

  @override
  Widget build(BuildContext context) => AccountingGate(child: _CashBookBody(initialPeriod));
}

class _CashBookBody extends ConsumerStatefulWidget {
  const _CashBookBody(this.initialPeriod);
  final AccountingPeriod initialPeriod;

  @override
  ConsumerState<_CashBookBody> createState() => _CashBookBodyState();
}

class _CashBookBodyState extends ConsumerState<_CashBookBody> {
  late AccountingPeriod _period = widget.initialPeriod;
  String _kind = 'all';

  CashBookQuery get _query => (period: _period, kind: _kind);

  Future<void> _pickPeriod() async {
    final p = await showPeriodSheet(context, selected: _period);
    if (p != null && mounted) setState(() => _period = p);
  }

  Future<void> _refresh() async {
    ref.invalidate(cashBookProvider);
    try {
      await ref.read(cashBookProvider(_query).future);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(cashBookProvider(_query));
    final data = value.value;
    final access = AccountingAccess.of(ref.watch(staffMeProvider));
    return StaffFrame(
      title: 'Cash and bank book',
      actions: [
        if (access.export) ExportAction(statement: ExportStatement.cashBook, filters: {..._period.query, if (_kind != 'all') 'kind': _kind}, subtitle: periodTitle(_period)),
      ],
      headerExtra: Column(
        children: [
          PeriodBar(
            title: periodTitle(_period),
            subtitle: periodSubtitle(_period, from: data?.from, to: data?.to),
            onTap: _pickPeriod,
          ),
          FilterChips<String>(
            options: cashBookKinds,
            selected: _kind,
            onSelected: (k) => setState(() => _kind = k),
            labelOf: cashKindLabel,
            padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
          ),
        ],
      ),
      body: AsyncBody<CashBook>(
        value: value,
        onRetry: _refresh,
        loading: const AccountingSkeleton(),
        isEmpty: (d) => d.accounts.isEmpty,
        empty: const EmptyState(icon: Icons.account_balance_wallet_outlined, title: 'No cash or bank accounts', message: 'Cash and bank accounts appear here once the books have them.', compact: true),
        data: _body,
      ),
    );
  }

  Widget _body(CashBook book) {
    final currency = ref.watch(currencyProvider);
    final days = daysNewestFirst(book);
    return AppRefresh(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, 0),
            sliver: SliverList.list(
              children: [
                _CashSummary(book: book, currency: currency),
                const GroupLabel('Accounts'),
                RowGroup(
                  children: [for (final a in book.accounts) _AccountRow(account: a, currency: currency, onOpen: () => context.push(AccountingRoutes.ledger(a.id, _period)))],
                ),
                GroupLabel(
                  'Day by day',
                  trailing: Text(days.isEmpty ? '' : plural(days.length, 'day'), style: context.text.labelSmall?.copyWith(color: context.tokens.textTertiary)),
                ),
                if (days.isEmpty) const QuietCard('Nothing came in or went out in this period.', icon: Icons.inbox_outlined),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
            sliver: SliverList.builder(
              itemCount: days.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.only(bottom: Gaps.sm),
                child: _DayCard(day: days[i], currency: currency),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: Gaps.huge)),
        ],
      ),
    );
  }
}

/// Opening balance, receipts, payments and closing balance of the whole period.
class _CashSummary extends StatelessWidget {
  const _CashSummary({required this.book, required this.currency});
  final CashBook book;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    String m(int v) => formatMinor(v, currency: currency);
    return AppCard(
      tone: CardTone.tinted,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Closing balance', style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(m(book.closingMinor), style: figureStyle(context, size: 28), maxLines: 1),
          ),
          const SizedBox(height: Gaps.sm),
          FactRow('Opening balance', m(book.openingMinor)),
          FactRow('Received', '+ ${m(book.receiptsMinor)}', valueColor: t.success),
          FactRow('Paid out', '- ${m(book.paymentsMinor)}', valueColor: t.danger),
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.account, required this.currency, required this.onOpen});
  final CashAccount account;
  final String currency;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final a = account;
    final t = context.tokens;
    String m(int v) => formatMinor(v, currency: currency);
    return Semantics(
      button: true,
      label: '${a.name}, ${a.isBank ? 'bank' : 'cash'}, opening ${m(a.openingMinor)}, closing ${m(a.closingMinor)}. Show its statement',
      excludeSemantics: true,
      child: InkWell(
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.sm),
            child: Row(
              children: [
                IconTile(icon: a.isBank ? Icons.account_balance_outlined : Icons.payments_outlined, size: 36, iconSize: 20),
                const SizedBox(width: Gaps.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.name,
                        style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text('${a.code}  ·  was ${m(a.openingMinor)}', style: context.text.labelSmall?.copyWith(color: t.textTertiary)),
                    ],
                  ),
                ),
                const SizedBox(width: Gaps.sm),
                Text(m(a.closingMinor), style: moneyStyle(context)),
                Icon(Icons.chevron_right_rounded, color: t.textTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One day with a posting: what came in, what went out and what the balance was at the end of it.
class _DayCard extends StatelessWidget {
  const _DayCard({required this.day, required this.currency});
  final CashDay day;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    String m(int v) => formatMinor(v, currency: currency);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.md, Gaps.lg, Gaps.md),
      semanticLabel: '${fmtDay(day.date)}: received ${m(day.receiptsMinor)}, paid out ${m(day.paymentsMinor)}, balance ${m(day.closingMinor)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(fmtDay(day.date), style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              ),
              Text(m(day.closingMinor), style: moneyStyle(context, bold: true, base: context.text.titleSmall)),
            ],
          ),
          const SizedBox(height: Gaps.xs),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Received + ${m(day.receiptsMinor)}',
                  style: context.text.bodySmall?.copyWith(color: t.success, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
              Expanded(
                child: Text(
                  'Paid out - ${m(day.paymentsMinor)}',
                  textAlign: TextAlign.end,
                  style: context.text.bodySmall?.copyWith(color: t.danger, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
            ],
          ),
          Text('Balance at the end of the day', style: context.text.labelSmall?.copyWith(color: t.textTertiary)),
        ],
      ),
    );
  }
}
