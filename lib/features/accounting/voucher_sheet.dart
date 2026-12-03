import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../workspace/staff_context.dart';
import 'accounting_models.dart';
import 'accounting_providers.dart';
import 'accounting_widgets.dart';

/// One voucher of the books: what it is, when, why, who made it, and its lines (each account with its debit or credit). Opened from a line of
/// a ledger. [voucherNo] is shown while the voucher loads.
Future<void> showVoucherSheet(BuildContext context, {required String voucherId, String? voucherNo}) => showAppSheet<void>(
  context,
  builder: (_) => _VoucherSheet(voucherId: voucherId, voucherNo: voucherNo),
);

class _VoucherSheet extends ConsumerWidget {
  const _VoucherSheet({required this.voucherId, this.voucherNo});
  final String voucherId;
  final String? voucherNo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(voucherProvider(voucherId));
    final currency = ref.watch(currencyProvider);
    return value.when(
      loading: () => SheetFrame(
        title: voucherNo ?? 'Voucher',
        child: const SizedBox(height: 160, child: Center(child: CircularProgressIndicator(strokeWidth: 2.4))),
      ),
      error: (e, _) => SheetFrame(
        title: voucherNo ?? 'Voucher',
        child: ErrorState(error: e, compact: true, onRetry: () => ref.invalidate(voucherProvider(voucherId))),
      ),
      data: (v) => SheetFrame(
        title: v.voucherNo ?? voucherNo ?? 'Voucher',
        subtitle: voucherTypeLabel(v.voucherType),
        child: _VoucherBody(voucher: v, currency: currency),
      ),
    );
  }
}

class _VoucherBody extends StatelessWidget {
  const _VoucherBody({required this.voucher, required this.currency});
  final VoucherDetail voucher;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final v = voucher;
    String m(int minor) => formatMinor(minor, currency: currency);
    final statusChip = switch (v.status) {
      'cancelled' => const StatusChip('Cancelled', tone: StatusTone.danger, icon: Icons.block_rounded),
      'draft' => const StatusChip('Draft', tone: StatusTone.warning, icon: Icons.edit_outlined),
      _ => const StatusChip('Posted', tone: StatusTone.success, icon: Icons.check_rounded),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: Gaps.xs,
          runSpacing: Gaps.xs,
          children: [
            statusChip,
            if (v.isAuto) const StatusChip('Made automatically', icon: Icons.autorenew_rounded),
          ],
        ),
        const SizedBox(height: Gaps.sm),
        if (v.narration.isNotEmpty) Text(v.narration, style: context.text.bodyLarge),
        const SizedBox(height: Gaps.sm),
        FactRow('Date', fmtFull(v.postingDate)),
        if ((v.reference ?? '').isNotEmpty) FactRow('Reference', v.reference!),
        if ((v.sourceLabel ?? '').isNotEmpty) FactRow('Made from', v.sourceLabel!),
        if ((v.createdByName ?? '').isNotEmpty) FactRow('Entered by', v.createdByName!),
        if (v.postedAt != null) FactRow('Posted on', fmtDateTime(v.postedAt!)),
        FactRow('Total', m(v.totalMinor), bold: true),
        if ((v.reversedByVoucherNo ?? '').isNotEmpty) FactRow('Cancelled by', v.reversedByVoucherNo!),
        if ((v.reversalOfVoucherNo ?? '').isNotEmpty) FactRow('Cancels', v.reversalOfVoucherNo!),
        if ((v.cancelReason ?? '').isNotEmpty) FactRow('Reason', v.cancelReason!),
        const GroupLabel('Lines'),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, l) in v.lines.indexed) ...[if (i > 0) const Divider(height: 1), _LineTile(line: l, currency: currency)],
              if (v.lines.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Gaps.lg),
                  child: Text('This voucher has no lines.', style: context.text.bodyMedium?.copyWith(color: t.textSecondary)),
                ),
              if (v.lines.isNotEmpty) ...[
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Total', style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      ),
                      Text('Dr ${m(v.debitTotalMinor)}', style: moneyStyle(context, bold: true)),
                      const SizedBox(width: Gaps.md),
                      Text('Cr ${m(v.creditTotalMinor)}', style: moneyStyle(context, bold: true)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One line of a voucher: the account, what the line says, and the amount on its debit or credit side.
class _LineTile extends StatelessWidget {
  const _LineTile({required this.line, required this.currency});
  final VoucherLine line;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final debit = line.debitMinor > 0;
    final amount = formatMinor(debit ? line.debitMinor : line.creditMinor, currency: currency);
    final side = debit ? 'Dr' : 'Cr';
    final detail = [if ((line.partyName ?? '').isNotEmpty) line.partyName!, if ((line.narration ?? '').isNotEmpty) line.narration!].join('  ·  ');
    return Semantics(
      container: true,
      label: '${line.accountName}, code ${line.accountCode}, ${debit ? 'debit' : 'credit'} $amount${detail.isEmpty ? '' : ', $detail'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AccountTitle(name: line.accountName, code: line.accountCode),
                  if (detail.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        detail,
                        style: context.text.bodySmall?.copyWith(color: t.textSecondary),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: Gaps.sm),
            Text('$side $amount', style: moneyStyle(context)),
          ],
        ),
      ),
    );
  }
}
