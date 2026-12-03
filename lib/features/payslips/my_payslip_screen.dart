import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../core/util/payroll_format.dart';
import '../../data/models/payroll/my_payslips.dart';
import '../../data/repositories/my_payslips_repository.dart';
import '../security/secure_scope.dart';
import '../workspace/workspace.dart';
import 'payroll_files_ui.dart';
import 'payslip_widgets.dart';
import 'payslips_providers.dart';

/// One of my payslips: net pay, earnings and deductions, days and loss of pay, how it was paid, and the PDF to open or share.
/// This is also where the "Salary paid" notification opens (`/payroll/me/payslips/<id>`).
class MyPayslipScreen extends StatelessWidget {
  const MyPayslipScreen({super.key, required this.payslipId});
  final String payslipId;

  @override
  Widget build(BuildContext context) => SecureScope(
    // The payslip is only read once the gate has let the person in.
    child: FeatureGate(label: 'My payslips', anyPermission: const ['payslips:view'], child: _PayslipBody(payslipId: payslipId)),
  );
}

enum _Busy { open, share }

class _PayslipBody extends ConsumerStatefulWidget {
  const _PayslipBody({required this.payslipId});
  final String payslipId;

  @override
  ConsumerState<_PayslipBody> createState() => _PayslipBodyState();
}

class _PayslipBodyState extends ConsumerState<_PayslipBody> {
  _Busy? _busy;

  Future<void> _file(MyPayslipDetail p, _Busy how) async {
    setState(() => _busy = how);
    final subject = 'Payslip ${monthTitle(p.month)}';
    Future<String> download() => ref.read(myPayslipsRepositoryProvider).downloadPdf(p.id, month: p.month);
    if (how == _Busy.open) {
      await openPayrollFile(context, ref, download: download, mimeType: pdfMime, subject: subject);
    } else {
      await sharePayrollFile(context, ref, download: download, mimeType: pdfMime, subject: subject);
    }
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final provider = myPayslipProvider(widget.payslipId);
    final v = ref.watch(provider);
    final currency = ref.watch(currencyProvider);
    return StaffFrame(
      title: v.value == null ? 'Payslip' : 'Payslip, ${monthTitle(v.value!.month)}',
      body: AsyncBody<MyPayslipDetail>(
        value: v,
        onRetry: () => ref.invalidate(provider),
        loading: const PayslipSkeleton(),
        data: (p) => RefreshScroll(
          onRefresh: () async {
            ref.invalidate(provider);
            try {
              await ref.read(provider.future);
            } catch (_) {}
          },
          children: [
            _Hero(p, currency: currency),
            _Person(p),
            PayslipLinesCard(title: 'Earnings', lines: p.earnings, totalLabel: 'Gross pay', totalMinor: p.grossMinor, currency: currency),
            PayslipLinesCard(title: 'Deductions', lines: p.deductions, totalLabel: 'Total deductions', totalMinor: p.deductionsMinor, currency: currency),
            NetPayWell(netMinor: p.netMinor, currency: currency),
            LossOfPayCard(monthWorkingDays: p.monthWorkingDays, workingDays: p.workingDays, paidDays: p.paidDays, lopDays: p.lopDays, absent: p.lopAbsent, unpaidLeave: p.lopUnpaidLeave, excessLeave: p.lopExcessLeave),
            _Payment(p),
            const SizedBox(height: Gaps.xl),
            PrimaryButton(label: _busy == _Busy.open ? 'Preparing PDF' : 'Download payslip', icon: Icons.download_rounded, loading: _busy == _Busy.open, onPressed: _busy == null ? () => _file(p, _Busy.open) : null),
            const SizedBox(height: Gaps.sm),
            SecondaryButton(label: _busy == _Busy.share ? 'Preparing PDF' : 'Share PDF', icon: Icons.ios_share_rounded, onPressed: _busy == null ? () => _file(p, _Busy.share) : null),
          ],
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero(this.p, {required this.currency});
  final MyPayslipDetail p;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final net = formatMinor(p.netMinor, currency: currency);
    return HeroCard(
      tone: HeroTone.soft,
      eyebrow: 'Net pay, ${monthTitle(p.month)}',
      title: net,
      titleWidget: Text(net, style: figureStyle(context, size: 34)),
      subtitle: p.paidOn == null ? 'Paid' : 'Paid on ${fmtFull(p.paidOn!)}',
      minHeight: 110,
      playOnceKey: 'my-payslip-hero',
      trailing: IconTile(icon: Icons.verified_rounded, color: t.success, size: 64, iconSize: 32),
      bottom: const Align(alignment: Alignment.centerLeft, child: StatusChip('Paid', tone: StatusTone.success, icon: Icons.check_rounded)),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person(this.p);
  final MyPayslipDetail p;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionHeader(title: 'Employee', padding: EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm)),
      AppCard(
        child: Column(
          children: [
            if (p.name.isNotEmpty) FactRow('Name', p.name),
            if (p.employeeId.isNotEmpty) FactRow('Employee ID', p.employeeId),
            if (p.designation != null) FactRow('Designation', p.designation!),
            if (p.department != null) FactRow('Department', p.department!),
          ],
        ),
      ),
    ],
  );
}

class _Payment extends StatelessWidget {
  const _Payment(this.p);
  final MyPayslipDetail p;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionHeader(title: 'Payment', padding: EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm)),
      AppCard(
        child: Column(
          children: [
            FactRow('Paid by', payModeLabel(p.payMode)),
            if (p.bankText != null) FactRow('Bank account', p.bankText!),
            if (p.paidOn != null) FactRow('Paid on', fmtFull(p.paidOn!)),
            if (p.reference != null) FactRow('Reference', p.reference!),
          ],
        ),
      ),
    ],
  );
}
