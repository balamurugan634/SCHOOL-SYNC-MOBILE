import 'package:flutter/material.dart';

import '../../../core/design/design.dart';
import '../../../core/util/format.dart';
import '../../../core/util/payroll_format.dart';
import '../../../data/models/payroll/payroll_run.dart';
import '../../workspace/workspace.dart';
import 'payroll_logic.dart';

/// What a person can start from the run panel.
enum PayrollAction { prepare, regenerate, approve, reopen, pay, delete, nextMonth, download }

/// The month, with arrows to go back and forward and a tap on the name to pick any recent month.
class MonthStepper extends StatelessWidget {
  const MonthStepper({super.key, required this.month, required this.now, required this.onChanged, required this.onPick});
  final DateTime month;
  final DateTime now;
  final ValueChanged<DateTime> onChanged;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final canGoNext = !isFutureMonth(addMonths(month, 1), now);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.sm, 0, Gaps.sm, Gaps.xs),
      child: Row(
        children: [
          IconButton(tooltip: 'Previous month', onPressed: () => onChanged(addMonths(month, -1)), icon: const Icon(Icons.chevron_left_rounded)),
          Expanded(
            child: Semantics(
              button: true,
              label: 'Month: ${monthTitle(month)}. Choose another month',
              excludeSemantics: true,
              child: InkWell(
                onTap: onPick,
                borderRadius: BorderRadius.circular(Radii.md),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: Text(monthTitle(month), style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis)),
                        Icon(Icons.arrow_drop_down_rounded, color: t.textSecondary),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(tooltip: 'Next month', onPressed: canGoNext ? () => onChanged(addMonths(month, 1)) : null, icon: const Icon(Icons.chevron_right_rounded)),
        ],
      ),
    );
  }
}

/// The status of a run or a month without one, as a chip.
class RunStatusChip extends StatelessWidget {
  const RunStatusChip(this.status, {super.key});
  final RunStatus? status;

  @override
  Widget build(BuildContext context) => switch (status) {
    null => const StatusChip('Not prepared', tone: StatusTone.neutral),
    RunStatus.draft => const StatusChip('Draft', tone: StatusTone.warning, icon: Icons.edit_outlined),
    RunStatus.approved => const StatusChip('Approved', tone: StatusTone.info, icon: Icons.check_rounded),
    RunStatus.paid => const StatusChip('Paid', tone: StatusTone.success, icon: Icons.verified_rounded),
  };
}

/// Prepare, Review, Approve, Pay: done steps are ticked, the current one is filled.
class PayrollStepper extends StatelessWidget {
  const PayrollStepper({super.key, required this.current});

  /// See [payrollStepIndex]: steps before it are done, it is the active one, 4 means all done.
  final int current;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      container: true,
      label: current >= payrollSteps.length ? 'All four steps are done' : 'Step ${current + 1} of ${payrollSteps.length}: ${payrollSteps[current]}',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < payrollSteps.length; i++) ...[
            if (i > 0) Expanded(child: Padding(padding: const EdgeInsets.only(top: 13), child: Container(height: 2, color: i <= current ? t.brand.solid : t.border))),
            _Step(label: payrollSteps[i], number: i + 1, done: i < current, active: i == current),
          ],
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.label, required this.number, required this.done, required this.active});
  final String label;
  final int number;
  final bool done;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final filled = done || active;
    return SizedBox(
      width: 60,
      child: Column(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: filled ? t.brand.solid : Colors.transparent, border: Border.all(color: filled ? t.brand.solid : t.borderStrong, width: 1.5)),
            child: done ? Icon(Icons.check_rounded, size: 16, color: t.brand.onSolid) : Text('$number', style: context.text.labelMedium?.copyWith(color: active ? t.brand.onSolid : t.textTertiary, fontWeight: FontWeight.w600, height: 1)),
          ),
          const SizedBox(height: 4),
          Text(label, style: context.text.labelSmall?.copyWith(color: filled ? t.text : t.textTertiary, fontWeight: active ? FontWeight.w600 : FontWeight.w500), maxLines: 1, overflow: TextOverflow.visible, softWrap: false),
        ],
      ),
    );
  }
}

/// The month's run: its state, the stepper, what it needs next and the buttons for it.
class RunPanel extends StatelessWidget {
  const RunPanel({super.key, required this.month, required this.overview, required this.run, required this.actions, required this.onAction, this.busy = false});
  final DateTime month;
  final PayrollOverview overview;
  final PayrollRunDetail? run;
  final RunActions actions;
  final ValueChanged<PayrollAction> onAction;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final status = overview.run?.status;
    final label = primaryLabel(actions: actions, month: month, run: run);
    final primaryAction = switch (actions.primary) {
      'prepare' => PayrollAction.prepare,
      'approve' => PayrollAction.approve,
      'pay' => PayrollAction.pay,
      'next' => PayrollAction.nextMonth,
      _ => null,
    };
    Widget quiet(String text, IconData icon, PayrollAction a, {bool danger = false}) => TextButton.icon(
      onPressed: busy ? null : () => onAction(a),
      icon: Icon(icon, size: 18),
      label: Text(text),
      style: danger ? TextButton.styleFrom(foregroundColor: t.danger) : null,
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [Expanded(child: Text(monthTitle(month), style: context.text.titleLarge)), RunStatusChip(status)]),
          const SizedBox(height: Gaps.lg),
          PayrollStepper(current: payrollStepIndex(status)),
          const SizedBox(height: Gaps.lg),
          Text(runLead(month: month, overview: overview, run: run, actions: actions), style: context.text.bodyMedium?.copyWith(color: t.textSecondary)),
          if (label != null && primaryAction != null) ...[
            const SizedBox(height: Gaps.lg),
            if (primaryAction == PayrollAction.nextMonth) SecondaryButton(label: label, icon: Icons.arrow_forward_rounded, onPressed: () => onAction(primaryAction)) else PrimaryButton(label: label, loading: busy, onPressed: busy ? null : () => onAction(primaryAction)),
          ],
          if (actions.regenerate || actions.delete || actions.reopen || actions.exportPayslips || actions.exportBankAdvice)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.sm),
              child: Wrap(
                spacing: Gaps.xs,
                runSpacing: 0,
                children: [
                  if (actions.regenerate) quiet('Prepare again', Icons.refresh_rounded, PayrollAction.regenerate),
                  if (actions.reopen) quiet('Reopen to edit', Icons.lock_open_rounded, PayrollAction.reopen),
                  if (actions.delete) quiet('Delete draft', Icons.delete_outline_rounded, PayrollAction.delete, danger: true),
                  if (actions.exportPayslips || actions.exportBankAdvice) quiet('Download', Icons.download_rounded, PayrollAction.download),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The run's figures: staff, gross, deductions, net, loss of pay and payslips on hold, two to a row.
class RunSummary extends StatelessWidget {
  const RunSummary({super.key, required this.run, required this.currency});
  final PayrollRunDetail run;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = run.cards;
    String money(int minor) => formatMinor(minor, currency: currency);
    return Column(
      children: [
        StatRow(
          children: [
            StatTile(label: 'Staff paid', value: '${c.headcount}', caption: '${fmtDays(run.workingDays)} working days', icon: Icons.groups_rounded, color: t.chart[2]),
            StatTile(label: 'Gross pay', value: money(c.grossMinor), icon: Icons.account_balance_wallet_outlined, color: t.brand.bright),
          ],
        ),
        const SizedBox(height: Gaps.sm),
        StatRow(
          children: [
            StatTile(label: 'Deductions', value: money(c.deductionsMinor), icon: Icons.trending_down_rounded, color: t.warning),
            StatTile(label: 'Net pay', value: money(c.netMinor), caption: 'To be paid out', icon: Icons.payments_rounded, color: t.success),
          ],
        ),
        const SizedBox(height: Gaps.sm),
        StatRow(
          children: [
            StatTile(label: 'Loss of pay', value: '${fmtDays(c.lopDays)} days', caption: c.lopStaff > 0 ? plural(c.lopStaff, 'staff member') : 'Nobody', icon: Icons.event_busy_rounded, color: t.danger),
            StatTile(label: 'On hold', value: '${c.byStatus.held}', caption: c.byStatus.held > 0 ? 'Not approved or paid' : 'Nothing on hold', icon: Icons.pause_circle_outline_rounded, color: c.byStatus.held > 0 ? t.warning : t.textTertiary),
          ],
        ),
      ],
    );
  }
}

/// Things worth a look before approving. Most are fixed on the website; "held" and "not in this run" have a shortcut here.
class IssuesCard extends StatelessWidget {
  const IssuesCard({super.key, required this.issues, this.onShowHeld, this.onPrepareAgain});
  final List<PayrollIssue> issues;
  final VoidCallback? onShowHeld;
  final VoidCallback? onPrepareAgain;

  /// The shortcut a kind of issue gets here: its button label and what it does.
  (String, VoidCallback)? _shortcut(PayrollIssue i) => switch (i.code) {
    'held' when onShowHeld != null => ('Show them', onShowHeld!),
    'not_in_run' when onPrepareAgain != null => ('Prepare again', onPrepareAgain!),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SectionCard(
      title: 'Things to check',
      padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.xs, Gaps.sm, Gaps.sm),
      child: Column(
        children: [
          for (final i in issues)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(switch (i.severity) { 'error' => Icons.cancel_rounded, 'warning' => Icons.warning_amber_rounded, _ => Icons.info_outline_rounded }, size: 20, color: switch (i.severity) { 'error' => t.danger, 'warning' => t.warning, _ => t.brand.ink }),
                  ),
                  const SizedBox(width: Gaps.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(i.message, style: context.text.bodyMedium),
                        if (_shortcut(i) case (final label, final run)) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: run, style: TextButton.styleFrom(minimumSize: const Size(48, 44), padding: EdgeInsets.zero), child: Text(label))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Loss-of-pay days with minus and plus (half a day a step). Disabled while the change is being saved.
class LopStepper extends StatelessWidget {
  const LopStepper({super.key, required this.value, required this.max, required this.onChanged, this.enabled = true, this.label = 'Loss of pay'});
  final double value;
  final double max;
  final ValueChanged<double> onChanged;
  final bool enabled;

  /// The first word of the screen reader's sentence ("Loss of pay for Asha Menon").
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final top = maxLossOfPay(max);
    return Semantics(
      container: true,
      label: '$label: ${daysText(value)}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton.outlined(tooltip: 'Half a day less', onPressed: enabled && value > 0 ? () => onChanged(stepLossOfPay(value, -.5, max)) : null, icon: const Icon(Icons.remove_rounded)),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44),
            child: Text(fmtDays(value), textAlign: TextAlign.center, style: context.text.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()], color: value > 0 ? t.warning : null)),
          ),
          IconButton.outlined(tooltip: 'Half a day more', onPressed: enabled && value < top ? () => onChanged(stepLossOfPay(value, .5, max)) : null, icon: const Icon(Icons.add_rounded)),
        ],
      ),
    );
  }
}

/// The status of a payslip as a chip.
class SlipStatusChip extends StatelessWidget {
  const SlipStatusChip(this.status, {super.key});
  final SlipStatus status;

  @override
  Widget build(BuildContext context) => switch (status) {
    SlipStatus.draft => const StatusChip('Draft', tone: StatusTone.neutral, icon: Icons.edit_outlined),
    SlipStatus.approved => const StatusChip('Approved', tone: StatusTone.info, icon: Icons.check_rounded),
    SlipStatus.paid => const StatusChip('Paid', tone: StatusTone.success, icon: Icons.verified_rounded),
    SlipStatus.held => const StatusChip('On hold', tone: StatusTone.warning, icon: Icons.pause_rounded),
  };
}

/// One payslip of the run as a stacked card: who, net pay, status, days, and (on a draft) loss of pay to change in place.
class RunPayslipTile extends StatelessWidget {
  const RunPayslipTile({super.key, required this.payslip, required this.currency, required this.editable, required this.saving, required this.onOpen, required this.onLopChanged});
  final RunPayslip payslip;
  final String currency;

  /// Loss of pay can be changed here (draft run, draft or held payslip, `payroll:edit`).
  final bool editable;

  /// A change to this payslip is being saved.
  final bool saving;
  final VoidCallback onOpen;
  final ValueChanged<double> onLopChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = payslip;
    final who = [if (p.employeeId.isNotEmpty) p.employeeId, if (p.designation != null) p.designation!].join('  ·  ');
    final net = formatMinor(p.netMinor, currency: currency);
    return AppCard(
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.md, Gaps.lg, Gaps.md),
      semanticLabel: '${p.name}, net pay $net, ${p.status.label}, ${paidDaysText(p)}${p.lopDays > 0 ? ', ${daysText(p.lopDays)} loss of pay' : ''}',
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
                    Text(p.name, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (who.isNotEmpty) Text(who, style: context.text.bodySmall?.copyWith(color: t.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(net, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(height: 4),
                  SlipStatusChip(p.status),
                ],
              ),
            ],
          ),
          const SizedBox(height: Gaps.xs),
          Text(paidDaysText(p), style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
          if (editable) ...[
            const Divider(height: Gaps.xl),
            Row(
              children: [
                Expanded(child: Text('Loss of pay (days)', style: context.text.bodyMedium)),
                LopStepper(value: p.lopDays, max: p.workingDays, enabled: !saving, label: 'Loss of pay for ${p.name}', onChanged: onLopChanged),
              ],
            ),
          ] else if (p.lopDays > 0)
            Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: Text('Loss of pay: ${daysText(p.lopDays)}', style: context.text.bodySmall?.copyWith(color: t.warning))),
          if (p.held && (p.heldReason ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: Text('On hold: ${p.heldReason}', style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
        ],
      ),
    );
  }
}
