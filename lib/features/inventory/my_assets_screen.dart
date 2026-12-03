import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../workspace/workspace.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_routes.dart';
import 'inventory_widgets.dart';

/// "My assets" and "my requests" for every staff role, with the two ways in: ask for an item, or report a problem.
class MyAssetsScreen extends ConsumerWidget {
  const MyAssetsScreen({super.key, this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(inventoryAccessProvider);
    if (!access.canRequest) {
      return Scaffold(
        appBar: AppBar(title: const Text('My assets')),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role does not include the school store. Ask the school office if you think this is a mistake.'),
      );
    }
    final mine = ref.watch(myInventoryProvider);
    final readOnly = ref.watch(readOnlyProvider);
    return StaffFrame(
      title: 'My assets',
      subtitle: 'What you hold, and what you asked the store for',
      embedded: embedded,
      body: AsyncBody<MyInventory>(
        value: mine,
        onRetry: () => ref.invalidate(myInventoryProvider),
        data: (d) => RefreshScroll(
          onRefresh: () async {
            ref.invalidate(myInventoryProvider);
            try {
              await ref.read(myInventoryProvider.future);
            } catch (_) {}
          },
          children: [
            Row(
              children: [
                Expanded(
                  child: PrimaryButton(
                    label: 'Request an item',
                    icon: Icons.add_shopping_cart_rounded,
                    onPressed: readOnly ? null : () => context.push(InventoryRoutes.newRequest(kind: RequestKind.item)),
                  ),
                ),
                const SizedBox(width: Gaps.sm),
                Expanded(
                  child: SecondaryButton(
                    label: 'Report a problem',
                    icon: Icons.report_problem_outlined,
                    onPressed: readOnly ? null : () => context.push(InventoryRoutes.newRequest(kind: RequestKind.problem)),
                  ),
                ),
              ],
            ),
            const SectionHeadRow(title: 'Assigned to me'),
            if (d.assets.isEmpty) const QuietCard('Nothing is assigned to you.', icon: Icons.inventory_2_outlined) else TileStack(children: [for (final a in d.assets) _AssetTile(asset: a)]),
            SectionHeadRow(title: 'My requests', chip: d.requests.isEmpty ? null : StatusChip('${d.requests.length}')),
            if (d.requests.isEmpty)
              const QuietCard('You have not asked the store for anything.', icon: Icons.assignment_outlined)
            else
              TileStack(
                children: [for (final r in d.requests) RequestTile(request: r, onTap: () => context.push(InventoryRoutes.request(r.id)))],
              ),
          ],
        ),
      ),
    );
  }
}

class _AssetTile extends StatelessWidget {
  const _AssetTile({required this.asset});
  final MyAsset asset;

  @override
  Widget build(BuildContext context) {
    final due = dueText(asset.nextMaintenanceDue);
    final subtitle = [
      asset.tag,
      if (asset.locationName != null) asset.locationName!,
      [asset.make, asset.model].whereType<String>().join(' '),
    ].where((e) => e.trim().isNotEmpty).join('  ·  ');
    return AppCard(
      onTap: () => context.push(InventoryRoutes.asset(asset.id)),
      semanticLabel: '${asset.name}, $subtitle',
      padding: const EdgeInsets.all(Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChipLine(
            chip: AssetStatusChip(asset.status),
            child: Text(asset.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
          ),
          const SizedBox(height: 2),
          Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
          const SizedBox(height: Gaps.sm),
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.xs,
            children: [
              StatusChip(asset.condition.label, tone: conditionTone(asset.condition)),
              if (due != null && due.tone != StatusTone.neutral) StatusChip('Service: ${due.text}', tone: due.tone, icon: Icons.build_outlined),
              if (asset.openProblem) const StatusChip('Problem reported', tone: StatusTone.warning, icon: Icons.report_problem_outlined),
            ],
          ),
          if (!asset.openProblem)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.push(InventoryRoutes.newRequest(kind: RequestKind.problem, assetId: asset.id)),
                icon: const Icon(Icons.report_problem_outlined, size: 18),
                label: const Text('Report a problem'),
              ),
            ),
        ],
      ),
    );
  }
}

/// One request in a list.
class RequestTile extends StatelessWidget {
  const RequestTile({super.key, required this.request, this.onTap, this.showRequester = false, this.action});
  final InvRequest request;
  final VoidCallback? onTap;
  final bool showRequester;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final when = r.createdAt == null ? '' : fmtShort(r.createdAt!);
    return AppCard(
      onTap: onTap,
      semanticLabel: '${r.requestNo}, ${r.headline}, ${r.status.label}',
      padding: const EdgeInsets.all(Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChipLine(
            chip: RequestStatusChip(r.status),
            child: Text([r.requestNo, if (when.isNotEmpty) when].join('  ·  '), style: context.text.labelMedium?.copyWith(color: context.tokens.textSecondary)),
          ),
          const SizedBox(height: Gaps.xs),
          Text(r.headline, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
          if (showRequester && r.requesterName.isNotEmpty) Text(r.requesterName, style: context.text.bodySmall),
          if (r.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(r.note, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
            ),
          if (action != null)
            Padding(
              padding: const EdgeInsets.only(top: Gaps.sm),
              child: action,
            ),
        ],
      ),
    );
  }
}
