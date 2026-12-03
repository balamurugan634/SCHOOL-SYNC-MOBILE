import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../workspace/workspace.dart';
import 'inventory_logic.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_repository.dart';
import 'inventory_routes.dart';
import 'inventory_widgets.dart';

/// The asset register for managers: search by tag, name or serial; filter by status, "common use", due maintenance and ending warranty; and
/// by category and place. This build has no camera scanner package, so a tag is found by typing it (or the QR text) in the search field:
/// pressing search on a tag opens that asset directly.
class AssetsScreen extends ConsumerStatefulWidget {
  const AssetsScreen({super.key, this.initial = emptyAssetQuery});
  final AssetQuery initial;
  @override
  ConsumerState<AssetsScreen> createState() => _AssetsScreenState();
}

class _AssetsScreenState extends ConsumerState<AssetsScreen> {
  late AssetQuery _f = widget.initial;
  Timer? _debounce;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.text = widget.initial.q;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _setQ(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _f = (q: v.trim(), status: _f.status, categoryId: _f.categoryId, locationId: _f.locationId, custody: _f.custody, maintenance: _f.maintenance, warranty: _f.warranty));
    });
  }

  AssetQuery _with({Object? status = _keep, Object? custody = _keep, Object? maintenance = _keep, Object? warranty = _keep, Object? categoryId = _keep, Object? locationId = _keep}) => (
    q: _f.q,
    status: identical(status, _keep) ? _f.status : status as AssetStatus?,
    categoryId: identical(categoryId, _keep) ? _f.categoryId : categoryId as String?,
    locationId: identical(locationId, _keep) ? _f.locationId : locationId as String?,
    custody: identical(custody, _keep) ? _f.custody : custody as String?,
    maintenance: identical(maintenance, _keep) ? _f.maintenance : maintenance as String?,
    warranty: identical(warranty, _keep) ? _f.warranty : warranty as String?,
  );

  static const Object _keep = Object();

  Future<void> _submit(String v) async {
    final tag = normaliseTag(v);
    final list = ref.read(assetListProvider(_f)).value;
    final hit = list?.items.where((a) => a.tag.toUpperCase() == tag).firstOrNull;
    if (hit != null && mounted) {
      unawaited(context.push(InventoryRoutes.asset(hit.id)));
      return;
    }
    _debounce?.cancel();
    setState(() => _f = (q: v.trim(), status: _f.status, categoryId: _f.categoryId, locationId: _f.locationId, custody: _f.custody, maintenance: _f.maintenance, warranty: _f.warranty));
  }

  int get _extra => [_f.categoryId, _f.locationId].where((e) => e != null).length;

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(inventoryAccessProvider);
    if (!access.canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('Assets')),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role cannot browse the asset register.'),
      );
    }
    final list = ref.watch(assetListProvider(_f));
    const statuses = <AssetStatus?>[null, AssetStatus.inUse, AssetStatus.inStore, AssetStatus.underRepair, AssetStatus.lost];
    return StaffFrame(
      title: 'Assets',
      actions: [
        IconButton(
          tooltip: 'Filter by category or place',
          onPressed: _filterSheet,
          icon: Badge(isLabelVisible: _extra > 0, label: Text('$_extra'), child: const Icon(Icons.filter_list_rounded)),
        ),
      ],
      headerExtra: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xs),
            child: AppSearchField(controller: _search, hint: 'Search or type a tag (AST-0001)', onChanged: _setQ, onSubmitted: _submit, onClear: () => _setQ('')),
          ),
          FilterChips<AssetStatus?>(
            options: statuses,
            selected: _f.status,
            onSelected: (s) => setState(() => _f = _with(status: s)),
            labelOf: (s) => s?.label ?? 'All',
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
              children: [
                AppChip(
                  label: 'Common use',
                  selected: _f.custody == 'none',
                  onTap: () => setState(() => _f = _with(custody: _f.custody == 'none' ? null : 'none')),
                ),
                const SizedBox(width: Gaps.sm),
                AppChip(
                  label: 'Service due',
                  selected: _f.maintenance == 'due',
                  onTap: () => setState(() => _f = _with(maintenance: _f.maintenance == 'due' ? null : 'due')),
                ),
                const SizedBox(width: Gaps.sm),
                AppChip(
                  label: 'Overdue',
                  selected: _f.maintenance == 'overdue',
                  onTap: () => setState(() => _f = _with(maintenance: _f.maintenance == 'overdue' ? null : 'overdue')),
                ),
                const SizedBox(width: Gaps.sm),
                AppChip(
                  label: 'Warranty ending',
                  selected: _f.warranty == 'ending',
                  onTap: () => setState(() => _f = _with(warranty: _f.warranty == 'ending' ? null : 'ending')),
                ),
              ],
            ),
          ),
        ],
      ),
      body: AsyncBody<CursorList<AssetRow>>(
        value: list,
        onRetry: () => ref.invalidate(assetListProvider(_f)),
        isEmpty: (d) => d.items.isEmpty,
        empty: const EmptyState(icon: Icons.inventory_2_outlined, title: 'No assets found', message: 'Try another search or clear a filter.', compact: true),
        data: (d) => RefreshScroll(
          onRefresh: () async {
            ref.invalidate(assetListProvider(_f));
            try {
              await ref.read(assetListProvider(_f).future);
            } catch (_) {}
          },
          children: [
            for (final a in d.items)
              Padding(
                padding: const EdgeInsets.only(bottom: Gaps.sm),
                child: AssetRowTile(asset: a, onTap: () => context.push(InventoryRoutes.asset(a.id))),
              ),
            CursorFooter(list: d, onMore: () => ref.read(assetListProvider(_f).notifier).loadMore()),
          ],
        ),
      ),
    );
  }

  Future<void> _filterSheet() async {
    String? cat = _f.categoryId, loc = _f.locationId;
    final ok = await showAppSheet<bool>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Consumer(
          builder: (ctx, ref, _) {
            final cats = ref.watch(inventoryAssetCategoriesProvider).value ?? const <InvCategory>[];
            return SheetFrame(
              title: 'Filter assets',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String?>(
                    initialValue: cats.any((c) => c.id == cat) ? cat : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Any category')),
                      for (final c in cats) DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
                    ],
                    onChanged: (v) => set(() => cat = v),
                  ),
                  const SizedBox(height: Gaps.md),
                  LocationDropdown(value: loc, onChanged: (v) => set(() => loc = v), label: 'Place', allowNone: true),
                  const SizedBox(height: Gaps.lg),
                  PrimaryButton(label: 'Apply', onPressed: () => Navigator.pop(ctx, true)),
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Clear filters')),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (ok == null) return;
    setState(() => _f = ok ? _with(categoryId: cat, locationId: loc) : _with(categoryId: null, locationId: null));
  }
}

/// One asset in the register.
class AssetRowTile extends StatelessWidget {
  const AssetRowTile({super.key, required this.asset, this.onTap});
  final AssetRow asset;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final a = asset;
    final due = dueText(a.nextMaintenanceDue);
    final line = [a.categoryName, a.locationName ?? 'No place', a.custodianName ?? 'Common use'].where((e) => e.isNotEmpty).join('  ·  ');
    return AppCard(
      onTap: onTap,
      semanticLabel: '${a.tag}, ${a.name}, ${a.status.label}, $line',
      padding: const EdgeInsets.all(Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChipLine(
            chip: AssetStatusChip(a.status),
            child: Text(a.tag, style: context.text.labelLarge?.copyWith(color: context.tokens.textSecondary)),
          ),
          const SizedBox(height: 2),
          Text(a.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
          Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
          if ((due != null && due.tone != StatusTone.neutral) || a.condition == AssetCondition.damaged || a.condition == AssetCondition.poor)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.sm),
              child: Wrap(
                spacing: Gaps.sm,
                children: [
                  if (a.condition == AssetCondition.damaged || a.condition == AssetCondition.poor) StatusChip(a.condition.label, tone: conditionTone(a.condition)),
                  if (due != null && due.tone != StatusTone.neutral) StatusChip('Service: ${due.text}', tone: due.tone, icon: Icons.build_outlined),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
