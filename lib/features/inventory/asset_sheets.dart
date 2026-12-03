import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../data/models/staff/people.dart' show StaffMember;
import 'inventory_logic.dart';
import 'inventory_models.dart';
import 'inventory_repository.dart';
import 'inventory_widgets.dart';

/// Every sheet below saves through the repository, and answers true when the server accepted it. The caller refreshes the screen.

class AssignSheet extends ConsumerStatefulWidget {
  const AssignSheet({super.key, required this.asset});
  final AssetDetail asset;
  @override
  ConsumerState<AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends ConsumerState<AssignSheet> {
  StaffMember? _staff;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Assign ${widget.asset.row.tag}',
    subtitle: widget.asset.row.name,
    confirmLabel: 'Assign',
    onSubmit: () async {
      if (_staff == null) return 'Choose who gets it.';
      await ref.read(inventoryRepositoryProvider).assign(widget.asset.id, staffId: _staff!.id, note: _note.text);
      return null;
    },
    children: [
      StaffPickerField(value: _staff, onPicked: (s) => setState(() => _staff = s), label: 'Give to'),
      const SizedBox(height: Gaps.md),
      TextField(
        controller: _note,
        maxLength: 300,
        decoration: const InputDecoration(labelText: 'Note (optional)'),
      ),
    ],
  );
}

class ReturnSheet extends ConsumerStatefulWidget {
  const ReturnSheet({super.key, required this.asset});
  final AssetDetail asset;
  @override
  ConsumerState<ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends ConsumerState<ReturnSheet> {
  String? _location;
  AssetCondition? _condition;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Take ${widget.asset.row.tag} back',
    subtitle: 'From ${widget.asset.row.custodianName ?? 'the custodian'} to the store',
    confirmLabel: 'Take back',
    onSubmit: () async {
      await ref.read(inventoryRepositoryProvider).giveBack(widget.asset.id, locationId: _location, condition: _condition, note: _note.text);
      return null;
    },
    children: [
      LocationDropdown(value: _location, onChanged: (v) => setState(() => _location = v), label: 'Put it in (optional)', allowNone: true),
      const SizedBox(height: Gaps.md),
      Text('Condition on return', style: context.text.labelMedium?.copyWith(color: context.tokens.textSecondary)),
      const SizedBox(height: Gaps.xs),
      Wrap(
        spacing: Gaps.sm,
        runSpacing: Gaps.xs,
        children: [for (final c in AssetCondition.settable) AppChip(label: c.label, selected: _condition == c, onTap: () => setState(() => _condition = _condition == c ? null : c))],
      ),
      const SizedBox(height: Gaps.md),
      TextField(
        controller: _note,
        maxLength: 300,
        decoration: const InputDecoration(labelText: 'Note (optional)'),
      ),
    ],
  );
}

class MoveSheet extends ConsumerStatefulWidget {
  const MoveSheet({super.key, required this.asset});
  final AssetDetail asset;
  @override
  ConsumerState<MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends ConsumerState<MoveSheet> {
  String? _location;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Move ${widget.asset.row.tag}',
    subtitle: 'Now in ${widget.asset.row.locationName ?? 'no place'}',
    confirmLabel: 'Move',
    onSubmit: () async {
      if (_location == null) return 'Choose the place it goes to.';
      await ref.read(inventoryRepositoryProvider).move(widget.asset.id, locationId: _location!, note: _note.text);
      return null;
    },
    children: [
      LocationDropdown(value: _location, onChanged: (v) => setState(() => _location = v), label: 'Move to'),
      const SizedBox(height: Gaps.md),
      TextField(
        controller: _note,
        maxLength: 300,
        decoration: const InputDecoration(labelText: 'Note (optional)'),
      ),
    ],
  );
}

/// Condition and / or status (also "mark found" for a lost asset).
class ConditionSheet extends ConsumerStatefulWidget {
  const ConditionSheet({super.key, required this.asset});
  final AssetDetail asset;
  @override
  ConsumerState<ConditionSheet> createState() => _ConditionSheetState();
}

class _ConditionSheetState extends ConsumerState<ConditionSheet> {
  AssetCondition? _condition;
  AssetStatus? _status;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lost = widget.asset.row.status == AssetStatus.lost;
    final t = context.tokens;
    final statuses = lost ? const [AssetStatus.inUse, AssetStatus.inStore] : AssetStatus.settable;
    return FormSheet(
      title: lost ? 'Mark ${widget.asset.row.tag} found' : 'Condition and status',
      subtitle: widget.asset.row.name,
      confirmLabel: 'Save',
      onSubmit: () async {
        if (_condition == null && _status == null) return 'Pick a condition, a status or both.';
        await ref.read(inventoryRepositoryProvider).setCondition(widget.asset.id, condition: _condition, status: _status, note: _note.text);
        return null;
      },
      children: [
        if (!lost) ...[
          Text('Condition (now ${widget.asset.row.condition.label})', style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
          const SizedBox(height: Gaps.xs),
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.xs,
            children: [for (final c in AssetCondition.settable) AppChip(label: c.label, selected: _condition == c, onTap: () => setState(() => _condition = _condition == c ? null : c))],
          ),
          const SizedBox(height: Gaps.md),
        ],
        Text('Status (now ${widget.asset.row.status.label})', style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
        const SizedBox(height: Gaps.xs),
        Wrap(
          spacing: Gaps.sm,
          runSpacing: Gaps.xs,
          children: [for (final s in statuses) AppChip(label: s.label, selected: _status == s, onTap: () => setState(() => _status = _status == s ? null : s))],
        ),
        const SizedBox(height: Gaps.md),
        TextField(
          controller: _note,
          maxLength: 300,
          decoration: const InputDecoration(labelText: 'Note (optional)'),
        ),
      ],
    );
  }
}

class MaintenanceSheet extends ConsumerStatefulWidget {
  const MaintenanceSheet({super.key, required this.asset});
  final AssetDetail asset;
  @override
  ConsumerState<MaintenanceSheet> createState() => _MaintenanceSheetState();
}

class _MaintenanceSheetState extends ConsumerState<MaintenanceSheet> {
  MaintenanceKind _kind = MaintenanceKind.service;
  final _cost = TextEditingController();
  final _vendor = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _cost.dispose();
    _vendor.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Record maintenance',
    subtitle: '${widget.asset.row.tag} ${widget.asset.row.name}',
    confirmLabel: 'Save record',
    onSubmit: () async {
      final cost = _cost.text.trim().isEmpty ? 0 : parseMoneyMinor(_cost.text);
      if (cost == null) return 'Enter the cost as a number, like 1250 or 1250.50.';
      await ref.read(inventoryRepositoryProvider).recordMaintenance(widget.asset.id, kind: _kind, costMinor: cost, vendor: _vendor.text, note: _note.text);
      return null;
    },
    children: [
      Wrap(
        spacing: Gaps.sm,
        children: [for (final k in MaintenanceKind.values) AppChip(label: k.label, selected: _kind == k, onTap: () => setState(() => _kind = k))],
      ),
      const SizedBox(height: Gaps.md),
      TextField(
        controller: _cost,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Cost (optional)', prefixText: 'Rs '),
      ),
      const SizedBox(height: Gaps.md),
      TextField(
        controller: _vendor,
        maxLength: 120,
        decoration: const InputDecoration(labelText: 'Done by (optional)'),
      ),
      TextField(
        controller: _note,
        maxLength: 500,
        minLines: 1,
        maxLines: 3,
        decoration: const InputDecoration(labelText: 'What was done (optional)'),
      ),
    ],
  );
}

class DisposeSheet extends ConsumerStatefulWidget {
  const DisposeSheet({super.key, required this.asset});
  final AssetDetail asset;
  @override
  ConsumerState<DisposeSheet> createState() => _DisposeSheetState();
}

class _DisposeSheetState extends ConsumerState<DisposeSheet> {
  DisposalType _type = DisposalType.scrapped;
  final _reason = TextEditingController();
  final _value = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Dispose of ${widget.asset.row.tag}?',
    subtitle: 'This is final. The record stays for the books.',
    confirmLabel: 'Dispose',
    destructive: true,
    onSubmit: () async {
      if (_reason.text.trim().length < 3) return 'Write the reason, at least 3 letters.';
      final value = _value.text.trim().isEmpty ? 0 : parseMoneyMinor(_value.text);
      if (value == null) return 'Enter the value received as a number, like 500 or 500.50.';
      await ref.read(inventoryRepositoryProvider).dispose(widget.asset.id, type: _type, reason: _reason.text, valueMinor: value);
      return null;
    },
    children: [
      Wrap(
        spacing: Gaps.sm,
        runSpacing: Gaps.xs,
        children: [for (final k in DisposalType.values) AppChip(label: k.label, selected: _type == k, onTap: () => setState(() => _type = k))],
      ),
      const SizedBox(height: Gaps.md),
      TextField(
        controller: _reason,
        maxLength: 300,
        minLines: 1,
        maxLines: 3,
        decoration: const InputDecoration(labelText: 'Reason'),
      ),
      TextField(
        controller: _value,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Value received (optional)', prefixText: 'Rs '),
      ),
    ],
  );
}
