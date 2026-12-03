import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/util/format.dart';
import '../../../core/util/payroll_format.dart';
import '../../../data/models/payroll/payroll_run.dart';
import '../../../data/repositories/payroll_repository.dart';
import '../../payslips/payroll_files_ui.dart';
import '../../workspace/workspace.dart';
import 'payroll_logic.dart';
import 'payroll_providers.dart';
import 'payroll_widgets.dart';

// ── month ───────────────────────────────────────────────────────────────────────────────────────

/// Pick any recent month. Months that already have a run show its state. Returns the chosen first-of-month, or null.
Future<DateTime?> showMonthSheet(BuildContext context, {required DateTime selected, required DateTime now}) => showAppSheet<DateTime>(context, builder: (_) => _MonthSheet(selected: selected, now: now));

class _MonthSheet extends ConsumerWidget {
  const _MonthSheet({required this.selected, required this.now});
  final DateTime selected;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runs = ref.watch(payrollRunsProvider).value ?? const <PayrollRun>[];
    final byMonth = {for (final r in runs) monthKey(r.month): r.status};
    final months = payrollMonths(now);
    return SheetFrame(
      title: 'Choose a month',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            children: [
              for (final m in months)
                ListRow(
                  title: monthTitle(m),
                  dense: true,
                  chevron: false,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [if (byMonth[monthKey(m)] case final s?) RunStatusChip(s), if (monthKey(m) == monthKey(selected)) const Padding(padding: EdgeInsets.only(left: Gaps.sm), child: Icon(Icons.check_rounded))]),
                  onTap: () => Navigator.pop(context, m),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── pay ─────────────────────────────────────────────────────────────────────────────────────────

/// How the salaries were paid, when, and a reference. [mode] null = each payslip's own pay mode.
class PayInput {
  const PayInput({this.mode, required this.paidOn, this.reference});
  final String? mode;
  final DateTime paidOn;
  final String? reference;
}

/// "Mark as paid": asks how and when the salaries were paid. Returns null when cancelled.
Future<PayInput?> showPaySheet(BuildContext context, {required String title, required String message}) => showAppSheet<PayInput>(context, builder: (_) => _PaySheet(title: title, message: message));

class _PaySheet extends StatefulWidget {
  const _PaySheet({required this.title, required this.message});
  final String title;
  final String message;

  @override
  State<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<_PaySheet> {
  static const _modes = <(String?, String)>[(null, 'As set for each person'), ('bank', 'Bank transfer'), ('cash', 'Cash'), ('cheque', 'Cheque')];
  final _reference = TextEditingController();
  String? _mode;
  DateTime _paidOn = DateTime.now();

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final today = DateTime.now();
    final d = await pickDay(context, initial: _paidOn, firstDate: DateTime(today.year - 1), lastDate: today, help: 'The day the salaries were paid');
    if (d != null) setState(() => _paidOn = d);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: KeyboardInset.of(context)),
      child: SheetFrame(
        title: widget.title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.message, style: context.text.bodyMedium?.copyWith(color: context.tokens.textSecondary)),
            const SizedBox(height: Gaps.lg),
            Text('How was it paid', style: context.text.labelMedium?.copyWith(color: context.tokens.textSecondary)),
            const SizedBox(height: Gaps.xs),
            Wrap(spacing: Gaps.sm, runSpacing: Gaps.xs, children: [for (final (value, label) in _modes) ChoiceChip(label: Text(label), selected: _mode == value, onSelected: (_) => setState(() => _mode = value))]),
            const SizedBox(height: Gaps.lg),
            Semantics(
              button: true,
              label: 'Paid on ${fmtFull(_paidOn)}. Change the day',
              excludeSemantics: true,
              child: InkWell(
                onTap: _pickDay,
                borderRadius: Radii.field,
                child: InputDecorator(decoration: const InputDecoration(labelText: 'Paid on', suffixIcon: Icon(Icons.event_outlined)), child: Text(fmtDay(_paidOn), style: context.text.bodyLarge)),
              ),
            ),
            const SizedBox(height: Gaps.md),
            TextField(controller: _reference, maxLength: 80, decoration: const InputDecoration(labelText: 'Reference', helperText: 'Optional: the bank batch, UTR or cheque number.')),
            const SizedBox(height: Gaps.md),
            Row(
              children: [
                Expanded(child: SecondaryButton(label: 'Cancel', onPressed: () => Navigator.pop(context))),
                const SizedBox(width: Gaps.md),
                Expanded(flex: 2, child: PrimaryButton(label: 'Mark as paid', onPressed: () => Navigator.pop(context, PayInput(mode: _mode, paidOn: _paidOn, reference: _reference.text)))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── prepare again ───────────────────────────────────────────────────────────────────────────────

/// "Prepare again": every payslip is worked out again. Returns whether to keep the manual changes, or null when cancelled.
Future<bool?> askKeepEdits(BuildContext context, {required String monthName}) => showAppDialog<bool>(
  context,
  builder: (ctx) {
    var keep = true;
    return StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text('Prepare $monthName again?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Every payslip is worked out again from the current salaries, attendance and adjustments.'),
            const SizedBox(height: Gaps.sm),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: keep,
              onChanged: (v) => setState(() => keep = v),
              title: const Text('Keep my changes'),
              subtitle: const Text('Loss of pay days, holds, added lines and notes you set on payslips are kept.'),
            ),
          ],
        ),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, keep), style: FilledButton.styleFrom(minimumSize: const Size(120, 48)), child: const Text('Prepare again')),
        ],
      ),
    );
  },
);

// ── hold ────────────────────────────────────────────────────────────────────────────────────────

/// "Put on hold": an optional reason. Returns the reason ('' for none), or null when cancelled.
Future<String?> askHoldReason(BuildContext context, {required String name}) => showAppDialog<String>(context, builder: (_) => _HoldDialog(name: name));

class _HoldDialog extends StatefulWidget {
  const _HoldDialog({required this.name});
  final String name;

  @override
  State<_HoldDialog> createState() => _HoldDialogState();
}

class _HoldDialogState extends State<_HoldDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Put ${widget.name}\'s payslip on hold?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('A payslip on hold is not approved or paid until you release it. Only the office sees the reason.'),
        const SizedBox(height: Gaps.md),
        TextField(controller: _reason, maxLength: 200, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Reason (optional)')),
      ],
    ),
    actions: [
      TextButton(autofocus: true, onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () => Navigator.pop(context, _reason.text), style: FilledButton.styleFrom(minimumSize: const Size(120, 48)), child: const Text('Put on hold')),
    ],
  );
}

// ── downloads ───────────────────────────────────────────────────────────────────────────────────

/// Download or share the run's documents: every payslip in one PDF, and the bank advice CSV (full account numbers, so it is audited).
Future<void> showExportSheet(BuildContext context, {required String runId, required DateTime month, required bool payslips, required bool bankAdvice}) =>
    showAppSheet<void>(context, builder: (_) => _ExportSheet(runId: runId, month: month, payslips: payslips, bankAdvice: bankAdvice));

enum _Doc { pdf, csv }

class _ExportSheet extends ConsumerStatefulWidget {
  const _ExportSheet({required this.runId, required this.month, required this.payslips, required this.bankAdvice});
  final String runId;
  final DateTime month;
  final bool payslips;
  final bool bankAdvice;

  @override
  ConsumerState<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends ConsumerState<_ExportSheet> {
  _Doc? _busy;

  Future<void> _run(_Doc doc, {required bool share}) async {
    setState(() => _busy = doc);
    final repo = ref.read(payrollRepositoryProvider);
    final subject = '${doc == _Doc.pdf ? 'Payslips' : 'Bank advice'} ${monthTitle(widget.month)}';
    Future<String> download() => doc == _Doc.pdf ? repo.downloadRunPayslips(widget.runId, month: widget.month) : repo.downloadBankAdvice(widget.runId, month: widget.month);
    final mime = doc == _Doc.pdf ? pdfMime : csvMime;
    if (share) {
      await sharePayrollFile(context, ref, download: download, mimeType: mime, subject: subject);
    } else {
      await openPayrollFile(context, ref, download: download, mimeType: mime, subject: subject);
    }
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget row({required IconData icon, required String title, required String subtitle, required _Doc doc, required bool canOpen}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.sm),
      child: Row(
        children: [
          IconTile(icon: icon, size: 36, iconSize: 20),
          const SizedBox(width: Gaps.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                Text(subtitle, style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
              ],
            ),
          ),
          if (_busy == doc)
            const Padding(padding: EdgeInsets.all(Gaps.md), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2)))
          else ...[
            if (canOpen) IconButton(tooltip: 'Open $title', onPressed: _busy == null ? () => _run(doc, share: false) : null, icon: const Icon(Icons.open_in_new_rounded)),
            IconButton(tooltip: 'Share $title', onPressed: _busy == null ? () => _run(doc, share: true) : null, icon: const Icon(Icons.ios_share_rounded)),
          ],
        ],
      ),
    );
    return SheetFrame(
      title: 'Download',
      subtitle: monthTitle(widget.month),
      child: RowGroup(
        children: [
          if (widget.payslips) row(icon: Icons.picture_as_pdf_outlined, title: 'All payslips (PDF)', subtitle: 'One page for each staff member', doc: _Doc.pdf, canOpen: true),
          if (widget.bankAdvice) row(icon: Icons.table_chart_outlined, title: 'Bank advice (CSV)', subtitle: 'Account numbers in full. Share it only with the bank.', doc: _Doc.csv, canOpen: false),
        ],
      ),
    );
  }
}
