import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/claims.dart';
import '../../data/repositories/claims_repository.dart';
import '../workspace/workspace.dart';
import 'claims_logic.dart';

/// Pays one claim, or several at once (`POST /claims/:id/pay`, `POST /claims/bulk-pay`): how (bank, cash, cheque or with the salary), the
/// day, a reference, and for the salary the payroll month. Errors stay in the sheet; a claim that cannot be done in a bulk payment comes
/// back in the result's `skipped`. Returns the result, or null when cancelled.
Future<ClaimBulkPayResult?> showClaimPaySheet(BuildContext context, {required List<ClaimSummary> claims, required String currency}) {
  return showAppSheet<ClaimBulkPayResult>(context, builder: (_) => _PaySheet(claims: claims, currency: currency));
}

class _PaySheet extends ConsumerStatefulWidget {
  const _PaySheet({required this.claims, required this.currency});
  final List<ClaimSummary> claims;
  final String currency;

  @override
  ConsumerState<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends ConsumerState<_PaySheet> {
  ClaimPayMode _mode = ClaimPayMode.bank;
  DateTime _paidOn = DateTime(appNow().year, appNow().month, appNow().day);
  String? _month;
  final _reference = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _fieldError;

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  int get _total => widget.claims.fold(0, (a, c) => a + c.amountMinor);

  String get _referenceLabel => switch (_mode) {
    ClaimPayMode.bank => 'Transaction reference (optional)',
    ClaimPayMode.cheque => 'Cheque number (optional)',
    _ => 'Note (optional)',
  };

  Future<void> _pickDate() async {
    final now = appNow();
    final d = await pickDay(context, initial: _paidOn, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year, now.month, now.day), help: 'Day it was paid');
    if (d != null) setState(() => _paidOn = d);
  }

  Future<void> _go() async {
    final problem = validatePayment(mode: _mode, paidOn: _paidOn, reference: _reference.text);
    setState(() {
      _fieldError = problem;
      _error = null;
    });
    if (problem != null) return;
    setState(() => _busy = true);
    final input = ClaimPayInput(mode: _mode, paidOn: _paidOn, reference: _reference.text, month: _mode == ClaimPayMode.withSalary ? _month : null);
    final repo = ref.read(claimsRepositoryProvider);
    try {
      final ClaimBulkPayResult result;
      if (widget.claims.length == 1) {
        await repo.pay(widget.claims.single.id, input);
        result = ClaimBulkPayResult(paid: _mode == ClaimPayMode.withSalary ? 0 : 1, scheduled: _mode == ClaimPayMode.withSalary ? 1 : 0);
      } else {
        result = await repo.bulkPay([for (final c in widget.claims) c.id], input);
      }
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = claimsError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final readOnly = ref.watch(readOnlyProvider);
    final many = widget.claims.length > 1;
    final withSalary = _mode == ClaimPayMode.withSalary;
    final months = payMonthChoices(appNow());
    return Padding(
      padding: EdgeInsets.only(bottom: KeyboardInset.of(context)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(many ? 'Pay ${widget.claims.length} claims' : 'Pay ${widget.claims.single.claimNo}', style: context.text.titleLarge)),
            const SizedBox(height: 2),
            Text(many ? '${formatMinor(_total, currency: widget.currency)} in all. Each claim is paid on its own; any that cannot be paid are listed afterwards.' : '${formatMinor(_total, currency: widget.currency)} to ${widget.claims.single.claimantName}.', style: context.text.bodyMedium?.copyWith(color: t.textSecondary)),
            const SizedBox(height: Gaps.lg),
            Text('How is it paid?', style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
            const SizedBox(height: Gaps.xs),
            Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.xs,
              children: [for (final m in ClaimPayMode.values) ChoiceChip(label: Text(m.label), selected: _mode == m, onSelected: _busy ? null : (_) => setState(() => _mode = m))],
            ),
            const SizedBox(height: Gaps.lg),
            if (withSalary) ...[
              Text('Add to the salary of', style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
              const SizedBox(height: Gaps.xs),
              Wrap(
                spacing: Gaps.sm,
                runSpacing: Gaps.xs,
                children: [
                  ChoiceChip(label: const Text('Next open payroll'), selected: _month == null, onSelected: _busy ? null : (_) => setState(() => _month = null)),
                  for (final m in months) ChoiceChip(label: Text(monthLabel(m)), selected: _month == m, onSelected: _busy ? null : (_) => setState(() => _month = m)),
                ],
              ),
              const SizedBox(height: Gaps.sm),
              Text('The amount shows on the payslip as an "Expense reimbursement" earning. The claim becomes paid when that payroll is paid.', style: context.text.bodySmall),
            ] else ...[
              Semantics(
                button: true,
                label: 'Day it was paid: ${fmtFull(_paidOn)}',
                excludeSemantics: true,
                child: InkWell(
                  onTap: _busy ? null : _pickDate,
                  borderRadius: Radii.field,
                  child: InputDecorator(
                    decoration: InputDecoration(labelText: 'Paid on', errorText: _fieldError, suffixIcon: const Icon(Icons.event_outlined)),
                    child: Text(fmtDay(_paidOn), style: context.text.bodyLarge),
                  ),
                ),
              ),
              const SizedBox(height: Gaps.md),
              TextField(controller: _reference, enabled: !_busy, maxLength: 120, decoration: InputDecoration(labelText: _referenceLabel)),
            ],
            if (readOnly) const Padding(padding: EdgeInsets.only(top: Gaps.sm), child: InfoBanner(tone: BannerTone.warning, icon: Icons.event_busy_rounded, message: 'Your school is in view-only mode, so payments are switched off until the subscription is renewed.')),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: InfoBanner(tone: BannerTone.danger, message: _error!)),
            const SizedBox(height: Gaps.lg),
            Row(
              children: [
                Expanded(child: SecondaryButton(label: 'Back', onPressed: _busy ? null : () => Navigator.pop(context))),
                const SizedBox(width: Gaps.md),
                Expanded(flex: 2, child: PrimaryButton(label: withSalary ? 'Add to salary' : 'Mark paid', loading: _busy, onPressed: readOnly ? null : _go)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What a payment did, in plain words: "Paid 3. Added to salary 1." and the claims that were skipped with the reason.
String claimPayResultLine(ClaimBulkPayResult r) {
  final parts = [if (r.paid > 0) 'Paid ${r.paid}', if (r.scheduled > 0) 'Added ${r.scheduled} to salary'];
  if (parts.isEmpty) return 'Nothing was paid.';
  return '${parts.join('. ')}.';
}

/// Shows the outcome of a bulk payment when something was skipped (a snackbar is enough when everything went through).
Future<void> showClaimPayResult(BuildContext context, ClaimBulkPayResult r) async {
  if (r.skipped.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(claimPayResultLine(r))));
    return;
  }
  await showAppSheet<void>(
    context,
    builder: (ctx) => SheetFrame(
      title: claimPayResultLine(r),
      subtitle: '${plural(r.skipped.length, 'claim')} could not be done and ${r.skipped.length == 1 ? 'is' : 'are'} still waiting:',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final s in r.skipped)
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.sm),
              child: AppCard(
                tone: CardTone.subtle,
                padding: const EdgeInsets.all(Gaps.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.claimNo ?? 'A claim', style: ctx.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                    Text(s.message, style: ctx.text.bodySmall),
                  ],
                ),
              ),
            ),
          const SizedBox(height: Gaps.sm),
          PrimaryButton(label: 'Done', onPressed: () => Navigator.pop(ctx)),
        ],
      ),
    ),
  );
}
