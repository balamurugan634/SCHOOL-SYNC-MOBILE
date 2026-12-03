import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import 'complaint_models.dart';
import 'complaint_widgets.dart';

/// "It is sorted": close with an optional rating (a closed complaint that was never rated asks for the rating only: [rateOnly]).
/// Returns the rating and comment, or null when cancelled.
Future<({int? rating, String comment})?> askCloseComplaint(BuildContext context, {required bool rateOnly}) =>
    showAppDialog<({int? rating, String comment})>(context, builder: (_) => _CloseDialog(rateOnly: rateOnly));

class _CloseDialog extends StatefulWidget {
  const _CloseDialog({required this.rateOnly});
  final bool rateOnly;

  @override
  State<_CloseDialog> createState() => _CloseDialogState();
}

class _CloseDialogState extends State<_CloseDialog> {
  final _comment = TextEditingController();
  int? _rating;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rateOnly = widget.rateOnly;
    return AlertDialog(
      scrollable: true,
      title: Text(rateOnly ? 'How did we do?' : 'Is it sorted?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rateOnly ? 'Rate how the school handled this.' : 'Closing tells the school you are satisfied. You can still reopen it for a while if the problem comes back.'),
          const SizedBox(height: Gaps.md),
          Text('How did the school handle it?${rateOnly ? '' : ' (optional)'}', style: context.text.labelMedium),
          ComplaintStars(value: _rating, onChanged: (n) => setState(() => _rating = n)),
          const SizedBox(height: Gaps.sm),
          TextField(controller: _comment, minLines: 2, maxLines: 4, maxLength: ComplaintLimits.commentMax, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Anything to add? (optional)')),
        ],
      ),
      actions: [
        TextButton(autofocus: true, onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: rateOnly && _rating == null ? null : () => Navigator.pop(context, (rating: _rating, comment: _comment.text.trim())),
          style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
          child: Text(rateOnly ? 'Send rating' : 'Close it'),
        ),
      ],
    );
  }
}

/// "What is still wrong?" (3+ letters). Returns the reason, or null when cancelled.
Future<String?> askReopenReason(BuildContext context) => showAppDialog<String>(context, builder: (_) => const _ReopenDialog());

class _ReopenDialog extends StatefulWidget {
  const _ReopenDialog();

  @override
  State<_ReopenDialog> createState() => _ReopenDialogState();
}

class _ReopenDialogState extends State<_ReopenDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Reopen this complaint'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Tell the school what is still wrong.'),
        const SizedBox(height: Gaps.md),
        TextField(controller: _reason, minLines: 3, maxLines: 5, maxLength: 4000, autofocus: true, textCapitalization: TextCapitalization.sentences, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'What is still wrong?', alignLabelWithHint: true)),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _reason.text.trim().length < 3 ? null : () => Navigator.pop(context, _reason.text.trim()), style: FilledButton.styleFrom(minimumSize: const Size(120, 48)), child: const Text('Reopen')),
    ],
  );
}

/// A handler marks a complaint resolved, with an optional public message to the family. Returns the message ('' for none), or null when cancelled.
Future<String?> askResolveMessage(BuildContext context) => showAppDialog<String>(context, builder: (_) => const _ResolveDialog());

class _ResolveDialog extends StatefulWidget {
  const _ResolveDialog();

  @override
  State<_ResolveDialog> createState() => _ResolveDialogState();
}

class _ResolveDialogState extends State<_ResolveDialog> {
  final _message = TextEditingController();

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Mark as resolved'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Tell the family what was done. They can confirm it is sorted, or reopen it for a while.'),
        const SizedBox(height: Gaps.md),
        TextField(controller: _message, minLines: 3, maxLines: 5, maxLength: 4000, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Message to the family (optional)', alignLabelWithHint: true)),
      ],
    ),
    actions: [
      TextButton(autofocus: true, onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () => Navigator.pop(context, _message.text.trim()), style: FilledButton.styleFrom(minimumSize: const Size(120, 48)), child: const Text('Mark as resolved')),
    ],
  );
}

/// One choice in a [pickOne] sheet.
class ComplaintChoice<T> {
  const ComplaintChoice(this.value, this.label, {this.caption});
  final T value;
  final String label;
  final String? caption;
}

/// A short chooser sheet (assignee, priority, category): returns the value chosen, or null when closed.
/// Wrap the value in a record when "no value" (a null) must be a choice of its own, as unassigning does.
Future<T?> pickOne<T>(BuildContext context, {required String title, required List<ComplaintChoice<T>> choices, T? selected}) => showAppSheet<T>(
  context,
  builder: (sheet) => SheetFrame(
    title: title,
    child: Column(
      children: [
        for (final c in choices)
          Padding(
            padding: const EdgeInsets.only(bottom: Gaps.sm),
            child: AppCard(
              tone: c.value == selected ? CardTone.tinted : CardTone.surface,
              padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
              semanticLabel: c.value == selected ? '${c.label}, selected' : c.label,
              onTap: () => Navigator.of(sheet).pop(c.value),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [Text(c.label, style: sheet.text.titleSmall), if (c.caption != null && c.caption!.isNotEmpty) Text(c.caption!, style: sheet.text.bodySmall)],
                    ),
                  ),
                  if (c.value == selected) Icon(Icons.check_rounded, color: sheet.tokens.brand.ink),
                ],
              ),
            ),
          ),
      ],
    ),
  ),
);
