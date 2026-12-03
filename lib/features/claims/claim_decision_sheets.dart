import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/claims.dart';
import '../workspace/workspace.dart';
import 'claims_logic.dart';

/// True (after telling the person) when the school is in view-only mode: nothing may be changed.
bool claimsReadOnlyGuard(BuildContext context, WidgetRef ref) {
  if (!ref.read(readOnlyProvider)) return false;
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Your school is in view-only mode, so changes are switched off until the subscription is renewed.')));
  return true;
}

// ── a decision with a required note: reject, send back ───────────────────────────────────────────

/// A dialog asking for the reason of a decision (at least 3 characters), then [onSubmit] runs it. An error stays inside the dialog.
/// Returns true when the decision was saved.
Future<bool> showClaimReasonDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required String noteLabel,
  required Future<void> Function(String note) onSubmit,
  bool destructive = false,
}) async {
  final ok = await showAppDialog<bool>(
    context,
    barrierDismissible: false,
    builder: (_) => _ReasonDialog(title: title, message: message, confirmLabel: confirmLabel, noteLabel: noteLabel, onSubmit: onSubmit, destructive: destructive),
  );
  return ok ?? false;
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.title, required this.message, required this.confirmLabel, required this.noteLabel, required this.onSubmit, required this.destructive});
  final String title;
  final String message;
  final String confirmLabel;
  final String noteLabel;
  final Future<void> Function(String note) onSubmit;
  final bool destructive;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _note = TextEditingController();
  bool _busy = false;
  String? _noteError;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final text = _note.text.trim();
    if (text.length < 3) {
      setState(() => _noteError = 'Write a short reason, at least 3 letters, so the person understands.');
      return;
    }
    setState(() {
      _busy = true;
      _noteError = null;
      _error = null;
    });
    try {
      await widget.onSubmit(text);
      if (mounted) Navigator.pop(context, true);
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
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.message),
            const SizedBox(height: Gaps.md),
            TextField(
              controller: _note,
              enabled: !_busy,
              autofocus: true,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: widget.noteLabel, alignLabelWithHint: true, errorText: _noteError),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: InfoBanner(tone: BannerTone.danger, message: _error!)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          onPressed: _busy ? null : _go,
          style: FilledButton.styleFrom(minimumSize: const Size(120, 48), backgroundColor: widget.destructive ? t.dangerTint : null, foregroundColor: widget.destructive ? t.danger : null),
          child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

// ── one-tap approve of a whole claim ─────────────────────────────────────────────────────────────

/// "Approve EC-2026-0003 as claimed?": the quick path from the queue. [onReview] opens the claim to check the lines first.
/// Returns true when approved.
Future<bool> showQuickApproveDialog(BuildContext context, {required ClaimSummary claim, required String currency, required Future<void> Function(String? note) onApprove, VoidCallback? onReview}) async {
  final ok = await showAppDialog<bool>(context, barrierDismissible: false, builder: (_) => _QuickApprove(claim: claim, currency: currency, onApprove: onApprove, onReview: onReview));
  return ok ?? false;
}

class _QuickApprove extends StatefulWidget {
  const _QuickApprove({required this.claim, required this.currency, required this.onApprove, this.onReview});
  final ClaimSummary claim;
  final String currency;
  final Future<void> Function(String? note) onApprove;
  final VoidCallback? onReview;

  @override
  State<_QuickApprove> createState() => _QuickApproveState();
}

class _QuickApproveState extends State<_QuickApprove> {
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onApprove(_note.text.trim().isEmpty ? null : _note.text.trim());
      if (mounted) Navigator.pop(context, true);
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
    final c = widget.claim;
    return AlertDialog(
      title: Text('Approve ${c.claimNo}?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${formatMinor(c.totalMinor, currency: widget.currency)} for ${c.claimantName}, ${plural(c.lineCount, 'line')}. Every line is approved as claimed and ${c.claimantName.split(' ').first} is told.'),
            if (c.warningCount > 0) Padding(padding: const EdgeInsets.only(top: Gaps.md), child: InfoBanner(tone: BannerTone.warning, icon: Icons.flag_outlined, message: '${plural(c.warningCount, 'thing')} to check on this claim. Open it to see what.')),
            const SizedBox(height: Gaps.md),
            TextField(controller: _note, enabled: !_busy, minLines: 1, maxLines: 3, maxLength: 500, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Note (optional)')),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: InfoBanner(tone: BannerTone.danger, message: _error!)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        if (widget.onReview != null)
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    Navigator.pop(context, false);
                    widget.onReview!();
                  },
            child: const Text('Check lines'),
          ),
        FilledButton(onPressed: _busy ? null : _go, style: FilledButton.styleFrom(minimumSize: const Size(120, 48)), child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Approve')),
      ],
    );
  }
}

// ── approve line by line ─────────────────────────────────────────────────────────────────────────

/// The approval sheet: every line with the amount allowed (edit it, or set 0 to reject the line, with a reason), a note, and the total.
/// [onApprove] sends it; an error stays in the sheet. Returns true when approved.
Future<bool> showApproveSheet(BuildContext context, {required ClaimDetail claim, required String currency, required Future<void> Function(String? note, List<ClaimLineDecision> lines) onApprove}) async {
  final ok = await showAppSheet<bool>(context, builder: (_) => _ApproveSheet(claim: claim, currency: currency, onApprove: onApprove));
  return ok ?? false;
}

class _ApproveSheet extends ConsumerStatefulWidget {
  const _ApproveSheet({required this.claim, required this.currency, required this.onApprove});
  final ClaimDetail claim;
  final String currency;
  final Future<void> Function(String? note, List<ClaimLineDecision> lines) onApprove;

  @override
  ConsumerState<_ApproveSheet> createState() => _ApproveSheetState();
}

class _ApproveSheetState extends ConsumerState<_ApproveSheet> {
  late final List<ApprovalLineDraft> _lines = [for (final l in widget.claim.lines) ApprovalLineDraft.of(l)];
  late final List<TextEditingController> _amounts = [for (final l in _lines) TextEditingController(text: l.amount)];
  late final List<TextEditingController> _reasons = [for (final _ in _lines) TextEditingController()];
  final _note = TextEditingController();
  ApprovalCheck? _shown;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [..._amounts, ..._reasons, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  ApprovalCheck get _check => checkApproval(_lines, currency: widget.currency);

  void _setAmount(int i, String v) => setState(() => _lines[i] = _lines[i].copyWith(amount: v));

  void _setReason(int i, String v) => _lines[i] = _lines[i].copyWith(reason: v);

  void _rejectLine(int i) {
    _amounts[i].text = '0';
    _setAmount(i, '0');
  }

  void _restoreLine(int i) {
    final text = amountFieldText(_lines[i].claimedMinor);
    _amounts[i].text = text;
    setState(() {
      _lines[i] = _lines[i].copyWith(amount: text);
    });
  }

  Future<void> _go() async {
    final check = _check;
    setState(() {
      _shown = check;
      _error = null;
    });
    if (!check.ok) return;
    setState(() => _busy = true);
    try {
      await widget.onApprove(_note.text.trim().isEmpty ? null : _note.text.trim(), check.decisions);
      if (mounted) Navigator.pop(context, true);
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
    final check = _check;
    final shown = _shown;
    final cur = widget.currency;
    final claimed = widget.claim.totalMinor;
    return Padding(
      padding: EdgeInsets.only(bottom: KeyboardInset.of(context)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text('Approve ${widget.claim.claimNo}', style: context.text.titleLarge)),
            const SizedBox(height: 2),
            Text('Change an amount to allow less. Set 0 to reject a line. A reason is needed for each change.', style: context.text.bodySmall),
            const SizedBox(height: Gaps.md),
            for (final (i, l) in widget.claim.lines.indexed) ...[
              _LineEditor(
                index: i,
                line: l,
                currency: cur,
                amount: _amounts[i],
                reason: _reasons[i],
                changed: _lines[i].changed,
                errors: shown?.errors[i] ?? const {},
                enabled: !_busy,
                onAmount: (v) => _setAmount(i, v),
                onReason: (v) => _setReason(i, v),
                onReject: () => _rejectLine(i),
                onRestore: () => _restoreLine(i),
              ),
              const SizedBox(height: Gaps.sm),
            ],
            const SizedBox(height: Gaps.xs),
            TextField(controller: _note, enabled: !_busy, minLines: 1, maxLines: 3, maxLength: 500, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Note to the claimant (optional)')),
            const SizedBox(height: Gaps.sm),
            AppCard(
              tone: CardTone.subtle,
              padding: const EdgeInsets.all(Gaps.md),
              child: Column(
                children: [
                  FactRow('Claimed', formatMinor(claimed, currency: cur)),
                  FactRow('You approve', formatMinor(check.totalMinor, currency: cur), bold: true, valueColor: check.totalMinor < claimed ? t.warning : null),
                ],
              ),
            ),
            if (shown?.general != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: InfoBanner(tone: BannerTone.danger, message: shown!.general!)),
            if (readOnly) const Padding(padding: EdgeInsets.only(top: Gaps.sm), child: InfoBanner(tone: BannerTone.warning, icon: Icons.event_busy_rounded, message: 'Your school is in view-only mode, so decisions are switched off until the subscription is renewed.')),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: InfoBanner(tone: BannerTone.danger, message: _error!)),
            const SizedBox(height: Gaps.lg),
            Row(
              children: [
                Expanded(child: SecondaryButton(label: 'Back', onPressed: _busy ? null : () => Navigator.pop(context, false))),
                const SizedBox(width: Gaps.md),
                Expanded(flex: 2, child: PrimaryButton(label: 'Approve ${formatMinor(check.totalMinor, currency: cur)}', loading: _busy, onPressed: readOnly ? null : _go)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LineEditor extends StatelessWidget {
  const _LineEditor({
    required this.index,
    required this.line,
    required this.currency,
    required this.amount,
    required this.reason,
    required this.changed,
    required this.errors,
    required this.enabled,
    required this.onAmount,
    required this.onReason,
    required this.onReject,
    required this.onRestore,
  });
  final int index;
  final ClaimLine line;
  final String currency;
  final TextEditingController amount;
  final TextEditingController reason;
  final bool changed;
  final Map<String, String> errors;
  final bool enabled;
  final ValueChanged<String> onAmount;
  final ValueChanged<String> onReason;
  final VoidCallback onReject;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final sub = [line.categoryName, if (line.date != null) fmtShort(line.date!), if ((line.vendor ?? '').isNotEmpty) line.vendor!].join('  ·  ');
    return AppCard(
      tone: changed ? CardTone.tinted : CardTone.surface,
      padding: const EdgeInsets.all(Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(line.description, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          Text('$sub  ·  claimed ${formatMinor(line.amountMinor, currency: currency)}', style: context.text.bodySmall),
          const SizedBox(height: Gaps.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: amount,
                  enabled: enabled,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  onChanged: onAmount,
                  decoration: InputDecoration(labelText: 'Allowed amount', errorText: errors['amount'], errorMaxLines: 3),
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: changed ? TextButton(onPressed: enabled ? onRestore : null, child: const Text('Undo')) : TextButton(onPressed: enabled ? onReject : null, style: TextButton.styleFrom(foregroundColor: t.danger), child: const Text('Reject line')),
              ),
            ],
          ),
          if (changed) ...[
            const SizedBox(height: Gaps.sm),
            TextField(controller: reason, enabled: enabled, onChanged: onReason, maxLength: 300, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: 'Reason', errorText: errors['reason'])),
          ],
        ],
      ),
    );
  }
}
