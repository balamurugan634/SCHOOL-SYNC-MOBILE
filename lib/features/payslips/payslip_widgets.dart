import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../core/util/payroll_format.dart';
import '../../data/models/payroll/my_payslips.dart';
import '../fees/fees_widgets.dart' show FeeLine, FeeTotalWell;

/// Earnings or deductions of a payslip: one row per line and the total under them. Used by my payslip and by the office's payslip sheet.
class PayslipLinesCard extends StatelessWidget {
  const PayslipLinesCard({super.key, required this.title, required this.lines, required this.totalLabel, required this.totalMinor, required this.currency});
  final String title;
  final List<PayslipLine> lines;
  final String totalLabel;
  final int totalMinor;
  final String currency;

  /// A quiet second line for lines that did not come from the salary structure.
  static String? noteFor(PayslipLine l) => switch (l.source) {
    'adjustment' => 'One-time adjustment',
    'manual' => 'Added to this payslip by the office',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: title, padding: const EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm)),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (lines.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: Gaps.xs), child: Text('Nothing here.', style: context.text.bodyMedium?.copyWith(color: context.tokens.textSecondary))),
              for (final l in lines) FeeLine(l.name, formatMinor(l.amountMinor, currency: currency), note: noteFor(l)),
              if (lines.isNotEmpty) const Divider(height: Gaps.lg),
              FactRow(totalLabel, formatMinor(totalMinor, currency: currency), bold: true),
            ],
          ),
        ),
      ],
    );
  }
}

/// The net pay as the closing line of a breakdown.
class NetPayWell extends StatelessWidget {
  const NetPayWell({super.key, required this.netMinor, required this.currency, this.label = 'Net pay'});
  final int netMinor;
  final String currency;
  final String label;

  @override
  Widget build(BuildContext context) => FeeTotalWell(label: label, amount: formatMinor(netMinor, currency: currency), tone: StatusTone.success);
}

/// Days in the month, days paid and the loss of pay with its reasons ("2 absent, 1 unpaid leave").
class LossOfPayCard extends StatelessWidget {
  const LossOfPayCard({super.key, required this.monthWorkingDays, required this.workingDays, required this.paidDays, required this.lopDays, required this.absent, required this.unpaidLeave, required this.excessLeave});
  final double monthWorkingDays;

  /// Days this person was in service this month (fewer than the month's when they joined or left during it).
  final double workingDays;
  final double paidDays;
  final double lopDays;
  final double absent;
  final double unpaidLeave;
  final double excessLeave;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasLop = lopDays > 0;
    final partial = workingDays > 0 && monthWorkingDays > 0 && workingDays < monthWorkingDays;
    // The office can change the total by hand: then the reasons do not add up to it, and the difference is shown as such.
    final byHand = ((lopDays - (absent + unpaidLeave + excessLeave)) * 2).round() / 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Days and loss of pay', padding: EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm)),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (monthWorkingDays > 0) FactRow('Working days in the month', fmtDays(monthWorkingDays)),
              if (partial) FactRow('Days in service', fmtDays(workingDays)),
              FactRow('Paid days', fmtDays(paidDays)),
              FactRow('Loss of pay', hasLop ? daysText(lopDays) : 'None', bold: hasLop, valueColor: hasLop ? t.warning : null),
              if (hasLop) ...[
                if (absent > 0) FactRow('Absent', daysText(absent)),
                if (unpaidLeave > 0) FactRow('Unpaid leave', daysText(unpaidLeave)),
                if (excessLeave > 0) FactRow('Leave beyond the yearly allowance', daysText(excessLeave)),
                if (byHand != 0) FactRow('Changed by the office', '${byHand > 0 ? '+' : '-'}${daysText(byHand.abs())}'),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A skeleton for a payslip while it loads.
class PayslipSkeleton extends StatelessWidget {
  const PayslipSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        child: Column(children: [SkeletonHero(height: 130), SizedBox(height: Gaps.xl), SkeletonCard(lines: 3), SizedBox(height: Gaps.md), SkeletonCard(lines: 4)]),
      ),
    ),
  );
}
