import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../workspace/workspace.dart';
import 'inventory_logic.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_repository.dart';
import 'inventory_widgets.dart';
import 'stock_sheets.dart';

/// Stock items with quick Issue / Receive / Count, and the low-stock list (`?low=1`, what the daily low-stock notification opens).
class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key, this.lowOnly = false});
  final bool lowOnly;
  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  late bool _low = widget.lowOnly;
  String _q = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _act(StockItem item, StockAction action, ItemQuery q) async {
    final ok = await showFormSheet(context, (_) => StockActionSheet(item: item, action: action, onDone: (fresh) => ref.read(stockListProvider(q).notifier).replace(fresh)));
    if (ok && mounted) {
      ref.invalidate(inventoryOverviewProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${item.name}: ${action == StockAction.count
                ? 'count saved'
                : action == StockAction.issue
                ? 'issued'
                : 'received'}.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(inventoryAccessProvider);
    if (!access.canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('Stock')),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role cannot browse the store stock.'),
      );
    }
    final ItemQuery q = (q: _q, lowStock: _low, categoryId: null, locationId: null);
    final list = ref.watch(stockListProvider(q));
    final readOnly = ref.watch(readOnlyProvider);
    return StaffFrame(
      title: 'Stock',
      headerExtra: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xs, Gaps.page, Gaps.xs),
            child: AppSearchField(
              hint: 'Search by name or SKU',
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 350), () {
                  if (mounted) setState(() => _q = v.trim());
                });
              },
            ),
          ),
          FilterChips<bool>(options: const [false, true], selected: _low, onSelected: (v) => setState(() => _low = v), labelOf: (v) => v ? 'Low stock' : 'All items'),
        ],
      ),
      body: AsyncBody<CursorList<StockItem>>(
        value: list,
        onRetry: () => ref.invalidate(stockListProvider(q)),
        isEmpty: (d) => d.items.isEmpty,
        empty: EmptyState(
          icon: Icons.inventory_outlined,
          title: _low ? 'Nothing is running low' : 'No items found',
          message: _low ? 'Every item is above its reorder level.' : 'Try another search.',
          compact: true,
        ),
        data: (d) => RefreshScroll(
          onRefresh: () async {
            ref.invalidate(stockListProvider(q));
            try {
              await ref.read(stockListProvider(q).future);
            } catch (_) {}
          },
          children: [
            for (final i in d.items)
              Padding(
                padding: const EdgeInsets.only(bottom: Gaps.sm),
                child: StockCard(item: i, canMove: access.canMove && !readOnly, onAction: (a) => _act(i, a, q)),
              ),
            CursorFooter(list: d, onMore: () => ref.read(stockListProvider(q).notifier).loadMore()),
          ],
        ),
      ),
    );
  }
}

/// One stock item: the quantity large, the reorder state, and the three quick actions.
class StockCard extends StatelessWidget {
  const StockCard({super.key, required this.item, required this.canMove, required this.onAction});
  final StockItem item;
  final bool canMove;
  final ValueChanged<StockAction> onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final i = item;
    final sub = [if (i.sku != null && i.sku!.isNotEmpty) i.sku!, if (i.categoryName != null) i.categoryName!, if (i.locationName != null) i.locationName!].join('  ·  ');
    return AppCard(
      padding: const EdgeInsets.all(Gaps.md),
      semanticLabel: '${i.name}, ${i.quantity} ${i.unit} in stock${i.lowStock ? ', low' : ''}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                    if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                    if (i.reorderLevel > 0) Text('Reorder at ${i.reorderLevel}${i.reorderQuantity > 0 ? ', order ${i.reorderQuantity}' : ''}', style: context.text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${i.quantity}', style: figureStyle(context, size: 26, color: i.lowStock ? t.warning : null)),
                  Text(i.unit, style: context.text.labelSmall),
                  if (i.lowStock)
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: StatusChip('Low', tone: StatusTone.warning, icon: Icons.trending_down_rounded),
                    ),
                ],
              ),
            ],
          ),
          if (canMove) ...[
            const SizedBox(height: Gaps.sm),
            Row(
              children: [
                for (final (n, a) in StockAction.values.indexed) ...[
                  if (n > 0) const SizedBox(width: Gaps.sm),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => onAction(a),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: Gaps.sm),
                      ),
                      child: FittedBox(child: Text(a.label)),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
