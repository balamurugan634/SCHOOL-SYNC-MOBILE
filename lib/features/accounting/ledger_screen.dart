import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import 'accounting_widgets.dart';
import 'voucher_sheet.dart';

/// The statement of one account: the opening balance, every line of the period with a running balance, the totals and the closing balance.
/// Lines load a page at a time; a tap on a line shows its voucher. A group shows every line of the accounts inside it. View only.
class LedgerScreen extends StatelessWidget {
  const LedgerScreen({super.key, required this.accountId, this.initialPeriod = const AccountingPeriod.thisYear()});
  final String accountId;
  final AccountingPeriod initialPeriod;

  @override
  Widget build(BuildContext context) => AccountingGate(child: _LedgerBody(accountId, initialPeriod));
}

class _LedgerBody extends ConsumerStatefulWidget {
  const _LedgerBody(this.accountId, this.initialPeriod);
  final String accountId;
  final AccountingPeriod initialPeriod;

  @override
  ConsumerState<_LedgerBody> createState() => _LedgerBodyState();
}

class _LedgerBodyState extends ConsumerState<_LedgerBody> {
  late AccountingPeriod _period = widget.initialPeriod;

  LedgerQuery get _query => (accountId: widget.accountId, period: _period);

  Future<void> _pickPeriod() async {
    final p = await showPeriodSheet(context, selected: _period);
    if (p != null && mounted) setState(() => _period = p);
  }

  Future<void> _refresh() async {
    ref.invalidate(ledgerProvider);
    try {
      await ref.read(ledgerProvider(_query).future);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(ledgerProvider(_query));
    final head = value.value?.head;
    final access = AccountingAccess.of(ref.watch(staffMeProvider));
    return StaffFrame(
      title: head?.account.name ?? 'Ledger',
      actions: [
        if (access.export) ExportAction(statement: ExportStatement.ledger, filters: {'accountId': widget.accountId, ..._period.query}, subtitle: head?.account.name),
      ],
      headerExtra: PeriodBar(
        title: periodTitle(_period),
        subtitle: periodSubtitle(_period, from: head?.from, to: head?.to),
        onTap: _pickPeriod,
      ),
      body: AsyncBody<LedgerState>(value: value, onRetry: _refresh, loading: const AccountingSkeleton(), data: _body),
    );
  }

  Widget _body(LedgerState s) {
    final currency = ref.watch(currencyProvider);
    final head = s.head;
    final t = context.tokens;
    return AppRefresh(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.sm),
            sliver: SliverList.list(
              children: [
                LedgerSummary(head: head, currency: currency),
                if (head.account.isGroup)
                  Padding(
                    padding: const EdgeInsets.only(top: Gaps.sm),
                    child: Text('This is a group: the lines of every account inside it are listed.', style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
                  ),
              ],
            ),
          ),
          if (s.rows.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(illo: Illo.emptyGeneric, title: 'No lines in this period', message: 'Nothing was posted to this account between these dates. Choose another period.', compact: true),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
              sliver: SliverList.builder(
                itemCount: s.rows.length,
                itemBuilder: (context, i) {
                  final r = s.rows[i];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: Gaps.sm),
                    child: LedgerLineCard(
                      row: r,
                      currency: currency,
                      onTap: () => showVoucherSheet(context, voucherId: r.voucherId, voucherNo: r.voucherNo),
                    ),
                  );
                },
              ),
            ),
          SliverToBoxAdapter(
            child: LedgerFooter(state: s, onMore: () => ref.read(ledgerProvider(_query).notifier).loadMore()),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: Gaps.huge)),
        ],
      ),
    );
  }
}

/// The account, the opening balance, what was debited and credited in the period, and the closing balance.
class LedgerSummary extends StatelessWidget {
  const LedgerSummary({super.key, required this.head, required this.currency});
  final LedgerPage head;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final a = head.account;
    String m(int v) => formatMinor(v, currency: currency);
    Widget line(String label, String value, {bool bold = false}) => FactRow(label, value, bold: bold);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(a.name, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
          Text([a.code, accountTypeLabel(a.accountType), a.rootType.label].where((e) => e.isNotEmpty).join('  ·  '), style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
          const SizedBox(height: Gaps.sm),
          line('Opening balance', balanceText(head.openingMinor, currency: currency)),
          line('Debits in the period', m(head.periodDebitMinor)),
          line('Credits in the period', m(head.periodCreditMinor)),
          const Divider(height: Gaps.lg),
          line('Closing balance', balanceText(head.closingMinor, currency: currency), bold: true),
        ],
      ),
    );
  }
}

/// One line of the statement as a stacked card: the date and voucher, what it was for, the amount on its side and the balance after it.
class LedgerLineCard extends StatelessWidget {
  const LedgerLineCard({super.key, required this.row, required this.currency, required this.onTap});
  final LedgerRow row;
  final String currency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final r = row;
    final debit = r.debitMinor > 0 || r.creditMinor == 0;
    final amount = formatMinor(debit ? r.debitMinor : r.creditMinor, currency: currency);
    final side = debit ? 'Dr' : 'Cr';
    final balance = balanceText(r.balanceMinor, currency: currency);
    final what = [if ((r.narration ?? '').isNotEmpty) r.narration!, if ((r.partyName ?? '').isNotEmpty) r.partyName!].join('  ·  ');
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.md, Gaps.lg, Gaps.md),
      semanticLabel:
          '${fmtFull(r.date)}, ${r.voucherNo}, ${voucherTypeLabel(r.voucherType)}${what.isEmpty ? '' : ', $what'}, ${debit ? 'debit' : 'credit'} $amount, balance $balance. Show the voucher',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.voucherNo,
                      style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${fmtFull(r.date)}  ·  ${voucherTypeLabel(r.voucherType)}',
                      style: context.text.bodySmall?.copyWith(color: t.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Text('$side $amount', style: moneyStyle(context, bold: true, base: context.text.titleSmall)),
            ],
          ),
          if (what.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.xs),
              child: Text(what, style: context.text.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          const SizedBox(height: Gaps.xs),
          Row(
            children: [
              if (r.isClosing) const StatusChip('Year-end closing', icon: Icons.lock_outline_rounded),
              const Spacer(),
              Text(
                'Balance $balance',
                style: context.text.labelMedium?.copyWith(color: t.textSecondary, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Load more" under the lines, with a spinner while a page is on its way and a retry when it failed.
class LedgerFooter extends StatelessWidget {
  const LedgerFooter({super.key, required this.state, required this.onMore});
  final LedgerState state;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    if (!state.hasMore) {
      return state.rows.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: Gaps.md),
              child: Center(
                child: Text('${plural(state.rows.length, 'line')} in this period', style: context.text.bodySmall?.copyWith(color: context.tokens.textTertiary)),
              ),
            );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gaps.md),
      child: Center(
        child: state.loadingMore
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2))
            : TextButton(onPressed: onMore, child: Text(state.loadMoreError != null ? 'Could not load more. Try again' : 'Load more')),
      ),
    );
  }
}
