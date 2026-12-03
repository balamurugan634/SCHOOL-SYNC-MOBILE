import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../workspace/workspace.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_request_actions.dart';
import 'inventory_routes.dart';
import 'inventory_repository.dart';
import 'my_assets_screen.dart' show RequestTile;

const List<(RequestStatus?, String)> _filters = [
  (RequestStatus.pending, 'Waiting'),
  (RequestStatus.approved, 'Approved'),
  (RequestStatus.issued, 'Issued'),
  (RequestStatus.rejected, 'Rejected'),
  (null, 'All'),
];

/// The requests queue. Managers (`inventory:view`) see everyone's and can approve, issue or reject in place; anyone else gets only their own.
class RequestsQueueScreen extends ConsumerStatefulWidget {
  const RequestsQueueScreen({super.key});
  @override
  ConsumerState<RequestsQueueScreen> createState() => _RequestsQueueScreenState();
}

class _RequestsQueueScreenState extends ConsumerState<RequestsQueueScreen> {
  int _filter = 0;
  RequestKind? _kind;

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(inventoryAccessProvider);
    if (!access.any) {
      return Scaffold(
        appBar: AppBar(title: const Text('Requests')),
        body: const EmptyState(icon: Icons.lock_outline_rounded, title: 'No access', message: 'Your role does not include the school store.'),
      );
    }
    final RequestQuery q = (status: _filters[_filter].$1, kind: _kind, mineOnly: !access.canView, q: '');
    final list = ref.watch(requestListProvider(q));
    final overview = access.canView ? ref.watch(inventoryOverviewProvider).value : null;
    Future<void> refresh() async {
      ref.invalidate(requestListProvider(q));
      try {
        await ref.read(requestListProvider(q).future);
      } catch (_) {}
    }

    return StaffFrame(
      title: access.canView ? 'Store requests' : 'My requests',
      headerExtra: Column(
        children: [
          FilterChips<int>(
            options: List.generate(_filters.length, (i) => i),
            selected: _filter,
            onSelected: (i) => setState(() => _filter = i),
            labelOf: (i) => i == 0 && (overview?.pendingRequests ?? 0) > 0 ? '${_filters[i].$2} (${overview!.pendingRequests})' : _filters[i].$2,
          ),
          FilterChips<RequestKind?>(
            options: const [null, RequestKind.item, RequestKind.problem],
            selected: _kind,
            onSelected: (k) => setState(() => _kind = k),
            labelOf: (k) => k == null ? 'Everything' : (k == RequestKind.item ? 'Items' : 'Problems'),
          ),
        ],
      ),
      fab: access.canRequest ? FloatingActionButton.extended(onPressed: () => context.push(InventoryRoutes.newRequest()), icon: const Icon(Icons.add_rounded), label: const Text('New request')) : null,
      body: AsyncBody<CursorList<InvRequest>>(
        value: list,
        onRetry: () => ref.invalidate(requestListProvider(q)),
        isEmpty: (d) => d.items.isEmpty,
        empty: EmptyState(
          icon: Icons.inbox_outlined,
          title: _filter == 0 ? 'Nothing is waiting' : 'No requests here',
          message: access.canView ? 'New requests from staff show up here.' : 'You have not asked the store for anything yet.',
          compact: true,
        ),
        data: (d) => RefreshScroll(
          onRefresh: refresh,
          children: [
            for (final r in d.items)
              Padding(
                padding: const EdgeInsets.only(bottom: Gaps.sm),
                child: RequestTile(
                  request: r,
                  showRequester: access.canView && !r.mine,
                  onTap: () => context.push(InventoryRoutes.request(r.id)),
                  action: RequestActionBar(request: r, compact: true, onChanged: (_) => ref.invalidate(requestListProvider(q))),
                ),
              ),
            CursorFooter(list: d, onMore: () => ref.read(requestListProvider(q).notifier).loadMore()),
          ],
        ),
      ),
    );
  }
}
