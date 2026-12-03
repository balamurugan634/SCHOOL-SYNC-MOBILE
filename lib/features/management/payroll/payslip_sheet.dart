import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/util/format.dart';
import '../../../core/util/payroll_format.dart';
import '../../../data/models/payroll/payroll_run.dart';
import '../../../data/repositories/payroll_repository.dart';
import '../../payslips/payroll_files_ui.dart';
import '../../payslips/payslip_widgets.dart';
import '../../workspace/workspace.dart';
import 'payroll_logic.dart';
import 'payroll_providers.dart';
import 'payroll_sheets.dart';
import 'payroll_widgets.dart';

/// One payslip of the run in a sheet: lines, days, loss of pay (editable on a draft), hold or release, and its PDF.
Future<void> showPayslipSheet(BuildContext context, {required RunPayslip payslip}) => showAppSheet<void>(context, builder: (_) => PayslipSheet(payslip: payslip));

class PayslipSheet extends ConsumerStatefulWidget {
  const PayslipSheet({super.key, required this.payslip});
  final RunPayslip payslip;

  @override
  ConsumerState<PayslipSheet> createState() => _PayslipSheetState();
}

class _PayslipSheetState extends ConsumerState<PayslipSheet> {
  bool _saving = false;
  bool _pdfBusy = false;

  RunPayslip get _slip => widget.payslip;

  Future<void> _edit(Future<void> Function() change) async {
    setState(() => _saving = true);
    final ok = await runWrite(context, ref, change);
    if (!mounted) return;
    if (ok) refreshPayroll(ref);
    setState(() => _saving = false);
  }

  Future<void> _setLop(PayslipDetail d, double days) => _edit(() async {
    await ref.read(payrollRepositoryProvider).editPayslip(d.id, lopDays: days);
  });

  Future<void> _hold(PayslipDetail d) async {
    final reason = await askHoldReason(context, name: d.name);
    if (reason == null || !mounted) return;
    await _edit(() async {
      await ref.read(payrollRepositoryProvider).editPayslip(d.id, hold: true, heldReason: reason);
    });
  }

  Future<void> _release(PayslipDetail d) => _edit(() async {
    await ref.read(payrollRepositoryProvider).editPayslip(d.id, hold: false);
  });

  Future<void> _pdf(PayslipDetail d, {required bool share}) async {
    setState(() => _pdfBusy = true);
    Future<String> download() => ref.read(payrollRepositoryProvider).downloadPayslip(d.id, name: d.name, month: d.month);
    final subject = 'Payslip ${d.name}, ${monthTitle(d.month)}';
    if (share) {
      await sharePayrollFile(context, ref, download: download, mimeType: pdfMime, subject: subject);
    } else {
      await openPayrollFile(context, ref, download: download, mimeType: pdfMime, subject: subject);
    }
    if (mounted) setState(() => _pdfBusy = false);
  }

  @override
  Widget build(BuildContext context) {
    final provider = payslipDetailProvider(_slip.id);
    final v = ref.watch(provider);
    final currency = ref.watch(currencyProvider);
    final access = PayrollAccess.of(ref.watch(staffMeProvider));
    final readOnly = ref.watch(readOnlyProvider);
    return SheetFrame(
      title: _slip.name,
      subtitle: [monthTitle(_slip.month), if (_slip.employeeId.isNotEmpty) _slip.employeeId].join('  ·  '),
      child: v.when(
        skipLoadingOnReload: true,
        loading: () => const Padding(padding: EdgeInsets.symmetric(vertical: Gaps.xxl), child: Center(child: CircularProgressIndicator())),
        error: (e, _) => ErrorState(error: e, compact: true, onRetry: () => ref.invalidate(provider)),
        data: (d) {
          final editable = canEditPayslip(access: access, runStatus: d.runStatus, status: d.status) && !readOnly;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(spacing: Gaps.sm, runSpacing: Gaps.xs, children: [SlipStatusChip(d.status), StatusChip(payModeLabel(d.payMode), icon: Icons.account_balance_outlined), if (d.designation != null) StatusChip(d.designation!)]),
              if (d.held && (d.heldReason ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: InfoBanner(tone: BannerTone.warning, icon: Icons.pause_circle_outline_rounded, message: 'On hold: ${d.heldReason}')),
              PayslipLinesCard(title: 'Earnings', lines: d.earnings, totalLabel: 'Gross pay', totalMinor: d.grossMinor, currency: currency),
              PayslipLinesCard(title: 'Deductions', lines: d.deductions, totalLabel: 'Total deductions', totalMinor: d.deductionsMinor, currency: currency),
              NetPayWell(netMinor: d.netMinor, currency: currency),
              LossOfPayCard(monthWorkingDays: d.monthWorkingDays, workingDays: d.workingDays, paidDays: d.paidDays, lopDays: d.lopDays, absent: d.lopAbsent, unpaidLeave: d.lopUnpaidLeave, excessLeave: d.lopExcessLeave),
              if (d.unmarkedDays > 0) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Text('${daysText(d.unmarkedDays)} of attendance not marked yet (counted as present).', style: context.text.bodySmall?.copyWith(color: context.tokens.textSecondary))),
              if (editable) ...[
                const SizedBox(height: Gaps.md),
                AppCard(
                  tone: CardTone.subtle,
                  child: Row(
                    children: [
                      Expanded(child: Text('Change loss of pay (days)', style: context.text.bodyMedium)),
                      LopStepper(value: d.lopDays, max: d.workingDays, enabled: !_saving, label: 'Loss of pay for ${d.name}', onChanged: (days) => _setLop(d, days)),
                    ],
                  ),
                ),
                const SizedBox(height: Gaps.sm),
                if (d.held) SecondaryButton(label: 'Release the hold', icon: Icons.play_arrow_rounded, onPressed: _saving ? null : () => _release(d)) else SecondaryButton(label: 'Put on hold', icon: Icons.pause_rounded, onPressed: _saving ? null : () => _hold(d)),
              ],
              const SectionHeader(title: 'Payment', padding: EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm)),
              AppCard(
                child: Column(
                  children: [
                    FactRow('Pay mode', payModeLabel(d.payMode)),
                    if (d.bankName != null || d.bankLast4 != null) FactRow('Bank account', [if (d.bankName != null) d.bankName!, if (d.bankLast4 != null) 'ending ${d.bankLast4}'].join(', ')),
                    if (d.paidOn != null) FactRow('Paid on', fmtFull(d.paidOn!)),
                    if (d.reference != null) FactRow('Reference', d.reference!),
                    if ((d.notes ?? '').isNotEmpty) FactRow('Note', d.notes!),
                  ],
                ),
              ),
              const SizedBox(height: Gaps.lg),
              Row(
                children: [
                  Expanded(child: SecondaryButton(label: _pdfBusy ? 'Preparing PDF' : 'Open PDF', icon: Icons.picture_as_pdf_outlined, onPressed: _pdfBusy ? null : () => _pdf(d, share: false))),
                  const SizedBox(width: Gaps.md),
                  Expanded(child: SecondaryButton(label: 'Share PDF', icon: Icons.ios_share_rounded, onPressed: _pdfBusy ? null : () => _pdf(d, share: true))),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
