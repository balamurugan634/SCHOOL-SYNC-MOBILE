import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../workspace/workspace.dart';
import 'inventory_logic.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_repository.dart';
import 'inventory_routes.dart';
import 'inventory_widgets.dart';

/// Stocktakes: open ones first, a button to start one for a place.
class StocktakesScreen extends ConsumerWidget {
  const StocktakesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(inventoryAccessProvider);
    if (!access.canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('Stocktake')),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role cannot run a stocktake.'),
      );
    }
    final list = ref.watch(stocktakeListProvider(null));
    return StaffFrame(
      title: 'Stocktake',
      fab: access.canCreate ? FloatingActionButton.extended(onPressed: () => _start(context, ref), icon: const Icon(Icons.playlist_add_check_rounded), label: const Text('Start a stocktake')) : null,
      body: AsyncBody<CursorList<StocktakeSummary>>(
        value: list,
        onRetry: () => ref.invalidate(stocktakeListProvider(null)),
        isEmpty: (d) => d.items.isEmpty,
        empty: const EmptyState(icon: Icons.fact_check_outlined, title: 'No stocktakes yet', message: 'Start one for a room or store, then tick what you find.', compact: true),
        data: (d) => RefreshScroll(
          onRefresh: () async {
            ref.invalidate(stocktakeListProvider(null));
            try {
              await ref.read(stocktakeListProvider(null).future);
            } catch (_) {}
          },
          children: [
            for (final s in d.items)
              Padding(
                padding: const EdgeInsets.only(bottom: Gaps.sm),
                child: AppCard(
                  onTap: () => context.push(InventoryRoutes.stocktake(s.id)),
                  padding: const EdgeInsets.all(Gaps.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ChipLine(
                        chip: StatusChip(s.status.label, tone: s.status == StocktakeStatus.open ? StatusTone.warning : (s.status == StocktakeStatus.closed ? StatusTone.success : StatusTone.neutral)),
                        child: Text(s.no, style: context.text.labelLarge?.copyWith(color: context.tokens.textSecondary)),
                      ),
                      Text(s.title ?? s.locationName, style: context.text.titleMedium),
                      if (s.title != null) Text(s.locationName, style: context.text.bodySmall),
                      const SizedBox(height: Gaps.sm),
                      MeterBar(value: s.progress, label: '${s.doneLines} of ${s.totalLines}'),
                      if (s.startedAt != null)
                        Padding(
                          padding: const EdgeInsets.only(top: Gaps.xs),
                          child: Text('Started ${fmtShort(s.startedAt!)}', style: context.text.bodySmall),
                        ),
                    ],
                  ),
                ),
              ),
            CursorFooter(list: d, onMore: () => ref.read(stocktakeListProvider(null).notifier).loadMore()),
          ],
        ),
      ),
    );
  }

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    String? id;
    final ok = await showFormSheet(context, (_) => _StartSheet(onStarted: (v) => id = v));
    if (ok && id != null && context.mounted) {
      refreshInventory(ref);
      unawaited(context.push(InventoryRoutes.stocktake(id!)));
    }
  }
}

class _StartSheet extends ConsumerStatefulWidget {
  const _StartSheet({required this.onStarted});
  final ValueChanged<String> onStarted;
  @override
  ConsumerState<_StartSheet> createState() => _StartSheetState();
}

class _StartSheetState extends ConsumerState<_StartSheet> {
  String? _location;
  bool _assets = true;
  bool _items = true;

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Start a stocktake',
    subtitle: 'The list of what should be there is frozen now.',
    confirmLabel: 'Start',
    onSubmit: () async {
      if (_location == null) return 'Choose the place to count.';
      if (!_assets && !_items) return 'Count the assets, the stock, or both.';
      final d = await ref.read(inventoryRepositoryProvider).startStocktake(locationId: _location!, includeAssets: _assets, includeItems: _items);
      widget.onStarted(d.summary.id);
      return null;
    },
    children: [
      LocationDropdown(value: _location, onChanged: (v) => setState(() => _location = v), label: 'Place'),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Assets'), value: _assets, onChanged: (v) => setState(() => _assets = v)),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Stock items'), value: _items, onChanged: (v) => setState(() => _items = v)),
    ],
  );
}

/// The phone-friendly checklist: tick every asset found, missing or damaged; type the count of every stock item. Marks are saved as they are
/// made (the screen shows them at once and puts them back if the server refuses), so nothing is lost when the app closes.
class StocktakeScreen extends ConsumerStatefulWidget {
  const StocktakeScreen({super.key, required this.stocktakeId});
  final String stocktakeId;
  @override
  ConsumerState<StocktakeScreen> createState() => _StocktakeScreenState();
}

class _StocktakeScreenState extends ConsumerState<StocktakeScreen> {
  /// Local view of the lines while the screen is open: id -> line.
  final Map<String, StocktakeLine> _local = {};
  bool _pendingFirst = true;
  String _q = '';

  List<StocktakeLine> _merged(StocktakeDetail d) => [for (final l in d.lines) _local[l.id] ?? l];

  Future<void> _save(StocktakeDetail d, StocktakeLine before, StocktakeLine after, StocktakeTick tick) async {
    setState(() => _local[before.id] = after);
    try {
      if (ref.read(readOnlyProvider)) throw StateError('read-only');
      await ref.read(inventoryRepositoryProvider).countLines(widget.stocktakeId, [tick]);
      ref.invalidate(stocktakeListProvider);
    } catch (e) {
      if (!mounted) return;
      setState(() => _local[before.id] = before);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e is StateError ? 'Your school is in view-only mode, so changes are switched off.' : friendlyError(e))));
    }
  }

  Future<void> _count(StocktakeDetail d, StocktakeLine line) async {
    final c = TextEditingController(text: line.countedQuantity?.toString() ?? '');
    final value = await showAppDialog<int?>(
      context,
      builder: (ctx) => AlertDialog(
        title: Text(line.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('The system expected ${line.expectedQuantity}.'),
            const SizedBox(height: Gaps.md),
            TextField(
              controller: c,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Counted'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, parseQuantity(c.text)), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (value == null) return;
    await _save(d, line, line.copyWith(countedQuantity: value), StocktakeTick.count(line.id, value));
  }

  Future<void> _close(StocktakeDetail d, List<StocktakeLine> lines) async {
    final p = StocktakeProgress.of(lines);
    var lost = true;
    var damaged = true;
    final go = await showAppDialog<bool>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Close ${d.summary.no}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.left > 0 ? '${plural(p.left, 'line')} were not ticked and stay as they are. ' : 'Every line is done. '),
              Text('Found ${p.found}, missing ${p.missing}, damaged ${p.damaged}, counts that differ ${p.differences}.'),
              const SizedBox(height: Gaps.sm),
              CheckboxListTile(contentPadding: EdgeInsets.zero, value: lost, onChanged: (v) => set(() => lost = v ?? true), title: const Text('Mark missing assets as lost')),
              CheckboxListTile(contentPadding: EdgeInsets.zero, value: damaged, onChanged: (v) => set(() => damaged = v ?? true), title: const Text('Mark damaged assets as damaged')),
              const Text('Stock counts that differ are corrected.'),
            ],
          ),
          actions: [
            TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx, false), child: const Text('Not yet')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Close it')),
          ],
        ),
      ),
    );
    if (go != true || !mounted) return;
    StocktakeClose? result;
    final ok = await runWrite(context, ref, () async => result = await ref.read(inventoryRepositoryProvider).closeStocktake(widget.stocktakeId, markMissingLost: lost, markDamaged: damaged));
    if (ok && result != null && mounted) {
      refreshInventory(ref);
      ref.invalidate(stocktakeDetailProvider(widget.stocktakeId));
      await _showResult(result!);
    }
  }

  Future<void> _showResult(StocktakeClose r) => showAppSheet<void>(
    context,
    builder: (ctx) => SheetFrame(
      title: 'Stocktake closed',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (r.missing.isNotEmpty) ...[
            Text('Missing assets', style: context.text.titleSmall),
            for (final m in r.missing) Text('${m.tag}  ${m.name}${m.custodianName == null ? '' : '  (${m.custodianName})'}'),
            const SizedBox(height: Gaps.sm),
          ],
          if (r.damaged.isNotEmpty) ...[Text('Damaged', style: context.text.titleSmall), for (final m in r.damaged) Text('${m.tag}  ${m.name}'), const SizedBox(height: Gaps.sm)],
          if (r.adjustments.isNotEmpty) ...[
            Text('Stock corrected', style: context.text.titleSmall),
            for (final a in r.adjustments) Text('${a.name}: ${a.expected} to ${a.counted} (${a.difference > 0 ? '+' : ''}${a.difference})'),
            const SizedBox(height: Gaps.sm),
          ],
          if (r.missing.isEmpty && r.damaged.isEmpty && r.adjustments.isEmpty) const Text('Everything matched.'),
          if (r.untouched > 0) Text('${plural(r.untouched, 'line')} were not ticked.', style: context.text.bodySmall),
          const SizedBox(height: Gaps.lg),
          PrimaryButton(label: 'Done', onPressed: () => Navigator.pop(ctx)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(inventoryAccessProvider);
    if (!access.canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('Stocktake')),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role cannot run a stocktake.'),
      );
    }
    final value = ref.watch(stocktakeDetailProvider(widget.stocktakeId));
    return StaffFrame(
      title: value.value?.summary.no ?? 'Stocktake',
      body: AsyncBody<StocktakeDetail>(
        value: value,
        onRetry: () => ref.invalidate(stocktakeDetailProvider(widget.stocktakeId)),
        data: (d) {
          final open = d.summary.status == StocktakeStatus.open && access.canEdit;
          final merged = _merged(d);
          final shown = orderLines(
            merged,
            pendingFirst: _pendingFirst,
          ).where((l) => _q.isEmpty || l.name.toLowerCase().contains(_q.toLowerCase()) || (l.code ?? '').toLowerCase().contains(_q.toLowerCase())).toList();
          final p = StocktakeProgress.of(merged);
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${d.summary.locationName}  ·  ${d.summary.status.label}', style: context.text.titleMedium),
                    const SizedBox(height: Gaps.xs),
                    MeterBar(value: p.fraction, label: '${p.done} of ${p.total}'),
                    const SizedBox(height: Gaps.xs),
                    Text('Found ${p.found}  ·  Missing ${p.missing}  ·  Damaged ${p.damaged}${p.differences > 0 ? '  ·  Counts off ${p.differences}' : ''}', style: context.text.bodySmall),
                    const SizedBox(height: Gaps.xs),
                    AppSearchField(hint: 'Find a tag or name', onChanged: (v) => setState(() => _q = v.trim())),
                  ],
                ),
              ),
              Expanded(
                child: shown.isEmpty
                    ? const EmptyState(icon: Icons.fact_check_outlined, title: 'Nothing to show', compact: true)
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, 120),
                        itemCount: shown.length,
                        itemBuilder: (_, i) => Padding(
                          padding: const EdgeInsets.only(bottom: Gaps.sm),
                          child: _LineCard(
                            line: shown[i],
                            enabled: open,
                            onResult: (r) => _save(d, shown[i], r == null ? shown[i].copyWith(clearResult: true) : shown[i].copyWith(result: r), StocktakeTick.asset(shown[i].id, r)),
                            onCount: () => _count(d, shown[i]),
                          ),
                        ),
                      ),
              ),
              if (open)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.sm),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: _pendingFirst ? 'Showing unticked first' : 'In tag order',
                          onPressed: () => setState(() => _pendingFirst = !_pendingFirst),
                          icon: Icon(_pendingFirst ? Icons.checklist_rtl_rounded : Icons.sort_by_alpha_rounded),
                        ),
                        const SizedBox(width: Gaps.sm),
                        Expanded(
                          child: PrimaryButton(label: p.complete ? 'Close stocktake' : 'Close (${p.left} left)', icon: Icons.task_alt_rounded, onPressed: () => _close(d, merged)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({required this.line, required this.enabled, required this.onResult, required this.onCount});
  final StocktakeLine line;
  final bool enabled;
  final ValueChanged<StocktakeResult?> onResult;
  final VoidCallback onCount;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final l = line;
    return AppCard(
      padding: const EdgeInsets.all(Gaps.md),
      tone: l.done ? CardTone.subtle : CardTone.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text([if (l.code != null && l.code!.isNotEmpty) l.code!, l.name].join('  ·  '), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
          const SizedBox(height: Gaps.xs),
          if (l.isAsset)
            Row(
              children: [
                for (final (n, r) in StocktakeResult.values.indexed) ...[
                  if (n > 0) const SizedBox(width: Gaps.xs),
                  Expanded(
                    child: AppChip(label: r.label, selected: l.result == r, onTap: enabled ? () => onResult(l.result == r ? null : r) : null),
                  ),
                ],
              ],
            )
          else
            Row(
              children: [
                Expanded(child: Text('Expected ${l.expectedQuantity}${l.countedQuantity == null ? '' : '  ·  Counted ${l.countedQuantity}'}', style: context.text.bodyMedium)),
                if (l.difference != null && l.difference != 0)
                  Padding(
                    padding: const EdgeInsets.only(right: Gaps.sm),
                    child: StatusChip('${l.difference! > 0 ? '+' : ''}${l.difference}', tone: StatusTone.warning),
                  ),
                OutlinedButton(
                  onPressed: enabled ? onCount : null,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), foregroundColor: t.brand.ink),
                  child: Text(l.countedQuantity == null ? 'Count' : 'Change'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
