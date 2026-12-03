import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../management/academics/academics_providers.dart' show managementSectionsProvider;
import '../../data/models/staff/people.dart' show StaffMember;
import 'inventory_logic.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_repository.dart';
import 'inventory_widgets.dart';

/// Issue, Receive or Count in one sheet: two taps and a number. [onDone] gets the item as the server now has it, so the list can show it
/// without refetching.
class StockActionSheet extends ConsumerStatefulWidget {
  const StockActionSheet({super.key, required this.item, required this.action, required this.onDone});
  final StockItem item;
  final StockAction action;
  final ValueChanged<StockItem> onDone;

  @override
  ConsumerState<StockActionSheet> createState() => _StockActionSheetState();
}

class _StockActionSheetState extends ConsumerState<StockActionSheet> {
  final _qty = TextEditingController();
  final _reason = TextEditingController();
  final _reference = TextEditingController();
  final _cost = TextEditingController();
  final _department = TextEditingController();
  PartyType _partyType = PartyType.staff;
  StaffMember? _staff;
  String? _sectionId;
  String? _sectionName;

  @override
  void dispose() {
    _qty.dispose();
    _reason.dispose();
    _reference.dispose();
    _cost.dispose();
    _department.dispose();
    super.dispose();
  }

  StockParty? get _party => switch (_partyType) {
    PartyType.staff => _staff == null ? null : StockParty.staff(_staff!.id, _staff!.name),
    PartyType.classroom => _sectionId == null ? null : StockParty.section(_sectionId!, _sectionName ?? ''),
    PartyType.department => StockParty.department(_department.text),
  };

  StockEntry get _entry {
    final n = parseQuantity(_qty.text);
    return StockEntry(
      action: widget.action,
      quantity: widget.action == StockAction.count ? null : n,
      counted: widget.action == StockAction.count ? n : null,
      party: widget.action == StockAction.issue ? _party : null,
      reason: _reason.text,
      reference: _reference.text,
      unitCostMinor: _cost.text.trim().isEmpty ? null : parseMoneyMinor(_cost.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final t = context.tokens;
    final entry = _entry;
    final after = widget.action == StockAction.count ? entry.counted : (entry.quantity == null ? null : stockAfter(item, entry));
    final negativeOk = ref.watch(allowNegativeStockProvider).value ?? false;
    final verb = switch (widget.action) {
      StockAction.issue => 'Issue',
      StockAction.receive => 'Receive',
      StockAction.count => 'Save count',
    };
    return FormSheet(
      title: '${widget.action.label}: ${item.name}',
      subtitle: 'In stock now: ${item.quantity} ${item.unit}',
      confirmLabel: verb,
      onSubmit: () async {
        final e = _entry;
        if (widget.action == StockAction.receive && _cost.text.trim().isNotEmpty && e.unitCostMinor == null) return 'Enter the cost of one unit as a number, like 12 or 12.50.';
        final problem = validateStockEntry(item, e, allowNegative: negativeOk);
        if (problem != null) return problem;
        final res = await ref.read(inventoryRepositoryProvider).moveStock(item.id, stockMovementBody(e));
        ref.invalidate(itemMovementsProvider(item.id));
        ref.invalidate(inventoryOverviewProvider);
        widget.onDone(res.item);
        return null;
      },
      children: [
        QuantityField(
          controller: _qty,
          label: widget.action == StockAction.count ? 'Quantity on the shelf (${item.unit})' : 'How many (${item.unit})',
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        if (after != null)
          Padding(
            padding: const EdgeInsets.only(top: Gaps.sm),
            child: Text(
              'Stock after: $after ${item.unit}${item.reorderLevel > 0 && after <= item.reorderLevel ? '  (at or below the reorder level ${item.reorderLevel})' : ''}',
              style: context.text.bodySmall?.copyWith(color: item.reorderLevel > 0 && after <= item.reorderLevel ? t.warning : t.textSecondary),
            ),
          ),
        const SizedBox(height: Gaps.md),
        if (widget.action == StockAction.issue) ...[
          Wrap(
            spacing: Gaps.sm,
            children: [for (final p in PartyType.values) AppChip(label: p.label, selected: _partyType == p, onTap: () => setState(() => _partyType = p))],
          ),
          const SizedBox(height: Gaps.sm),
          switch (_partyType) {
            PartyType.staff => StaffPickerField(value: _staff, label: 'Issue to', onPicked: (s) => setState(() => _staff = s)),
            PartyType.department => TextField(
              controller: _department,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Department'),
            ),
            PartyType.classroom => _SectionDropdown(
              value: _sectionId,
              onChanged: (id, name) => setState(() {
                _sectionId = id;
                _sectionName = name;
              }),
            ),
          },
        ],
        if (widget.action == StockAction.receive)
          TextField(
            controller: _cost,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Cost of one unit (optional)', prefixText: 'Rs ', helperText: item.unitCostMinor > 0 ? 'Last: ${moneyText(ref, item.unitCostMinor)}' : null),
          ),
        if (widget.action == StockAction.count)
          TextField(
            controller: _reason,
            maxLength: 300,
            decoration: const InputDecoration(labelText: 'Why does it differ?'),
          ),
        if (widget.action != StockAction.count)
          TextField(
            controller: _reference,
            maxLength: 80,
            decoration: InputDecoration(labelText: widget.action == StockAction.receive ? 'Bill or PO number (optional)' : 'Reference (optional)'),
          ),
      ],
    );
  }
}

class _SectionDropdown extends ConsumerWidget {
  const _SectionDropdown({required this.value, required this.onChanged});
  final String? value;
  final void Function(String? id, String? name) onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = ref.watch(managementSectionsProvider);
    return sections.when(
      data: (list) => DropdownButtonFormField<String>(
        initialValue: list.any((s) => s.id == value) ? value : null,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Class'),
        items: [
          for (final s in list)
            DropdownMenuItem(
              value: s.id,
              child: Text(s.title, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (id) => onChanged(id, list.where((s) => s.id == id).firstOrNull?.title),
      ),
      loading: () => const LinearProgressIndicator(minHeight: 3),
      error: (_, _) => Text('Could not load the classes. Issue to a staff member or a department instead.', style: context.text.bodySmall?.copyWith(color: context.tokens.danger)),
    );
  }
}
