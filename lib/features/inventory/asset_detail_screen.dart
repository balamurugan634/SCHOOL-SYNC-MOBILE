import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../workspace/workspace.dart';
import 'asset_sheets.dart';
import 'inventory_logic.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_routes.dart';
import 'inventory_widgets.dart';

/// One asset (`/inventory/assets/:id`, what `inventory.asset_assigned` and `inventory.maintenance_due` open). Managers get the whole record,
/// the timeline and the actions; a custodian who cannot see the register gets their own copy with "Report a problem".
class AssetDetailScreen extends ConsumerWidget {
  const AssetDetailScreen({super.key, required this.assetId});
  final String assetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(inventoryAccessProvider);
    if (!access.canView) return _MineView(assetId: assetId);
    final value = ref.watch(assetDetailProvider(assetId));
    return StaffFrame(
      title: 'Asset',
      body: AsyncBody<AssetDetail>(
        value: value,
        onRetry: () => ref.invalidate(assetDetailProvider(assetId)),
        data: (a) => _Body(asset: a, access: access),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.asset, required this.access});
  final AssetDetail asset;
  final InventoryAccess access;

  Future<void> _do(BuildContext context, WidgetRef ref, Widget Function() sheet, String done) async {
    final ok = await showFormSheet(context, (_) => sheet());
    if (ok) {
      refreshInventory(ref, assetId: asset.id);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = asset;
    final r = a.row;
    final flags = AssetActionFlags.of(a, access);
    final due = dueText(r.nextMaintenanceDue);
    final warrantyLeft = daysUntil(r.warrantyUntil, appNow());
    final readOnly = ref.watch(readOnlyProvider);
    Widget action(IconData icon, String label, VoidCallback onTap) => SizedBox(
      width: 160,
      child: SecondaryButton(label: label, icon: icon, onPressed: readOnly ? null : onTap),
    );
    return RefreshScroll(
      onRefresh: () async {
        ref.invalidate(assetDetailProvider(a.id));
        try {
          await ref.read(assetDetailProvider(a.id).future);
        } catch (_) {}
      },
      children: [
        const ReadOnlyBanner(),
        Text(r.tag, style: context.text.labelLarge?.copyWith(color: context.tokens.textSecondary)),
        Text(r.name, style: context.text.headlineSmall),
        const SizedBox(height: Gaps.sm),
        Wrap(
          spacing: Gaps.sm,
          runSpacing: Gaps.xs,
          children: [
            AssetStatusChip(r.status),
            StatusChip(r.condition.label, tone: conditionTone(r.condition)),
            if (due != null && due.tone != StatusTone.neutral) StatusChip('Service: ${due.text}', tone: due.tone, icon: Icons.build_outlined),
            if (warrantyLeft != null && warrantyLeft < 0) const StatusChip('Warranty ended', tone: StatusTone.neutral),
          ],
        ),
        if (a.photos.isNotEmpty) ...[const SizedBox(height: Gaps.md), PhotoStrip(a.photos)],
        if (flags.any) ...[
          const SizedBox(height: Gaps.md),
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.sm,
            children: [
              if (flags.assign) action(Icons.person_add_alt_1_outlined, 'Assign', () => _do(context, ref, () => AssignSheet(asset: a), 'Assigned.')),
              if (flags.giveBack) action(Icons.assignment_return_outlined, 'Take back', () => _do(context, ref, () => ReturnSheet(asset: a), 'Taken back to the store.')),
              if (flags.move) action(Icons.drive_file_move_outlined, 'Move', () => _do(context, ref, () => MoveSheet(asset: a), 'Moved.')),
              if (flags.markFound)
                action(Icons.search_rounded, 'Mark found', () => _do(context, ref, () => ConditionSheet(asset: a), 'Marked found.'))
              else if (flags.condition)
                action(Icons.health_and_safety_outlined, 'Condition', () => _do(context, ref, () => ConditionSheet(asset: a), 'Saved.')),
              if (flags.maintenance) action(Icons.build_outlined, 'Maintenance', () => _do(context, ref, () => MaintenanceSheet(asset: a), 'Maintenance recorded.')),
              if (flags.dispose) action(Icons.delete_outline_rounded, 'Dispose', () => _do(context, ref, () => DisposeSheet(asset: a), 'Disposed.')),
            ],
          ),
        ],
        const SectionHeadRow(title: 'Details'),
        AppCard(
          child: Column(
            children: [
              FactLine('Category', r.categoryName),
              FactLine('Make and model', r.makeModel),
              FactLine('Serial number', r.serialNo),
              FactLine('Place', r.locationName),
              FactRow('Custodian', r.custodianName ?? 'Common use'),
              if (a.purchaseDate != null) FactRow('Bought', fmtShort(a.purchaseDate!)),
              FactLine('Vendor', a.vendor),
              FactLine('Invoice', a.invoiceNo),
              if (r.costMinor > 0) FactRow('Cost', moneyText(ref, r.costMinor)),
              if (a.depreciated) FactRow('Book value today', moneyText(ref, r.bookValueMinor)),
              if (r.warrantyUntil != null) FactRow('Warranty until', fmtShort(r.warrantyUntil!)),
              if (a.lastVerifiedOn != null) FactRow('Last checked', fmtShort(a.lastVerifiedOn!)),
              FactLine('Notes', a.notes),
            ],
          ),
        ),
        if (a.disposal != null) ...[
          const SectionHeadRow(title: 'Disposed'),
          AppCard(
            tone: CardTone.subtle,
            child: Column(
              children: [
                FactRow('How', a.disposal!.type.label),
                if (a.disposal!.on != null) FactRow('On', fmtShort(a.disposal!.on!)),
                FactRow('Reason', a.disposal!.reason),
                FactRow('Value received', moneyText(ref, a.disposal!.valueMinor)),
              ],
            ),
          ),
        ],
        const SectionHeadRow(title: 'Maintenance'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FactRow('Schedule', a.maintenanceEveryMonths == null ? 'None' : 'Every ${plural(a.maintenanceEveryMonths!, 'month')}'),
              if (r.nextMaintenanceDue != null) FactRow('Next due', '${fmtShort(r.nextMaintenanceDue!)}${due == null ? '' : '  (${due.text})'}'),
              if (a.records.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Gaps.sm),
                  child: Text('No records yet.', style: context.text.bodySmall),
                ),
              for (final m in a.records.take(5))
                Padding(
                  padding: const EdgeInsets.only(top: Gaps.sm),
                  child: Text(
                    '${m.doneOn == null ? '' : '${fmtShort(m.doneOn!)}  ·  '}${m.kind.label}${m.costMinor > 0 ? '  ·  ${moneyText(ref, m.costMinor)}' : ''}${m.vendor == null ? '' : '  ·  ${m.vendor}'}${m.note == null ? '' : '\n${m.note}'}',
                    style: context.text.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        const SectionHeadRow(title: 'Timeline'),
        if (a.timeline.isEmpty)
          const QuietCard('Nothing has happened to this asset yet.', icon: Icons.history_rounded)
        else
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.sm),
            child: Column(
              children: [
                for (final e in a.timeline)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(_eventIcon(e.kind), size: 18, color: context.tokens.textSecondary),
                        const SizedBox(width: Gaps.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(e.summary, style: context.text.bodyMedium),
                              Text([if (e.at != null) fmtDateTime(e.at!), if (e.actorName != null) e.actorName!].join('  ·  '), style: context.text.bodySmall),
                              if (e.note != null && e.note!.isNotEmpty) Text(e.note!, style: context.text.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (flags.reportProblem && !a.disposed)
          Padding(
            padding: const EdgeInsets.only(top: Gaps.lg),
            child: SecondaryButton(
              label: 'Report a problem',
              icon: Icons.report_problem_outlined,
              onPressed: () => context.push(InventoryRoutes.newRequest(kind: RequestKind.problem, assetId: a.id)),
            ),
          ),
      ],
    );
  }

  static IconData _eventIcon(String kind) => switch (kind) {
    'assigned' => Icons.person_add_alt_1_outlined,
    'returned' => Icons.assignment_return_outlined,
    'moved' => Icons.drive_file_move_outlined,
    'condition' || 'status' => Icons.health_and_safety_outlined,
    'maintenance_scheduled' || 'maintenance_done' || 'repaired' => Icons.build_outlined,
    'disposed' => Icons.delete_outline_rounded,
    'verified' => Icons.fact_check_outlined,
    'problem' => Icons.report_problem_outlined,
    _ => Icons.circle_outlined,
  };
}

/// What a custodian without register access sees: their own copy from "my assets".
class _MineView extends ConsumerWidget {
  const _MineView({required this.assetId});
  final String assetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(myInventoryProvider);
    return StaffFrame(
      title: 'My asset',
      body: AsyncBody<MyInventory>(
        value: mine,
        onRetry: () => ref.invalidate(myInventoryProvider),
        data: (d) {
          final a = d.assets.where((e) => e.id == assetId).firstOrNull;
          if (a == null) return const EmptyState(icon: Icons.inventory_2_outlined, title: 'Not assigned to you', message: 'This asset is not with you any more.', compact: true);
          final due = dueText(a.nextMaintenanceDue);
          return ListView(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
            children: [
              Text(a.tag, style: context.text.labelLarge?.copyWith(color: context.tokens.textSecondary)),
              Text(a.name, style: context.text.headlineSmall),
              const SizedBox(height: Gaps.sm),
              Wrap(
                spacing: Gaps.sm,
                children: [
                  AssetStatusChip(a.status),
                  StatusChip(a.condition.label, tone: conditionTone(a.condition)),
                  if (a.openProblem) const StatusChip('Problem reported', tone: StatusTone.warning),
                ],
              ),
              const SizedBox(height: Gaps.md),
              AppCard(
                child: Column(
                  children: [
                    FactLine('Category', a.categoryName),
                    FactLine('Make and model', [a.make, a.model].whereType<String>().join(' ')),
                    FactLine('Serial number', a.serialNo),
                    FactLine('Place', a.locationName),
                    if (a.warrantyUntil != null) FactRow('Warranty until', fmtShort(a.warrantyUntil!)),
                    if (due != null) FactRow('Next service', '${fmtShort(a.nextMaintenanceDue!)}  (${due.text})'),
                  ],
                ),
              ),
              const SizedBox(height: Gaps.lg),
              if (!a.openProblem)
                PrimaryButton(
                  label: 'Report a problem',
                  icon: Icons.report_problem_outlined,
                  onPressed: () => context.push(InventoryRoutes.newRequest(kind: RequestKind.problem, assetId: a.id)),
                ),
            ],
          );
        },
      ),
    );
  }
}
