import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../security/secure_scope.dart';
import '../workspace/staff_context.dart';
import '../workspace/staff_ui.dart';
import 'accounting_logic.dart';
import 'accounting_providers.dart';
import 'accounting_routes.dart';
import 'accounting_widgets.dart';

/// A card for the management home: cash and bank, what is owed, this year's surplus and whether the books balance. Shown only to people with
/// `ledger:view`, and only once the books are set up and have loaded (until then, or when they fail, nothing is drawn: it is a glance, not a
/// place for errors). No screenshots while it is on screen.
class AccountingHomeCard extends ConsumerWidget {
  const AccountingHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = AccountingAccess.of(ref.watch(staffMeProvider));
    if (!access.view) return const SizedBox.shrink();
    final o = ref.watch(accountingOverviewProvider).value;
    if (o == null || !o.setupDone) return const SizedBox.shrink();
    final t = context.tokens;
    final currency = ref.watch(currencyProvider);
    String m(int v) => formatMinor(v, currency: currency);
    final check = overviewCheck(o);
    return SecureScope(
      child: Padding(
        padding: const EdgeInsets.only(bottom: Gaps.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeadRow(title: 'Accounts', action: 'Open', onAction: () => context.push(AccountingRoutes.home)),
            AppCard(
              onTap: () => context.push(AccountingRoutes.home),
              semanticLabel:
                  'Accounts. Cash and bank ${m(o.cashAndBankMinor)}, owed to the school ${m(o.receivablesMinor)}, owed by the school ${m(o.payablesMinor)}, ${surplusLabel(o.surplusMinor).toLowerCase()} ${m(o.surplusMinor)}. ${check.ok ? 'Books balanced' : 'Books do not balance'}. Open',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Cash and bank', style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(m(o.cashAndBankMinor), style: figureStyle(context, size: 28), maxLines: 1),
                  ),
                  const SizedBox(height: Gaps.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _Figure('Owed to us', m(o.receivablesMinor))),
                      Expanded(child: _Figure('We owe', m(o.payablesMinor))),
                      Expanded(child: _Figure(surplusLabel(o.surplusMinor), m(o.surplusMinor), color: resultColor(context, o.surplusMinor))),
                    ],
                  ),
                  const SizedBox(height: Gaps.md),
                  Wrap(
                    spacing: Gaps.sm,
                    runSpacing: Gaps.xs,
                    children: [
                      BalanceBadge(check: check, okLabel: 'Books balanced', failLabel: 'Books do not balance', currency: currency),
                      if (o.unposted > 0) StatusChip('${o.unposted} not posted', tone: StatusTone.warning, icon: Icons.hourglass_empty_rounded),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, {this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: context.text.labelSmall?.copyWith(color: context.tokens.textSecondary)),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(value, style: moneyStyle(context, color: color), maxLines: 1),
      ),
    ],
  );
}

/// The "Accounts" row of the management More tab. Callers show it only when `AccountingAccess.of(me).view`.
class AccountingMoreRow extends StatelessWidget {
  const AccountingMoreRow({super.key});

  @override
  Widget build(BuildContext context) =>
      ListRow(title: 'Accounts', subtitle: 'Cash, trial balance, profit and loss, balance sheet', leading: Icons.menu_book_outlined, onTap: () => context.push(AccountingRoutes.home));
}
