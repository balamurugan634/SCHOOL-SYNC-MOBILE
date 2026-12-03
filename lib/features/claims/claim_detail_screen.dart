import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/claims.dart';
import '../../data/repositories/claims_repository.dart';
import '../../router/routes_claims.dart';
import '../workspace/workspace.dart';
import 'claim_decision_sheets.dart';
import 'claim_pay_sheet.dart';
import 'claim_widgets.dart';
import 'claims_logic.dart';
import 'claims_providers.dart';

/// One claim: the summary, what the approver said, the lines with their receipts, warnings, the timeline, and exactly the buttons
/// `can` allows (edit, send, take back, delete, approve, reject, send back, pay, take off salary).
class ClaimDetailScreen extends ConsumerWidget {
  const ClaimDetailScreen({super.key, required this.claimId});
  final String claimId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(claimDetailProvider(claimId));
    final detail = value.value;
    final currency = ref.watch(currencyProvider);
    Future<void> refresh() async {
      refreshClaims(ref, id: claimId);
      try {
        await ref.read(claimDetailProvider(claimId).future);
      } catch (_) {}
    }

    final bar = detail == null ? null : ClaimActionBar.from(detail.can);
    return Scaffold(
      appBar: AppBar(title: Text(detail?.claimNo ?? 'Expense claim')),
      body: AsyncBody<ClaimDetail>(
        value: value,
        onRetry: () => ref.invalidate(claimDetailProvider(claimId)),
        loading: const SingleChildScrollView(physics: NeverScrollableScrollPhysics(), child: Padding(padding: EdgeInsets.only(top: Gaps.sm), child: SkeletonList(count: 4))),
        data: (d) => RefreshScroll(
          onRefresh: refresh,
          padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.huge),
          children: [
            const ReadOnlyBanner(),
            _Summary(d, currency: currency),
            ..._notes(context, d, currency),
            ClaimSectionTitle('Expenses', trailing: Text(plural(d.lines.length, 'line'), style: context.text.bodySmall)),
            for (final (i, l) in d.lines.indexed) Padding(padding: const EdgeInsets.only(bottom: Gaps.sm), child: ClaimLineCard(line: l, currency: currency, warnings: d.warningsFor(i), onOpenReceipt: (r) => openClaimReceipt(context, ref, l.receipts, r))),
            if (d.timeline.isNotEmpty) ...[const ClaimSectionTitle('History'), ClaimTimeline(events: d.timeline)],
          ],
        ),
      ),
      bottomNavigationBar: detail == null || bar == null || bar.isEmpty ? null : _ActionBar(claim: detail, bar: bar, currency: currency),
    );
  }

  /// The banners about this claim: sent back / rejected / approved note, the payment, and the warnings of the whole claim.
  List<Widget> _notes(BuildContext context, ClaimDetail d, String currency) {
    final out = <Widget>[];
    final note = d.decisionNote;
    final by = d.decidedByName == null ? '' : ' (${d.decidedByName})';
    if (d.status == ClaimStatus.returned) {
      out.add(InfoBanner(tone: BannerTone.warning, icon: Icons.reply_rounded, title: 'Sent back for changes', message: (note ?? '').isEmpty ? 'Please check the claim and send it again.' : '$note${d.decidedByName == null ? '' : '\n- ${d.decidedByName}'}'));
    } else if (d.status == ClaimStatus.rejected) {
      out.add(InfoBanner(tone: BannerTone.danger, icon: Icons.cancel_outlined, title: 'Rejected', message: (note ?? '').isEmpty ? 'This claim was rejected.' : '$note${d.decidedByName == null ? '' : '\n- ${d.decidedByName}'}'));
    } else if ((note ?? '').isNotEmpty && (d.status == ClaimStatus.approved || d.status == ClaimStatus.paid)) {
      out.add(InfoBanner(icon: Icons.chat_bubble_outline_rounded, title: 'Note from the approver$by', message: note!));
    }
    final pay = claimPaymentLine(d, reference: d.paymentReference);
    if (pay != null) out.add(InfoBanner(tone: BannerTone.success, icon: d.status == ClaimStatus.paid ? Icons.payments_outlined : Icons.event_available_outlined, message: pay));
    for (final w in d.claimWarnings) {
      out.add(InfoBanner(tone: BannerTone.warning, icon: Icons.flag_outlined, title: w.code == 'OVER_LIMIT' ? 'Over a limit' : 'To check', message: w.message));
    }
    return [for (final w in out) Padding(padding: const EdgeInsets.only(top: Gaps.md), child: w)];
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.d, {required this.currency});
  final ClaimDetail d;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final decided = d.decidedAt == null ? null : '${fmtFull(d.decidedAt!)}${d.decidedByName == null ? '' : ' by ${d.decidedByName}'}';
    return AppCard(
      tone: CardTone.raised,
      padding: const EdgeInsets.all(Gaps.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChipLine(chip: ClaimStatusChip(d), child: Text(d.claimNo, style: context.text.labelMedium?.copyWith(color: t.textSecondary))),
          const SizedBox(height: Gaps.xs),
          Semantics(header: true, child: Text(d.title, style: context.text.titleLarge)),
          if (!d.mine && d.claimantName.isNotEmpty) ...[
            const SizedBox(height: Gaps.md),
            Row(
              children: [
                UserAvatar(name: d.claimantName, size: 40),
                const SizedBox(width: Gaps.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(d.claimantName, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      Text([if (d.employeeId.isNotEmpty) d.employeeId, if ((d.department ?? '').isNotEmpty) d.department!].join('  ·  '), style: context.text.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: Gaps.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: _Figure(label: 'Claimed', value: formatMinor(d.totalMinor, currency: currency), muted: d.approvedMinor != null && d.reduced)),
              if (d.approvedMinor != null) Expanded(child: _Figure(label: d.status == ClaimStatus.rejected ? 'Allowed' : 'Approved', value: formatMinor(d.approvedMinor!, currency: currency), color: d.reduced ? t.warning : t.success)),
            ],
          ),
          const SizedBox(height: Gaps.md),
          const Divider(),
          if (d.claimDate != null) FactRow('Claim date', fmtFull(d.claimDate!)),
          if ((d.event ?? '').isNotEmpty) FactRow('Event or trip', d.event!),
          if (d.submittedAt != null) FactRow('Sent', fmtDateTime(d.submittedAt!)),
          if (decided != null) FactRow('Decided', decided),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.color, this.muted = false});
  final String label;
  final String value;
  final Color? color;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      container: true,
      label: '$label $value',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: figureStyle(context, size: 26, color: muted ? t.textTertiary : color).copyWith(decoration: muted ? TextDecoration.lineThrough : null))),
        ],
      ),
    );
  }
}

/// The buttons at the foot of the claim, driven only by [ClaimDetail.can].
class _ActionBar extends ConsumerStatefulWidget {
  const _ActionBar({required this.claim, required this.bar, required this.currency});
  final ClaimDetail claim;
  final ClaimActionBar bar;
  final String currency;

  @override
  ConsumerState<_ActionBar> createState() => _ActionBarState();
}

class _ActionBarState extends ConsumerState<_ActionBar> {
  bool _busy = false;

  ClaimDetail get _c => widget.claim;
  ClaimsRepository get _repo => ref.read(claimsRepositoryProvider);

  Future<void> _write(Future<void> Function() call, {required String success}) async {
    setState(() => _busy = true);
    final ok = await runWrite(
      context,
      ref,
      call,
      success: success,
      onError: (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(claimsError(e)), duration: const Duration(seconds: 7)));
        if (isStaleClaimError(e)) refreshClaims(ref, id: _c.id);
      },
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) refreshClaims(ref, id: _c.id);
  }

  Future<void> _run(ClaimAction a) async {
    if (_busy || claimsReadOnlyGuard(context, ref)) return;
    final messenger = ScaffoldMessenger.of(context);
    switch (a) {
      case ClaimAction.edit:
        unawaited(context.push(ClaimsRoutes.edit(_c.id)));
      case ClaimAction.submit:
        final ok = await confirmAction(context, title: 'Send ${_c.claimNo} for approval?', message: '${formatMinor(_c.totalMinor, currency: widget.currency)} in ${plural(_c.lines.length, 'line')} goes to the approver. You can take it back until it is decided.', confirmLabel: 'Send');
        if (ok && mounted) await _write(() async => _repo.submit(_c.id), success: '${_c.claimNo} was sent for approval.');
      case ClaimAction.withdraw:
        final ok = await confirmAction(context, title: 'Take back ${_c.claimNo}?', message: 'It goes back to a draft so you can change it. The approver will not see it until you send it again.', confirmLabel: 'Take back');
        if (ok && mounted) await _write(() async => _repo.withdraw(_c.id), success: 'It is a draft again.');
      case ClaimAction.delete:
        final ok = await confirmAction(context, title: 'Delete ${_c.claimNo}?', message: 'This draft and its receipts are removed. This cannot be undone.', confirmLabel: 'Delete', destructive: true);
        if (!ok || !mounted) return;
        setState(() => _busy = true);
        try {
          await _repo.delete(_c.id);
          if (!mounted) return;
          refreshClaims(ref);
          messenger.showSnackBar(const SnackBar(content: Text('The draft was deleted.')));
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(ClaimsRoutes.list);
          }
        } catch (e) {
          if (mounted) {
            setState(() => _busy = false);
            messenger.showSnackBar(SnackBar(content: Text(claimsError(e))));
            if (isStaleClaimError(e)) refreshClaims(ref, id: _c.id);
          }
        }
      case ClaimAction.approve:
        final ok = await showApproveSheet(context, claim: _c, currency: widget.currency, onApprove: (note, lines) async {
          try {
            await _repo.approve(_c.id, note: note, lines: lines);
          } catch (e) {
            if (isStaleClaimError(e)) refreshClaims(ref, id: _c.id);
            rethrow;
          }
        });
        if (ok && mounted) {
          refreshClaims(ref, id: _c.id);
          messenger.showSnackBar(SnackBar(content: Text('${_c.claimNo} was approved.')));
        }
      case ClaimAction.reject:
        final ok = await showClaimReasonDialog(
          context,
          title: 'Reject ${_c.claimNo}?',
          message: 'The claim is closed and ${_c.claimantName.split(' ').first} is told why. They cannot send it again.',
          confirmLabel: 'Reject',
          noteLabel: 'Reason',
          destructive: true,
          onSubmit: (note) => _decide(() => _repo.reject(_c.id, note: note)),
        );
        if (ok && mounted) {
          refreshClaims(ref, id: _c.id);
          messenger.showSnackBar(SnackBar(content: Text('${_c.claimNo} was rejected.')));
        }
      case ClaimAction.returnClaim:
        final ok = await showClaimReasonDialog(
          context,
          title: 'Send ${_c.claimNo} back?',
          message: '${_c.claimantName.split(' ').first} is asked to change it and send it again.',
          confirmLabel: 'Send back',
          noteLabel: 'What needs changing?',
          onSubmit: (note) => _decide(() => _repo.returnClaim(_c.id, note: note)),
        );
        if (ok && mounted) {
          refreshClaims(ref, id: _c.id);
          messenger.showSnackBar(SnackBar(content: Text('${_c.claimNo} was sent back.')));
        }
      case ClaimAction.pay:
        final result = await showClaimPaySheet(context, claims: [_c], currency: widget.currency);
        if (result != null && mounted) {
          refreshClaims(ref, id: _c.id);
          messenger.showSnackBar(SnackBar(content: Text(claimPayResultLine(result))));
        }
      case ClaimAction.unschedule:
        final ok = await confirmAction(context, title: 'Take ${_c.claimNo} off the salary?', message: 'It is no longer added to the ${monthLabel(_c.salaryMonth)} salary and can be paid another way.', confirmLabel: 'Take off salary');
        if (ok && mounted) await _write(() async => _repo.unschedule(_c.id), success: 'It is off the salary. You can pay it now.');
    }
  }

  Future<void> _decide(Future<void> Function() call) async {
    try {
      await call();
    } catch (e) {
      if (isStaleClaimError(e)) refreshClaims(ref, id: _c.id);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final readOnly = ref.watch(readOnlyProvider);
    final bar = widget.bar;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(color: t.surface, border: Border(top: BorderSide(color: t.border))),
        padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (bar.secondary.isNotEmpty)
              Wrap(
                spacing: Gaps.sm,
                runSpacing: Gaps.xs,
                alignment: WrapAlignment.center,
                children: [
                  for (final a in bar.secondary)
                    TextButton.icon(
                      onPressed: _busy || readOnly ? null : () => _run(a),
                      icon: Icon(claimActionIcon(a), size: 18),
                      label: Text(claimActionLabel(a)),
                      style: TextButton.styleFrom(minimumSize: const Size(48, 44), foregroundColor: a == ClaimAction.reject || a == ClaimAction.delete ? t.danger : t.brand.ink),
                    ),
                ],
              ),
            if (bar.primary != null) ...[
              if (bar.secondary.isNotEmpty) const SizedBox(height: Gaps.xs),
              PrimaryButton(label: claimActionLabel(bar.primary!), icon: claimActionIcon(bar.primary!), loading: _busy, haptic: true, onPressed: readOnly ? null : () => _run(bar.primary!)),
            ],
          ],
        ),
      ),
    );
  }
}
