import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/claims.dart';
import '../../router/routes_claims.dart';
import '../workspace/staff_context.dart';
import '../workspace/staff_ui.dart';
import 'claims_access.dart';
import 'claims_providers.dart';

/// What is waiting for this person, from the overview: claims to decide (approvers) and claims to pay (accounts). Null when there is nothing,
/// the person has neither role, or the overview has not loaded (the cards that use it simply stay away).
({int approve, int approveMinor, int pay, int payMinor})? claimsWaiting(ClaimsAccess access, ClaimOverview? o) {
  if (o == null) return null;
  final approve = access.canApprove ? o.waiting : null;
  final pay = access.canPay ? o.ready : null;
  final a = approve?.count ?? 0, p = pay?.count ?? 0;
  if (a == 0 && p == 0) return null;
  return (approve: a, approveMinor: approve?.amountMinor ?? 0, pay: p, payMinor: pay?.amountMinor ?? 0);
}

/// A card for the management home: "5 claims waiting for approval", "3 claims ready to pay". Shown only to approvers and accounts, and only
/// when something is waiting.
class ClaimsHomeCard extends ConsumerWidget {
  const ClaimsHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ClaimsAccess.of(ref.watch(staffMeProvider));
    if (!access.canApprove && !access.canPay) return const SizedBox.shrink();
    final w = claimsWaiting(access, ref.watch(claimsOverviewProvider).value);
    if (w == null) return const SizedBox.shrink();
    final t = context.tokens;
    final currency = ref.watch(currencyProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeadRow(title: 'Expense claims', action: 'All', onAction: () => context.push(ClaimsRoutes.listOn(w.approve > 0 ? ClaimsTab.approve : ClaimsTab.pay))),
          if (w.approve > 0)
            AppListTile(icon: Icons.fact_check_outlined, color: t.chart[1], title: '${plural(w.approve, 'claim')} waiting for approval', subtitle: '${formatMinor(w.approveMinor, currency: currency)} in all', onTap: () => context.push(ClaimsRoutes.listOn(ClaimsTab.approve))),
          if (w.approve > 0 && w.pay > 0) const SizedBox(height: Gaps.sm),
          if (w.pay > 0) AppListTile(icon: Icons.payments_outlined, color: t.chart[3], title: '${plural(w.pay, 'claim')} ready to pay', subtitle: '${formatMinor(w.payMinor, currency: currency)} in all', onTap: () => context.push(ClaimsRoutes.listOn(ClaimsTab.pay))),
        ],
      ),
    );
  }
}

/// The "Expense claims" row of a More tab, with what is waiting for an approver or accounts. Callers show it only when
/// `ClaimsAccess.of(me).any`.
class ClaimsMoreRow extends ConsumerWidget {
  const ClaimsMoreRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ClaimsAccess.of(ref.watch(staffMeProvider));
    final w = claimsWaiting(access, ref.watch(claimsOverviewProvider).value);
    final total = (w?.approve ?? 0) + (w?.pay ?? 0);
    final subtitle = w == null
        ? 'Claim money you spent for the school'
        : [if (w.approve > 0) '${w.approve} to approve', if (w.pay > 0) '${w.pay} to pay'].join(', ');
    return ListRow(
      title: 'Expense claims',
      subtitle: subtitle,
      leading: Icons.request_quote_outlined,
      onTap: () => context.push(ClaimsRoutes.list),
      trailing: total > 0 ? StatusChip('$total', tone: StatusTone.warning, icon: Icons.hourglass_empty_rounded) : null,
    );
  }
}
