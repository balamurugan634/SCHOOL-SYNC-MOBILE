import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart';
import '../../core/util/format.dart';
import '../../data/models/fees.dart';
import '../../router/routes_shared.dart';
import '../auth/session.dart';
import '../learner/learner_access.dart';
import '../learner/screen_frame.dart';
import '../security/secure_scope.dart';
import 'fees_providers.dart';

enum _Tab { invoices, payments }

/// Fees: what is due, invoice history and payment receipts.
class FeesScreen extends ConsumerStatefulWidget {
  const FeesScreen({super.key, this.embedded = false});
  final bool embedded;

  @override
  ConsumerState<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends ConsumerState<FeesScreen> {
  _Tab _tab = _Tab.invoices;

  @override
  Widget build(BuildContext context) {
    final studentId = ref.watch(feesQueryProvider);
    final site = ref.watch(sessionProvider.select((s) => s.siteInfo));
    final currency = site?.currency ?? 'INR';
    final canPay = ref.watch(canPayOnlineProvider);
    final inv = ref.watch(invoicesProvider((studentId: studentId, status: null)));
    final pay = ref.watch(paymentsProvider(studentId));

    Future<void> refresh() async {
      ref.invalidate(invoicesProvider((studentId: studentId, status: null)));
      ref.invalidate(paymentsProvider(studentId));
      try {
        await ref.read(invoicesProvider((studentId: studentId, status: null)).future);
      } catch (_) {}
    }

    return SecureScope(
      child: ScreenFrame(
        title: 'Fees',
        subtitle: widget.embedded ? 'Balance, dues, receipts and payments.' : null,
        embedded: widget.embedded,
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.xs),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: Gaps.sm,
                  children: [
                    AppChip(label: 'Invoices', icon: Icons.receipt_long_rounded, selected: _tab == _Tab.invoices, onTap: () => setState(() => _tab = _Tab.invoices)),
                    AppChip(label: 'Payments', icon: Icons.history_rounded, selected: _tab == _Tab.payments, onTap: () => setState(() => _tab = _Tab.payments)),
                  ],
                ),
              ),
            ),
            Expanded(
              child: FadeSwitcher(
                stateKey: _tab,
                child: _tab == _Tab.invoices
                    ? AsyncBody<PagedList<Invoice>>(
                        value: inv,
                        onRetry: refresh,
                        loading: const _FeesSkeleton(hero: true),
                        isEmpty: (p) => p.items.isEmpty,
                        empty: const EmptyState(illo: Illo.emptyGeneric, title: 'No invoices', message: 'Fee invoices appear here once the school issues them.'),
                        data: (p) {
                          final open = p.items.where((i) => i.payable).toList();
                          final closed = p.items.where((i) => !i.payable).toList();
                          return RefreshScroll(
                            onRefresh: refresh,
                            children: [
                              _PendingHero(open: open, currency: currency, canPay: canPay),
                              if (open.isNotEmpty) ...[
                                const _GroupHeader('Needs payment'),
                                ..._rows([for (final i in open) _InvoiceTile(i, currency)]),
                              ],
                              if (closed.isNotEmpty) ...[
                                _GroupHeader(open.isEmpty ? 'Invoices' : 'Settled'),
                                ..._rows([for (final i in closed) _InvoiceTile(i, currency)]),
                              ],
                              LoadMoreFooter(paged: p, onMore: () => ref.read(invoicesProvider((studentId: studentId, status: null)).notifier).loadMore()),
                            ],
                          );
                        },
                      )
                    : AsyncBody<PagedList<Payment>>(
                        value: pay,
                        onRetry: refresh,
                        loading: const _FeesSkeleton(),
                        isEmpty: (p) => p.items.isEmpty,
                        empty: const EmptyState(illo: Illo.emptyGeneric, title: 'No payments yet', message: 'Receipts appear here after a payment is recorded.'),
                        data: (p) => RefreshScroll(
                          onRefresh: refresh,
                          children: [
                            const _GroupHeader('Payment history', first: true),
                            ..._rows([for (final x in p.items) _PaymentTile(x, currency)]),
                            LoadMoreFooter(paged: p, onMore: () => ref.read(paymentsProvider(studentId).notifier).loadMore()),
                          ],
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static List<Widget> _rows(List<Widget> tiles) => [for (final t in tiles) Padding(padding: const EdgeInsets.only(bottom: Gaps.sm), child: t)];
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.title, {this.first = false});
  final String title;
  final bool first;

  @override
  Widget build(BuildContext context) => SectionHeader(title: title, padding: EdgeInsets.fromLTRB(4, first ? Gaps.xs : Gaps.xl, 4, Gaps.sm));
}

/// Matches the real layout: the hero card and a few list tiles.
class _FeesSkeleton extends StatelessWidget {
  const _FeesSkeleton({this.hero = false});
  final bool hero;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: ShimmerScope(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        child: Column(
          children: [
            if (hero) const Padding(padding: EdgeInsets.only(bottom: Gaps.xl), child: SkeletonHero(height: 190)),
            for (var i = 0; i < 4; i++) const Padding(padding: EdgeInsets.only(bottom: Gaps.sm), child: SkeletonTile()),
          ],
        ),
      ),
    ),
  );
}

/// The pending amount, big, with when it is due and the Pay now button.
class _PendingHero extends StatelessWidget {
  const _PendingHero({required this.open, required this.currency, required this.canPay});
  final List<Invoice> open;
  final String currency;
  final bool canPay;

  Invoice? get _next {
    if (open.isEmpty) return null;
    final dated = open.where((i) => i.dueDate != null).toList()..sort((a, b) => a.dueDate!.compareTo(b.dueDate!));
    return dated.isNotEmpty ? dated.first : open.first;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final due = open.fold<int>(0, (a, i) => a + i.amountDueNowMinor);
    final overdue = open.where((i) => i.overdue).fold<int>(0, (a, i) => a + i.balanceMinor);
    final next = _next;
    final settled = open.isEmpty;
    final amountStyle = figureStyle(context, size: 38, color: t.brand.onSolid);
    final dueText = next?.dueDate == null ? null : 'Due by ${fmtFull(next!.dueDate!)}';
    final many = open.length > 1;
    return HeroCard(
      tone: settled ? HeroTone.soft : HeroTone.brand,
      eyebrow: settled ? 'Fees' : 'Pending amount',
      title: settled ? 'All paid' : formatMinor(due, currency: currency),
      titleWidget: settled
          ? Row(children: [Icon(Icons.verified_rounded, color: t.success, size: 26), const SizedBox(width: Gaps.sm), Flexible(child: Text('All paid', style: context.text.headlineSmall))])
          : AnimatedCount(value: due, style: amountStyle, formatter: (v) => formatMinor(v.round(), currency: currency), semanticsLabel: formatMinor(due, currency: currency)),
      subtitle: settled ? 'You have no fees to pay right now.' : [?dueText, if (many) '${open.length} invoices open'].join('  ·  '),
      minHeight: 120,
      playOnceKey: 'fees-hero',
      bottom: settled
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (overdue > 0) Padding(padding: const EdgeInsets.only(bottom: Gaps.md), child: Align(alignment: Alignment.centerLeft, child: StatusChip('${formatMinor(overdue, currency: currency)} overdue', tone: StatusTone.danger, icon: Icons.warning_amber_rounded))),
                if (canPay && next != null) _PayNowButton(label: many ? 'Pay next due invoice' : 'Pay now', onTap: () => context.push(SharedRoutes.pay(next.id))),
                if (canPay && many && next != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: Text('${next.title}  ·  ${formatMinor(next.amountDueNowMinor > 0 ? next.amountDueNowMinor : next.balanceMinor, currency: currency)}', maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: context.text.bodySmall?.copyWith(color: t.brand.onSolid.withValues(alpha: .88)))),
              ],
            ),
    );
  }
}

/// A big white pill on the hero gradient: the primary action of the fees overview.
class _PayNowButton extends StatelessWidget {
  const _PayNowButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressScale(
      onTap: onTap,
      haptic: true,
      scale: .97,
      semanticLabel: label,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: DecoratedBox(
          decoration: BoxDecoration(color: t.brand.onSolid, borderRadius: BorderRadius.circular(Radii.pill)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.sm),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_outline_rounded, size: 20, color: t.brand.solid),
                const SizedBox(width: Gaps.sm),
                Flexible(child: Text(label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: context.text.titleMedium?.copyWith(color: t.brand.solid, fontWeight: FontWeight.w700))),
                const SizedBox(width: Gaps.xs),
                Icon(Icons.arrow_forward_rounded, size: 20, color: t.brand.solid),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InvoiceTile extends StatelessWidget {
  const _InvoiceTile(this.i, this.currency);
  final Invoice i;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tone = i.isPaid ? StatusTone.success : (i.overdue ? StatusTone.danger : (i.status == 'partial' ? StatusTone.warning : StatusTone.neutral));
    final label = i.isPaid ? 'Paid' : (i.isVoid ? 'Void' : (i.overdue ? 'Overdue' : (i.status == 'partial' ? 'Part paid' : 'Due')));
    final hue = i.isPaid ? t.success : (i.overdue ? t.danger : (i.status == 'partial' ? t.warning : t.brand.bright));
    final amount = formatMinor(i.isPaid ? i.totalMinor : i.balanceMinor, currency: currency);
    return AppListTile(
      icon: i.isPaid ? Icons.task_alt_rounded : Icons.receipt_long_rounded,
      color: hue,
      title: i.title,
      titleMaxLines: 3,
      subtitle: [i.invoiceNo, if (i.dueDate != null) 'Due ${fmtShort(i.dueDate!)}'].join('  ·  '),
      onTap: () => context.push(SharedRoutes.invoice(i.id)),
      trailing: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [Text(amount, style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700)), const SizedBox(height: 4), StatusChip(label, tone: tone)]),
    );
  }
}

class _PaymentTile extends StatelessWidget {
  const _PaymentTile(this.x, this.currency);
  final Payment x;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final chip = switch (x.status) {
      'succeeded' => const StatusChip('Paid', tone: StatusTone.success),
      'pending' => const StatusChip('Pending', tone: StatusTone.warning),
      'failed' => const StatusChip('Failed', tone: StatusTone.danger),
      'refunded' => const StatusChip('Refunded'),
      'partially_refunded' => const StatusChip('Part refunded'),
      _ => const SizedBox.shrink(),
    };
    final hue = switch (x.status) { 'succeeded' => t.success, 'pending' => t.warning, 'failed' => t.danger, _ => t.brand.bright };
    return AppListTile(
      icon: x.succeeded ? Icons.receipt_rounded : (x.pending ? Icons.hourglass_top_rounded : Icons.error_outline_rounded),
      color: hue,
      title: x.receiptNo ?? x.invoiceNo,
      subtitle: [x.methodLabel, if (x.paidAt != null) fmtFull(x.paidAt!), x.invoiceNo].join('  ·  '),
      onTap: x.succeeded ? () => context.push(SharedRoutes.receipt(x.id)) : null,
      trailing: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [Text(formatMinor(x.amountMinor, currency: currency), style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700)), const SizedBox(height: 4), chip]),
    );
  }
}
