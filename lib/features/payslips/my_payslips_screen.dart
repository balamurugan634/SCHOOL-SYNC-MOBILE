import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/paged.dart' show CursorFooter;
import '../../core/util/format.dart';
import '../../core/util/payroll_format.dart';
import '../../data/models/payroll/my_payslips.dart';
import '../../router/routes_payroll.dart';
import '../security/secure_scope.dart';
import '../workspace/workspace.dart';
import 'payslips_providers.dart';

/// "My payslips" for every staff role: the year's take-home pay and the paid payslips, newest month first. Tap one for its lines.
/// Only paid payslips are listed (a payslip appears here once the salary is marked as paid, and the app is told).
class MyPayslipsScreen extends StatelessWidget {
  const MyPayslipsScreen({super.key});

  @override
  Widget build(BuildContext context) => const SecureScope(
    // The list is only read once the gate has let the person in.
    child: FeatureGate(label: 'My payslips', anyPermission: ['payslips:view'], child: _MyPayslipsBody()),
  );
}

class _MyPayslipsBody extends ConsumerStatefulWidget {
  const _MyPayslipsBody();

  @override
  ConsumerState<_MyPayslipsBody> createState() => _MyPayslipsBodyState();
}

class _MyPayslipsBodyState extends ConsumerState<_MyPayslipsBody> {
  /// null = the school's current year (what the server answers with no year).
  int? _year;

  @override
  Widget build(BuildContext context) {
    final provider = myPayslipsProvider(_year);
    final v = ref.watch(provider);
    final currency = ref.watch(currencyProvider);

    Future<void> refresh() async {
      ref.invalidate(provider);
      try {
        await ref.read(provider.future);
      } catch (_) {}
    }

    return StaffFrame(
      title: 'My payslips',
      body: AsyncBody<MyPayslipsState>(
        value: v,
        onRetry: refresh,
        loading: const PayslipListSkeleton(),
        data: (s) => RefreshScroll(
          onRefresh: refresh,
          children: [
            if (s.yearChoices.length > 1) Padding(padding: const EdgeInsets.only(bottom: Gaps.sm), child: FilterChips<int>(options: s.yearChoices, selected: s.year, onSelected: (y) => setState(() => _year = y), labelOf: (y) => '$y', padding: EdgeInsets.zero)),
            if (s.items.isEmpty)
              EmptyState(
                illo: Illo.emptyGeneric,
                title: s.years.isEmpty ? 'No payslips yet' : 'No payslips in ${s.year}',
                message: s.years.isEmpty ? 'Your payslips appear here after your salary is paid.' : 'Choose another year to see the payslips of that year.',
                compact: true,
              )
            else ...[
              YearSummary(state: s, currency: currency),
              const GroupLabel('Payslips'),
              ...Staggered.wrap([for (final p in s.items) Padding(padding: const EdgeInsets.only(bottom: Gaps.sm), child: PayslipTile(p, currency: currency, onTap: () => context.push(PayrollRoutes.myPayslip(p.id))))], once: 'my-payslips'),
              CursorFooter(list: s.asCursorList, onMore: () => ref.read(provider.notifier).loadMore()),
            ],
          ],
        ),
      ),
    );
  }
}

/// The year's take-home pay with the totals under it.
class YearSummary extends StatelessWidget {
  const YearSummary({super.key, required this.state, required this.currency});
  final MyPayslipsState state;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = state.cards;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroCard(
          tone: HeroTone.soft,
          eyebrow: 'Take-home pay in ${state.year}',
          title: formatMinor(c.netMinor, currency: currency),
          titleWidget: Text(formatMinor(c.netMinor, currency: currency), style: figureStyle(context, size: 34)),
          subtitle: '${plural(c.count, 'payslip')} paid',
          minHeight: 110,
          playOnceKey: 'my-payslips-hero',
          trailing: IconTile(icon: Icons.payments_rounded, color: t.success, size: 64, iconSize: 32),
        ),
        const SizedBox(height: Gaps.md),
        AppCard(
          child: Column(
            children: [
              FactRow('Gross pay', formatMinor(c.grossMinor, currency: currency)),
              FactRow('Deductions', formatMinor(c.deductionsMinor, currency: currency)),
              if (c.lopDays > 0) FactRow('Loss of pay', daysText(c.lopDays), valueColor: t.warning),
            ],
          ),
        ),
      ],
    );
  }
}

/// One paid payslip: the month, when it was paid, the net pay, and a note when part of the month was loss of pay.
class PayslipTile extends StatelessWidget {
  const PayslipTile(this.p, {super.key, required this.currency, required this.onTap});
  final MyPayslip p;
  final String currency;
  final VoidCallback onTap;

  /// "Paid 30 Nov 2026  ·  Bank transfer"
  static String paidLine(MyPayslip p) => [if (p.paidOn != null) 'Paid ${fmtFull(p.paidOn!)}' else 'Paid', payModeLabel(p.payMode)].join('  ·  ');

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final net = formatMinor(p.netMinor, currency: currency);
    return AppCard(
      onTap: onTap,
      semanticLabel: '${monthTitle(p.month)}, net pay $net, ${paidLine(p)}${p.hasLossOfPay ? ', ${daysText(p.lopDays)} loss of pay' : ''}',
      child: Row(
        children: [
          IconTile(icon: Icons.receipt_long_rounded, size: 44, iconSize: 22, color: t.brand.bright),
          const SizedBox(width: Gaps.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(monthTitle(p.month), style: context.text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(paidLine(p), style: context.text.bodySmall?.copyWith(color: t.textSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                if (p.hasLossOfPay) Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: StatusChip('${daysText(p.lopDays)} loss of pay', tone: StatusTone.warning)),
              ],
            ),
          ),
          const SizedBox(width: Gaps.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(net, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
              Text('Net pay', style: context.text.labelSmall?.copyWith(color: t.textTertiary)),
            ],
          ),
          Icon(Icons.chevron_right_rounded, color: t.textTertiary),
        ],
      ),
    );
  }
}

class PayslipListSkeleton extends StatelessWidget {
  const PayslipListSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        child: Column(children: [SkeletonHero(height: 120), SizedBox(height: Gaps.md), SkeletonCard(lines: 2), SizedBox(height: Gaps.md), SkeletonCard(lines: 2), SizedBox(height: Gaps.sm), SkeletonCard(lines: 2)]),
      ),
    ),
  );
}
