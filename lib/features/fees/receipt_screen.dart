import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../core/util/format.dart';
import '../../data/models/fees.dart';
import '../../data/repositories/fees_repository.dart';
import '../../data/repositories/files_repository.dart';
import '../security/secure_scope.dart';
import 'fees_providers.dart';
import 'fees_widgets.dart';

class ReceiptScreen extends ConsumerStatefulWidget {
  const ReceiptScreen({super.key, required this.paymentId});
  final String paymentId;

  @override
  ConsumerState<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends ConsumerState<ReceiptScreen> {
  bool _busy = false;

  Future<void> _pdf(Receipt r) async {
    setState(() => _busy = true);
    try {
      await ref.read(filesRepositoryProvider).openFile(ref.read(feesRepositoryProvider).receiptPdfPath(widget.paymentId), fileName: 'receipt-${r.receiptNo}.pdf');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppException.from(e).displayMessage)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(receiptProvider(widget.paymentId));
    final t = context.tokens;
    return SecureScope(
      child: Scaffold(
        appBar: AppBar(title: const Text('Receipt')),
        body: AsyncBody<Receipt>(
          value: v,
          onRetry: () => ref.invalidate(receiptProvider(widget.paymentId)),
          loading: const _ReceiptSkeleton(),
          data: (r) => RefreshScroll(
            onRefresh: () async => ref.invalidate(receiptProvider(widget.paymentId)),
            children: [
              HeroCard(
                tone: HeroTone.soft,
                eyebrow: r.schoolName,
                title: formatMinor(r.amountMinor, currency: r.currency),
                titleWidget: Text(formatMinor(r.amountMinor, currency: r.currency), style: figureStyle(context, size: 34)),
                subtitle: [if (r.paidAt != null) fmtDateTime(r.paidAt!), 'Receipt ${r.receiptNo}'].join('  ·  '),
                minHeight: 110,
                playOnceKey: 'receipt-hero',
                trailing: IconTile(icon: Icons.verified_rounded, color: t.success, size: 64, iconSize: 32),
                bottom: const Align(alignment: Alignment.centerLeft, child: StatusChip('Paid', tone: StatusTone.success, icon: Icons.check_rounded)),
              ),
              const SectionHeader(title: 'Paid by', padding: EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm)),
              AppCard(
                child: Column(
                  children: [
                    FactRow('Student', r.studentName),
                    if (r.admissionNo != null) FactRow('Admission no.', r.admissionNo!),
                    if (r.gradeSection != null) FactRow('Class', r.gradeSection!),
                    FactRow('Invoice', r.invoiceNo),
                  ],
                ),
              ),
              const SectionHeader(title: 'Paid for', padding: EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm)),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final it in r.items) FeeLine(it.description, formatMinor(it.amountMinor, currency: r.currency)),
                    if (r.items.isNotEmpty) const Divider(height: Gaps.xl),
                    FactRow('Method', _method(r.method)),
                    if (r.reference != null) FactRow('Reference', r.reference!),
                    if (r.receivedBy != null) FactRow('Received by', r.receivedBy!),
                    FeeTotalWell(label: 'Amount paid', amount: formatMinor(r.amountMinor, currency: r.currency), tone: StatusTone.success),
                  ],
                ),
              ),
              const SizedBox(height: Gaps.xl),
              PrimaryButton(label: _busy ? 'Preparing PDF' : 'Download receipt', icon: Icons.download_rounded, loading: _busy, onPressed: _busy ? null : () => _pdf(r)),
            ],
          ),
        ),
      ),
    );
  }

  static String _method(String m) => switch (m) { 'bank_transfer' => 'Bank transfer', 'upi' => 'UPI', _ => '${m[0].toUpperCase()}${m.substring(1)}' };
}

class _ReceiptSkeleton extends StatelessWidget {
  const _ReceiptSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: const ShimmerScope(
      child: SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
        child: Column(children: [SkeletonHero(height: 130), SizedBox(height: Gaps.xl), SkeletonCard(lines: 3), SizedBox(height: Gaps.md), SkeletonCard(lines: 3)]),
      ),
    ),
  );
}
