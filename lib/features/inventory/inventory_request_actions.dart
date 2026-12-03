import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../workspace/workspace.dart';
import 'inventory_logic.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_repository.dart';
import 'inventory_widgets.dart';

/// The decisions of a request, as buttons. Which ones show comes from [RequestActionFlags] (permissions + the request's state); the
/// server still decides. [onDone] gets the answered request so the caller can put it straight on screen.
class RequestActionBar extends ConsumerWidget {
  const RequestActionBar({super.key, required this.request, required this.onChanged, this.compact = false});
  final InvRequest request;
  final ValueChanged<InvRequest> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flags = RequestActionFlags.of(request, ref.watch(inventoryAccessProvider));
    if (!flags.any) return const SizedBox.shrink();
    final t = context.tokens;

    Future<void> run(Future<InvRequest> Function(InventoryRepository r) call, String done) async {
      InvRequest? out;
      final ok = await runWrite(context, ref, () async => out = await call(ref.read(inventoryRepositoryProvider)), success: done);
      if (ok && out != null) {
        refreshInventory(ref, requestId: request.id);
        onChanged(out!);
      } else if (!ok) {
        // someone may have decided it first: show what it is now
        refreshInventory(ref, requestId: request.id);
      }
    }

    final buttons = <Widget>[
      if (flags.approve) PrimaryButton(label: 'Approve', icon: Icons.check_rounded, onPressed: () => run((r) => r.approveRequest(request.id), '${request.requestNo} approved.')),
      if (flags.issue)
        (flags.approve
            ? SecondaryButton(label: 'Issue', icon: Icons.outbox_rounded, onPressed: () => _issue(context, ref))
            : PrimaryButton(label: 'Issue', icon: Icons.outbox_rounded, onPressed: () => _issue(context, ref))),
      if (flags.reject)
        OutlinedButton.icon(
          onPressed: () async {
            final note = await showReasonSheet(context, title: 'Reject ${request.requestNo}?', message: '${request.requesterName.split(' ').first} is told why.', confirmLabel: 'Reject');
            if (note != null) await run((r) => r.rejectRequest(request.id, note), '${request.requestNo} rejected.');
          },
          icon: const Icon(Icons.close_rounded),
          label: const Text('Reject'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 48),
            foregroundColor: t.danger,
            side: BorderSide(color: t.danger.withValues(alpha: .5)),
          ),
        ),
      if (flags.cancel) SecondaryButton(label: 'Withdraw request', icon: Icons.undo_rounded, onPressed: () => _cancel(context, ref, run)),
    ];
    return Wrap(
      spacing: Gaps.sm,
      runSpacing: Gaps.sm,
      children: [for (final b in buttons) SizedBox(width: compact ? null : (buttons.length == 1 ? double.infinity : 150), child: b)],
    );
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref, Future<void> Function(Future<InvRequest> Function(InventoryRepository), String) run) async {
    final yes = await confirmAction(context, title: 'Withdraw ${request.requestNo}?', message: 'The store will not see it any more.', confirmLabel: 'Withdraw', destructive: true);
    if (yes) await run((r) => r.cancelRequest(request.id), 'Request withdrawn.');
  }

  Future<void> _issue(BuildContext context, WidgetRef ref) async {
    final done = await showFormSheet(context, (_) => IssueRequestSheet(request: request));
    if (done) {
      refreshInventory(ref, requestId: request.id);
      InvRequest? fresh;
      try {
        fresh = await ref.read(inventoryRepositoryProvider).request(request.id);
      } catch (_) {}
      if (fresh != null) onChanged(fresh);
    }
  }
}

/// Asks for a reason (3+ letters) in a sheet. Returns the text, or null when cancelled.
Future<String?> showReasonSheet(BuildContext context, {required String title, required String message, required String confirmLabel}) async {
  String? result;
  final ok = await showFormSheet(context, (_) => _ReasonSheet(title: title, message: message, confirmLabel: confirmLabel, onText: (v) => result = v));
  return ok ? result : null;
}

class _ReasonSheet extends StatefulWidget {
  const _ReasonSheet({required this.title, required this.message, required this.confirmLabel, required this.onText});
  final String title;
  final String message;
  final String confirmLabel;
  final ValueChanged<String> onText;
  @override
  State<_ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends State<_ReasonSheet> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: widget.title,
    subtitle: widget.message,
    confirmLabel: widget.confirmLabel,
    destructive: true,
    onSubmit: () async {
      if (_c.text.trim().length < 3) return 'Write a short reason, at least 3 letters.';
      widget.onText(_c.text.trim());
      return null;
    },
    children: [
      TextField(
        controller: _c,
        autofocus: true,
        minLines: 2,
        maxLines: 4,
        maxLength: 300,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Reason', alignLabelWithHint: true),
      ),
    ],
  );
}

/// Issue the requested item: the quantity (default the requested one) and, for a request that named something not in the catalogue, the
/// stock item to take it from.
class IssueRequestSheet extends ConsumerStatefulWidget {
  const IssueRequestSheet({super.key, required this.request});
  final InvRequest request;
  @override
  ConsumerState<IssueRequestSheet> createState() => _IssueRequestSheetState();
}

class _IssueRequestSheetState extends ConsumerState<IssueRequestSheet> {
  late final _qty = TextEditingController(text: '${widget.request.quantity ?? 1}');
  final _note = TextEditingController();
  StockItem? _item;
  String _q = '';

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final needsItem = widget.request.itemId == null;
    final items = needsItem ? ref.watch(stockListProvider((q: _q, lowStock: false, categoryId: null, locationId: null))) : null;
    return FormSheet(
      title: 'Issue ${widget.request.requestNo}',
      subtitle: widget.request.headline,
      confirmLabel: 'Issue to ${widget.request.requesterName.split(' ').first}',
      onSubmit: () async {
        final q = parseQuantity(_qty.text);
        if (q == null || q < 1) return 'Enter how many to issue.';
        if (needsItem && _item == null) return 'Pick the stock item to issue.';
        await ref.read(inventoryRepositoryProvider).issueRequest(widget.request.id, itemId: needsItem ? _item!.id : null, quantity: q, note: _note.text);
        return null;
      },
      children: [
        if (needsItem) ...[
          Text('"${widget.request.itemName ?? 'Something not in the catalogue'}" is not a stock item yet. Pick the one to take it from.', style: context.text.bodySmall),
          const SizedBox(height: Gaps.sm),
          AppSearchField(hint: 'Search stock', onChanged: (v) => setState(() => _q = v.trim())),
          const SizedBox(height: Gaps.sm),
          if (_item != null) StatusChip('${_item!.name}: ${_item!.quantity} ${_item!.unit} in stock', tone: StatusTone.brand, icon: Icons.check_rounded),
          SizedBox(
            height: 160,
            child: items?.when(
              data: (d) => ListView(
                children: [for (final i in d.items.take(20)) ListRow(title: i.name, subtitle: '${i.quantity} ${i.unit} in stock', dense: true, chevron: false, onTap: () => setState(() => _item = i))],
              ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => const Center(child: Text('Could not load stock.')),
            ),
          ),
          const SizedBox(height: Gaps.sm),
        ],
        QuantityField(controller: _qty, label: 'Quantity to issue'),
        const SizedBox(height: Gaps.md),
        TextField(
          controller: _note,
          maxLines: 2,
          maxLength: 300,
          decoration: const InputDecoration(labelText: 'Note (optional)'),
        ),
      ],
    );
  }
}
