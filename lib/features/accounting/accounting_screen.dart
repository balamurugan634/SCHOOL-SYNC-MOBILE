import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../core/util/payroll_format.dart' show monthShort;
import '../management/charts/hbars.dart';
import '../workspace/workspace.dart';
import 'accounting_logic.dart';
import 'accounting_models.dart';
import 'accounting_providers.dart';
import 'accounting_routes.dart';
import 'accounting_widgets.dart';

/// The accounts at a glance for management: cash and bank, what is owed to the school and by it, this year's income, expenses and surplus,
/// whether the books balance, and the way to every statement. View only: the books are kept on the website.
class AccountingScreen extends StatelessWidget {
  const AccountingScreen({super.key});

  @override
  Widget build(BuildContext context) => const AccountingGate(child: _AccountingBody());
}

class _AccountingBody extends ConsumerWidget {
  const _AccountingBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(accountingOverviewProvider);
    Future<void> refresh() async {
      ref.invalidate(accountingOverviewProvider);
      try {
        await ref.read(accountingOverviewProvider.future);
      } catch (_) {}
    }

    return StaffFrame(
      title: 'Accounts',
      body: AsyncBody<AccountingOverview>(
        value: value,
        onRetry: refresh,
        loading: const AccountingSkeleton(cards: 4),
        data: (o) => AppRefresh(onRefresh: refresh, child: _Overview(o)),
      ),
    );
  }
}

class _Overview extends ConsumerWidget {
  const _Overview(this.o);
  final AccountingOverview o;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final currency = ref.watch(currencyProvider);
    String m(int v) => formatMinor(v, currency: currency);
    if (!o.setupDone) return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(Gaps.page), children: const [NotSetUpState()]);

    final check = overviewCheck(o);
    final months = o.monthly.length > 6 ? o.monthly.sublist(o.monthly.length - 6) : o.monthly;
    final peak = monthlyPeak(months).toDouble();
    final year = o.fiscalYear == null ? 'this year' : fiscalYearLabel(o.fiscalYear!.name);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
      children: [
        AppCard(
          tone: CardTone.tinted,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Cash and bank', style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(m(o.cashAndBankMinor), style: figureStyle(context, size: 32), maxLines: 1),
              ),
              const SizedBox(height: Gaps.xs),
              Text('Cash ${m(o.cashMinor)}  ·  Bank ${m(o.bankMinor)}', style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
              const SizedBox(height: Gaps.md),
              Wrap(
                spacing: Gaps.sm,
                runSpacing: Gaps.xs,
                children: [
                  BalanceBadge(check: check, okLabel: 'Books balanced', failLabel: 'Books do not balance', currency: currency),
                  if (o.unposted > 0) StatusChip('${o.unposted} not posted yet', tone: StatusTone.warning, icon: Icons.hourglass_empty_rounded),
                  if (o.sync.importing) const StatusChip('Importing history', tone: StatusTone.info, icon: Icons.sync_rounded),
                ],
              ),
            ],
          ),
        ),
        if (o.sync.importing)
          const Padding(
            padding: EdgeInsets.only(top: Gaps.sm),
            child: InfoBanner(tone: BannerTone.info, message: 'The school\'s earlier records are still being brought into the books. The figures change until that finishes.'),
          ),
        if (o.unposted > 0)
          Padding(
            padding: const EdgeInsets.only(top: Gaps.sm),
            child: InfoBanner(tone: BannerTone.warning, message: '${plural(o.unposted, 'record')} could not be posted to the books. They are fixed on the website, under Accounting.'),
          ),
        if (!o.receivable.ok)
          Padding(
            padding: const EdgeInsets.only(top: Gaps.sm),
            child: InfoBanner(
              tone: BannerTone.warning,
              message: 'Fees receivable in the books (${m(o.receivable.ledgerMinor)}) differ from the fee module (${m(o.receivable.feesModuleMinor)}) by ${m(o.receivable.differenceMinor.abs())}.',
            ),
          ),
        const SizedBox(height: Gaps.md),
        StatRow(
          children: [
            StatTile(label: 'Owed to the school', value: m(o.receivablesMinor), icon: Icons.south_west_rounded, color: t.chart[0], caption: 'Receivables'),
            StatTile(label: 'Owed by the school', value: m(o.payablesMinor), icon: Icons.north_east_rounded, color: t.chart[3], caption: 'Payables'),
          ],
        ),
        SectionHeadRow(title: 'Income and expenses, $year', action: 'Open', onAction: () => context.push(AccountingRoutes.profitLoss)),
        AppCard(
          onTap: () => context.push(AccountingRoutes.profitLoss),
          semanticLabel: 'Income ${m(o.incomeMinor)}, expenses ${m(o.expenseMinor)}, ${surplusLabel(o.surplusMinor).toLowerCase()} ${m(o.surplusMinor)}. Open profit and loss',
          child: Column(
            children: [
              FactRow('Income', m(o.incomeMinor)),
              FactRow('Expenses', m(o.expenseMinor)),
              const Divider(height: Gaps.lg),
              FactRow(surplusLabel(o.surplusMinor), m(o.surplusMinor), bold: true, valueColor: resultColor(context, o.surplusMinor)),
            ],
          ),
        ),
        if (months.isNotEmpty && peak > 0) ...[
          const SectionHeadRow(title: 'Month by month'),
          AppCard(
            child: HorizontalBars(
              max: peak,
              items: [
                for (final mo in months) ...[
                  BarItem(label: '${monthShort(mo.month)} income', value: mo.incomeMinor.toDouble(), text: m(mo.incomeMinor), color: t.chart[0]),
                  BarItem(label: '${monthShort(mo.month)} expenses', value: mo.expenseMinor.toDouble(), text: m(mo.expenseMinor), color: t.chart[1]),
                ],
              ],
            ),
          ),
        ],
        if (o.topExpenses.isNotEmpty) ...[
          const SectionHeadRow(title: 'Where the money went'),
          AppCard(
            child: HorizontalBars(
              items: [for (final e in o.topExpenses) BarItem(label: e.name, value: e.amountMinor.toDouble(), text: m(e.amountMinor))],
            ),
          ),
        ],
        const GroupLabel('Statements'),
        RowGroup(
          children: [
            ListRow(title: 'Trial balance', subtitle: 'Every account, and whether debits match credits', leading: Icons.balance_rounded, onTap: () => context.push(AccountingRoutes.trialBalance)),
            ListRow(title: 'Profit and loss', subtitle: 'Income, expenses and the surplus of a period', leading: Icons.trending_up_rounded, onTap: () => context.push(AccountingRoutes.profitLoss)),
            ListRow(title: 'Balance sheet', subtitle: 'Assets, liabilities and equity as on a date', leading: Icons.description_outlined, onTap: () => context.push(AccountingRoutes.balanceSheet)),
            ListRow(
              title: 'Chart of accounts',
              subtitle: 'Every account with its balance. Tap one for its ledger',
              leading: Icons.account_tree_outlined,
              onTap: () => context.push(AccountingRoutes.chart),
            ),
            ListRow(
              title: 'Cash and bank book',
              subtitle: 'What came in and went out, day by day',
              leading: Icons.account_balance_wallet_outlined,
              onTap: () => context.push(AccountingRoutes.cashBook),
            ),
          ],
        ),
      ],
    );
  }
}
