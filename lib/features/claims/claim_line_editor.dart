import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/claims.dart';
import '../workspace/workspace.dart';
import 'claim_receipts.dart';
import 'claims_logic.dart';

/// A tappable date field in the style of the other forms.
class ClaimDayField extends StatelessWidget {
  const ClaimDayField({super.key, required this.label, required this.value, required this.onTap, this.error});
  final String label;
  final DateTime? value;
  final VoidCallback? onTap;
  final String? error;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$label: ${value == null ? 'not chosen' : fmtFull(value!)}',
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: Radii.field,
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, errorText: error, errorMaxLines: 3, suffixIcon: const Icon(Icons.event_outlined)),
        child: Text(value == null ? 'Pick a date' : fmtDay(value!), style: context.text.bodyLarge?.copyWith(color: value == null ? context.tokens.textTertiary : null)),
      ),
    ),
  );
}

/// The currency symbol the app shows for [currency] (`₹`, `$`, or the code).
String currencySymbol(String currency) => formatMinor(0, currency: currency).replaceAll('0', '').trim();

/// Chooses a category from a sheet: the name, whether a receipt is needed and the limit, with the current choice ticked.
Future<String?> showClaimCategorySheet(BuildContext context, {required List<ClaimCategory> categories, required String? selectedId, required String currency}) {
  return showAppSheet<String>(
    context,
    builder: (ctx) => SheetFrame(
      title: 'Category',
      child: Column(
        children: [
          for (final c in categories)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: IconTile(icon: Icons.sell_outlined, size: 36, iconSize: 20, color: c.id == selectedId ? ctx.tokens.brand.bright : null),
              title: Text(c.name),
              subtitle: Text([c.requiresReceipt ? 'Receipt needed' : 'Receipt optional', if (c.limitMinor != null) 'Limit ${formatMinor(c.limitMinor!, currency: currency)} per claim'].join('  ·  ')),
              trailing: c.id == selectedId ? Icon(Icons.check_circle_rounded, color: ctx.tokens.brand.solid) : null,
              onTap: () => Navigator.pop(ctx, c.id),
            ),
        ],
      ),
    ),
  );
}

/// One expense line of the form. Collapsed it is a summary row; expanded it has every field. The text lives in controllers here and every
/// edit is reported through [onChanged] with the whole [LineDraft].
class ClaimLineEditor extends ConsumerStatefulWidget {
  const ClaimLineEditor({
    super.key,
    required this.index,
    required this.draft,
    required this.categories,
    required this.currency,
    required this.expanded,
    required this.errors,
    required this.enabled,
    required this.onChanged,
    required this.onToggle,
    required this.onBusy,
    this.limitNote,
    this.onDuplicate,
    this.onRemove,
  });

  final int index;
  final LineDraft draft;

  /// The categories that can be chosen (the active ones, plus the line's own when it was retired).
  final List<ClaimCategory> categories;
  final String currency;
  final bool expanded;
  final Map<String, String> errors;
  final bool enabled;
  final ValueChanged<LineDraft> onChanged;
  final VoidCallback onToggle;
  final ValueChanged<bool> onBusy;

  /// Set when this line's category is over its per-claim limit (shown under the category, in the warning colour).
  final String? limitNote;
  final VoidCallback? onDuplicate;
  final VoidCallback? onRemove;

  @override
  ConsumerState<ClaimLineEditor> createState() => _ClaimLineEditorState();
}

class _ClaimLineEditorState extends ConsumerState<ClaimLineEditor> {
  late final TextEditingController _description = TextEditingController(text: widget.draft.description);
  late final TextEditingController _amount = TextEditingController(text: widget.draft.amount);
  late final TextEditingController _vendor = TextEditingController(text: widget.draft.vendor);
  late final TextEditingController _billNo = TextEditingController(text: widget.draft.billNo);

  /// A receipt is being uploaded: the fields stay alive (hidden when collapsed) so the new file is not lost.
  bool _uploading = false;

  void _busy(bool v) {
    if (mounted) setState(() => _uploading = v);
    widget.onBusy(v);
  }

  @override
  void dispose() {
    for (final c in [_description, _amount, _vendor, _billNo]) {
      c.dispose();
    }
    super.dispose();
  }

  ClaimCategory? get _category {
    final id = widget.draft.categoryId;
    if (id == null) return null;
    for (final c in widget.categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// The draft with the current text and any overrides.
  LineDraft _build({DateTime? date, String? categoryId, List<ReceiptDraft>? receipts}) => widget.draft.copyWith(date: date, categoryId: categoryId, receipts: receipts, description: _description.text, amount: _amount.text, vendor: _vendor.text, billNo: _billNo.text);

  void _typed() => widget.onChanged(_build());

  Future<void> _pickDate() async {
    final now = appNow();
    final today = DateTime(now.year, now.month, now.day);
    final d = await pickDay(context, initial: widget.draft.date ?? today, firstDate: DateTime(today.year - 1, today.month, today.day), lastDate: today, help: 'Date of the expense');
    if (d != null) widget.onChanged(_build(date: d));
  }

  Future<void> _pickCategory() async {
    final id = await showClaimCategorySheet(context, categories: widget.categories, selectedId: widget.draft.categoryId, currency: widget.currency);
    if (id != null) widget.onChanged(_build(categoryId: id));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final d = widget.draft;
    final cat = _category;
    final hasErrors = widget.errors.isNotEmpty;
    final minor = parseAmountMinor(d.amount);
    final title = d.description.trim().isEmpty ? 'Expense ${widget.index + 1}' : d.description.trim();
    final sub = [cat?.name ?? 'No category', if (d.date != null) fmtShort(d.date!)].join('  ·  ');
    return AppCard(
      tone: widget.expanded ? CardTone.raised : CardTone.surface,
      padding: EdgeInsets.zero,
      semanticLabel: 'Expense ${widget.index + 1}, $title',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // header row
          InkWell(
            onTap: widget.onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.xs, Gaps.sm),
              child: Row(
                children: [
                  IconTile(icon: hasErrors ? Icons.error_outline_rounded : Icons.receipt_long_outlined, size: 36, iconSize: 20, color: hasErrors ? t.danger : null),
                  const SizedBox(width: Gaps.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                        Text(hasErrors && !widget.expanded ? 'Needs attention' : sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall?.copyWith(color: hasErrors && !widget.expanded ? t.danger : null)),
                      ],
                    ),
                  ),
                  if (minor != null) Padding(padding: const EdgeInsets.only(left: Gaps.sm), child: Text(formatMinor(minor, currency: widget.currency), style: figureStyle(context, size: 15))),
                  if (widget.onDuplicate != null || widget.onRemove != null)
                    PopupMenuButton<String>(
                      tooltip: 'More for expense ${widget.index + 1}',
                      enabled: widget.enabled,
                      onSelected: (v) => v == 'copy' ? widget.onDuplicate?.call() : widget.onRemove?.call(),
                      itemBuilder: (_) => [
                        if (widget.onDuplicate != null) const PopupMenuItem(value: 'copy', child: Text('Copy this expense')),
                        if (widget.onRemove != null) const PopupMenuItem(value: 'remove', child: Text('Remove this expense')),
                      ],
                    )
                  else
                    Padding(padding: const EdgeInsets.all(Gaps.sm), child: Icon(widget.expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: t.textTertiary)),
                ],
              ),
            ),
          ),
          if (widget.expanded || _uploading)
            Offstage(
              offstage: !widget.expanded,
              child: Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.xs, Gaps.md, Gaps.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClaimDayField(label: 'Date of expense', value: d.date, error: widget.errors['date'], onTap: widget.enabled ? _pickDate : null),
                  const SizedBox(height: Gaps.md),
                  Semantics(
                    button: true,
                    label: 'Category: ${cat?.name ?? 'not chosen'}',
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: widget.enabled ? _pickCategory : null,
                      borderRadius: Radii.field,
                      child: InputDecorator(
                        decoration: InputDecoration(labelText: 'Category', errorText: widget.errors['category'], errorMaxLines: 2, helperText: widget.limitNote ?? (cat?.limitMinor == null ? null : 'Limit ${formatMinor(cat!.limitMinor!, currency: widget.currency)} per claim'), helperMaxLines: 3, helperStyle: widget.limitNote == null ? null : TextStyle(color: t.warning), suffixIcon: const Icon(Icons.arrow_drop_down_rounded)),
                        child: Text(cat?.name ?? 'Choose a category', style: context.text.bodyLarge?.copyWith(color: cat == null ? t.textTertiary : null)),
                      ),
                    ),
                  ),
                  const SizedBox(height: Gaps.md),
                  TextField(
                    controller: _description,
                    enabled: widget.enabled,
                    onChanged: (_) => _typed(),
                    maxLength: 300,
                    maxLines: 2,
                    minLines: 1,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(labelText: 'What was it for?', counterText: '', errorText: widget.errors['description'], errorMaxLines: 2),
                  ),
                  const SizedBox(height: Gaps.sm),
                  TextField(
                    controller: _amount,
                    enabled: widget.enabled,
                    onChanged: (_) => _typed(),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    decoration: InputDecoration(labelText: 'Amount', prefixText: '${currencySymbol(widget.currency)} ', errorText: widget.errors['amount'], errorMaxLines: 3),
                  ),
                  const SizedBox(height: Gaps.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(controller: _vendor, enabled: widget.enabled, onChanged: (_) => _typed(), maxLength: 120, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: 'Shop or vendor', counterText: '', errorText: widget.errors['vendor'])),
                      ),
                      const SizedBox(width: Gaps.sm),
                      Expanded(
                        flex: 2,
                        child: TextField(controller: _billNo, enabled: widget.enabled, onChanged: (_) => _typed(), maxLength: 60, decoration: InputDecoration(labelText: 'Bill no.', counterText: '', errorText: widget.errors['billNo'])),
                      ),
                    ],
                  ),
                  const SizedBox(height: Gaps.md),
                  ReceiptField(
                    receipts: d.receipts,
                    enabled: widget.enabled,
                    required: cat?.requiresReceipt ?? false,
                    error: widget.errors['receipts'],
                    onBusy: _busy,
                    onChanged: (r) => widget.onChanged(_build(receipts: r)),
                  ),
                ],
              ),
            ),
            ),
        ],
      ),
    );
  }
}
