import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/fees.dart';
import '../../router/routes_shared.dart';
import '../auth/session.dart';
import '../learner/learner_access.dart';
import '../security/secure_scope.dart';
import 'fees_providers.dart';
import 'fees_widgets.dart';

/// One invoice: line items, totals, payments, and (for a login that holds `payments:create`, when the school enabled it) online payment.
class InvoiceScreen extends ConsumerWidget {
  const InvoiceScreen({super.key, required this.invoiceId});
  final String invoiceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(invoiceProvider(invoiceId));
    final site = ref.watch(sessionProvider.select((s) => s.siteInfo));
    final mayPay = ref.watch(mayPayFeesProvider);
    final payOnline = ref.watch(canPayOnlineProvider);
    final currency = site?.currency ?? 'INR';
    Future<void> refresh() async {
      ref.invalidate(invoiceProvider(invoiceId));
      try {
        await ref.read(invoiceProvider(invoiceId).future);
      } catch (_) {}
    }

    return SecureScope(
      child: Scaffold(
        appBar: AppBar(title: const Text('Invoice')),
        body: AsyncBody<Invoice>(
          value: v,
          onRetry: refresh,
          loading: const _InvoiceSkeleton(),
          data: (i) {
            final t = context.tokens;
            final canPayOnline = payOnline && i.payable;
            final status = i.isPaid ? 'Paid' : (i.isVoid ? 'Void' : (i.overdue ? 'Overdue ${plural(i.daysOverdue, 'day')}' : (i.status == 'partial' ? 'Part paid' : 'Unpaid')));
            final tone = i.isPaid ? StatusTone.success : (i.overdue ? StatusTone.danger : (i.status == 'partial' ? StatusTone.warning : StatusTone.neutral));
            final balance = i.balanceMinor + i.lateFeeMinor;
            final settled = i.isPaid || i.isVoid;
            return RefreshScroll(
              onRefresh: refresh,
              children: [
                HeroCard(
                  tone: settled ? HeroTone.soft : HeroTone.brand,
                  eyebrow: i.invoiceNo,
                  title: i.title,
                  subtitle: [if (i.studentName != null) i.studentName!, if (i.dueDate != null) 'Due ${fmtFull(i.dueDate!)}'].join('  ·  '),
                  minHeight: 120,
                  playOnceKey: 'invoice-hero',
                  bottom: Wrap(
                    spacing: Gaps.sm,
                    runSpacing: Gaps.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StatusChip(status, tone: tone, icon: i.isPaid ? Icons.check_rounded : (i.overdue ? Icons.warning_amber_rounded : null)),
                      Text(settled ? formatMinor(i.totalMinor, currency: currency) : '${formatMinor(balance, currency: currency)} to pay', style: figureStyle(context, size: 22, color: settled ? t.text : t.brand.onSolid)),
                    ],
                  ),
                ),
                const SectionHeader(title: 'Fee breakdown', padding: EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm)),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final it in i.items) FeeLine(it.description, formatMinor(it.amountMinor, currency: currency), note: it.categoryName),
                      if (i.items.isNotEmpty) const Divider(height: Gaps.xl),
                      FeeLine('Total', formatMinor(i.totalMinor, currency: currency)),
                      if (i.discountMinor > 0) FeeLine('Discount', '-${formatMinor(i.discountMinor, currency: currency)}', color: t.success),
                      if (i.lateFeeMinor > 0) FeeLine('Late fee', formatMinor(i.lateFeeMinor, currency: currency), color: t.danger),
                      FeeLine('Paid', formatMinor(i.paidMinor, currency: currency)),
                      FeeTotalWell(label: 'Balance', amount: formatMinor(balance, currency: currency), tone: balance <= 0 ? StatusTone.success : (i.overdue ? StatusTone.danger : StatusTone.brand)),
                    ],
                  ),
                ),
                if (i.payments.isNotEmpty) ...[
                  const SectionHeader(title: 'Payments', padding: EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm)),
                  for (final p in i.payments)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gaps.sm),
                      child: AppListTile(
                        icon: Icons.receipt_rounded,
                        color: t.success,
                        title: p.receiptNo ?? 'Payment',
                        subtitle: [p.methodLabel, if (p.paidAt != null) fmtFull(p.paidAt!)].join('  ·  '),
                        trailing: Text(formatMinor(p.amountMinor, currency: currency), style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                        onTap: p.succeeded ? () => context.push(SharedRoutes.receipt(p.id)) : null,
                      ),
                    ),
                ],
                if (canPayOnline) ...[const SizedBox(height: Gaps.xl), PrimaryButton(label: 'Pay ${formatMinor(i.amountDueNowMinor > 0 ? i.amountDueNowMinor : i.balanceMinor, currency: currency)}', icon: Icons.lock_outline_rounded, haptic: true, onPressed: () => context.push(SharedRoutes.pay(i.id)))]
                else if (mayPay && i.payable) ...[
                  const SizedBox(height: Gaps.xl),
                  InfoBanner(message: (site?.features.onlinePayments ?? false) ? 'Online payment is paused while the school subscription is inactive. Please pay at the school office.' : 'Online payment is not turned on for this school. Please pay at the school office.'),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _InvoiceSkeleton extends StatelessWidget {
  const _InvoiceSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        child: Column(children: [SkeletonHero(height: 150), SizedBox(height: Gaps.xl), SkeletonCard(lines: 4), SizedBox(height: Gaps.md), SkeletonTile()]),
      ),
    ),
  );
}
