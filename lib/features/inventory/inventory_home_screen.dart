import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../workspace/workspace.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_routes.dart';
import 'my_assets_screen.dart';

/// `/inventory`: the managers' overview (cards and the way into the register, stock, requests and stocktakes). Anyone else holding only
/// `inventory:request` lands on "My assets".
class InventoryHomeScreen extends ConsumerWidget {
  const InventoryHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(inventoryAccessProvider);
    if (!access.any) {
      return Scaffold(
        appBar: AppBar(title: const Text('Inventory')),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role does not include the school store. Ask the school office if you think this is a mistake.'),
      );
    }
    if (!access.canView) return const MyAssetsScreen();
    final o = ref.watch(inventoryOverviewProvider);
    return StaffFrame(
      title: 'Inventory and assets',
      body: AsyncBody<InventoryOverview>(
        value: o,
        onRetry: () => ref.invalidate(inventoryOverviewProvider),
        data: (d) => RefreshScroll(
          onRefresh: () async {
            ref.invalidate(inventoryOverviewProvider);
            try {
              await ref.read(inventoryOverviewProvider.future);
            } catch (_) {}
          },
          children: [
            StatRow(
              children: [
                StatTile(label: 'Assets', numeric: d.assetCount, icon: Icons.devices_other_outlined, onTap: () => context.push(InventoryRoutes.assets)),
                StatTile(label: 'Stock items', numeric: d.items, icon: Icons.inventory_2_outlined, onTap: () => context.push(InventoryRoutes.items)),
              ],
            ),
            const SizedBox(height: Gaps.sm),
            StatRow(
              children: [
                StatTile(
                  label: 'Waiting requests',
                  numeric: d.pendingRequests,
                  icon: Icons.inbox_outlined,
                  color: d.pendingRequests > 0 ? context.tokens.chart[3] : null,
                  caption: d.problems > 0 ? '${d.problems} problem${d.problems == 1 ? '' : 's'}' : null,
                  onTap: () => context.push(InventoryRoutes.requests),
                ),
                StatTile(
                  label: 'Low stock',
                  numeric: d.lowStock,
                  icon: Icons.trending_down_rounded,
                  color: d.lowStock > 0 ? context.tokens.chart[3] : null,
                  onTap: () => context.push(InventoryRoutes.lowStock),
                ),
              ],
            ),
            if (d.maintenanceOverdue + d.maintenanceDue + d.warrantyEnding > 0) ...[
              const SectionHeadRow(title: 'Needs attention'),
              RowGroup(
                children: [
                  if (d.maintenanceOverdue > 0)
                    ListRow(
                      title: '${plural(d.maintenanceOverdue, 'asset')} overdue for service',
                      leading: Icons.build_circle_outlined,
                      onTap: () => context.push(InventoryRoutes.assetsWith(maintenance: 'overdue')),
                    ),
                  if (d.maintenanceDue > d.maintenanceOverdue)
                    ListRow(
                      title: '${plural(d.maintenanceDue - d.maintenanceOverdue, 'asset')} due for service soon',
                      leading: Icons.build_outlined,
                      onTap: () => context.push(InventoryRoutes.assetsWith(maintenance: 'due')),
                    ),
                  if (d.warrantyEnding > 0)
                    ListRow(
                      title: '${plural(d.warrantyEnding, 'warranty', 'warranties')} ending soon',
                      leading: Icons.verified_outlined,
                      onTap: () => context.push(InventoryRoutes.assetsWith(warranty: 'ending')),
                    ),
                ],
              ),
            ],
            const SectionHeadRow(title: 'Work'),
            RowGroup(
              children: [
                ListRow(
                  title: 'Store requests',
                  subtitle: d.pendingRequests > 0 ? '${d.pendingRequests} waiting for a decision' : 'Approve, issue or reject',
                  leading: Icons.inbox_outlined,
                  onTap: () => context.push(InventoryRoutes.requests),
                  trailing: d.pendingRequests > 0
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StatusChip('${d.pendingRequests}', tone: StatusTone.warning),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        )
                      : null,
                ),
                ListRow(
                  title: 'Assets',
                  subtitle: '${d.inUse} in use, ${d.inStore} in store${d.underRepair > 0 ? ', ${d.underRepair} under repair' : ''}${d.lost > 0 ? ', ${d.lost} lost' : ''}',
                  leading: Icons.devices_other_outlined,
                  onTap: () => context.push(InventoryRoutes.assets),
                ),
                ListRow(title: 'Stock', subtitle: 'Issue, receive and count', leading: Icons.inventory_2_outlined, onTap: () => context.push(InventoryRoutes.items)),
                ListRow(
                  title: 'Stocktake',
                  subtitle: d.openStocktakes > 0 ? '${plural(d.openStocktakes, 'stocktake')} open' : 'Tick what is found, missing or damaged',
                  leading: Icons.fact_check_outlined,
                  onTap: () => context.push(InventoryRoutes.stocktakes),
                ),
              ],
            ),
            const SectionHeadRow(title: 'For me'),
            RowGroup(
              children: [
                if (access.canRequest)
                  ListRow(title: 'My assets and requests', subtitle: 'What you hold, what you asked for', leading: Icons.person_outline_rounded, onTap: () => context.push(InventoryRoutes.my)),
                if (access.canRequest) ListRow(title: 'Request an item or report a problem', leading: Icons.add_shopping_cart_rounded, onTap: () => context.push(InventoryRoutes.newRequest())),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The "Inventory" row of a More tab. Managers get the overview (with what is waiting); other staff get "My assets".
class InventoryMoreRow extends ConsumerWidget {
  const InventoryMoreRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(inventoryAccessProvider);
    if (!access.any) return const SizedBox.shrink();
    final waiting = access.canView ? (ref.watch(inventoryOverviewProvider).value?.attention ?? 0) : 0;
    return ListRow(
      title: access.canView ? 'Inventory and assets' : 'My assets',
      subtitle: access.canView ? (waiting > 0 ? '$waiting need attention' : 'Assets, stock, requests and stocktake') : 'What you hold, request an item, report a problem',
      leading: Icons.inventory_2_outlined,
      onTap: () => context.push(access.canView ? InventoryRoutes.home : InventoryRoutes.my),
      trailing: waiting > 0
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StatusChip('$waiting', tone: StatusTone.warning),
                const Icon(Icons.chevron_right_rounded),
              ],
            )
          : null,
    );
  }
}
