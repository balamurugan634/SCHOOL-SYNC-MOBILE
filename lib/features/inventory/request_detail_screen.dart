import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../workspace/workspace.dart';
import 'inventory_models.dart';
import 'inventory_providers.dart';
import 'inventory_request_actions.dart';
import 'inventory_routes.dart';
import 'inventory_widgets.dart';

/// One request (`/inventory/requests/:id`, what the `inventory.request_*` notifications open): its state, the note and photos, the store's
/// answer, and for a manager the decisions.
class RequestDetailScreen extends ConsumerWidget {
  const RequestDetailScreen({super.key, required this.requestId});
  final String requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(requestDetailProvider(requestId));
    final access = ref.watch(inventoryAccessProvider);
    return StaffFrame(
      title: 'Request',
      body: AsyncBody<InvRequest>(
        value: value,
        onRetry: () => ref.invalidate(requestDetailProvider(requestId)),
        data: (r) => RefreshScroll(
          onRefresh: () async {
            ref.invalidate(requestDetailProvider(requestId));
            try {
              await ref.read(requestDetailProvider(requestId).future);
            } catch (_) {}
          },
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(r.requestNo, style: context.text.labelLarge?.copyWith(color: context.tokens.textSecondary)),
                ),
                RequestStatusChip(r.status),
              ],
            ),
            const SizedBox(height: Gaps.xs),
            Text(r.headline, style: context.text.headlineSmall),
            const SizedBox(height: Gaps.md),
            AppCard(
              child: Column(
                children: [
                  FactRow('Raised by', r.mine ? '${r.requesterName} (you)' : r.requesterName),
                  if (r.createdAt != null) FactRow('Sent', fmtDateTime(r.createdAt!)),
                  if (r.kind == RequestKind.item) FactRow('Quantity', '${r.quantity ?? 1}'),
                  if (r.issuedQuantity != null) FactRow('Issued', '${r.issuedQuantity}'),
                  if (r.kind == RequestKind.problem && r.problemKind != null) FactRow('Problem', r.problemKind!.label),
                ],
              ),
            ),
            if (r.assetId != null && access.canView)
              Padding(
                padding: const EdgeInsets.only(top: Gaps.sm),
                child: SecondaryButton(label: 'Open ${r.assetTag ?? 'the asset'}', icon: Icons.qr_code_2_rounded, onPressed: () => context.push(InventoryRoutes.asset(r.assetId!))),
              ),
            const SectionHeadRow(title: 'Note'),
            Text(r.note, style: context.text.bodyMedium),
            if (r.photos.isNotEmpty) ...[const SizedBox(height: Gaps.md), PhotoStrip(r.photos)],
            if (r.decidedAt != null || r.decisionNote != null) ...[
              SectionHeadRow(title: r.status == RequestStatus.rejected ? 'Why it was rejected' : 'The store\'s answer'),
              AppCard(
                tone: CardTone.subtle,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (r.decisionNote != null && r.decisionNote!.isNotEmpty) Text(r.decisionNote!, style: context.text.bodyMedium),
                    if (r.decidedByName != null) Text('${r.decidedByName}${r.decidedAt == null ? '' : ', ${fmtDateTime(r.decidedAt!)}'}', style: context.text.bodySmall),
                  ],
                ),
              ),
            ],
            const SizedBox(height: Gaps.lg),
            RequestActionBar(request: r, onChanged: (_) => ref.invalidate(requestDetailProvider(requestId))),
          ],
        ),
      ),
    );
  }
}
