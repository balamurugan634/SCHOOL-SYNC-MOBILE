import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import '../../data/models/claims.dart';
import '../../data/repositories/files_repository.dart';
import '../workspace/workspace.dart';
import 'claim_receipts.dart';
import 'claims_logic.dart';

/// The status of a claim as a chip: a word and an icon, never colour alone.
class ClaimStatusChip extends StatelessWidget {
  const ClaimStatusChip(this.claim, {super.key});
  final ClaimSummary claim;

  @override
  Widget build(BuildContext context) => StatusChip(claimStatusLabel(claim), tone: claimStatusTone(claim), icon: claimStatusIcon(claim));
}

/// One claim in a list: number and date, status, title, who (when it is not mine), the amount and anything to check.
class ClaimCard extends StatelessWidget {
  const ClaimCard({super.key, required this.claim, required this.currency, this.onTap, this.leading, this.showClaimant = false, this.trailingAction});
  final ClaimSummary claim;
  final String currency;
  final VoidCallback? onTap;

  /// A checkbox or the like, before the text (bulk pay).
  final Widget? leading;

  /// Show who raised it (queues).
  final bool showClaimant;

  /// A quick action under the amount line (one-tap approve).
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final who = [if (showClaimant && claim.claimantName.isNotEmpty) claim.claimantName, if (showClaimant && (claim.department ?? '').isNotEmpty) claim.department!].join('  ·  ');
    final when = claim.claimDate == null ? '' : fmtShort(claim.claimDate!);
    final amount = formatMinor(claim.amountMinor, currency: currency);
    final label = '${claim.claimNo}, ${claim.title}, ${claimStatusLabel(claim)}, $amount${who.isEmpty ? '' : ', $who'}${claim.warningCount > 0 ? ', ${claim.warningCount} to check' : ''}';
    return AppCard(
      onTap: onTap,
      semanticLabel: label,
      padding: const EdgeInsets.all(Gaps.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: Gaps.sm)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ChipLine(
                  chip: ClaimStatusChip(claim),
                  child: Text([claim.claimNo, if (when.isNotEmpty) when].join('  ·  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
                ),
                const SizedBox(height: Gaps.xs),
                Text(claim.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                if (who.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall)),
                const SizedBox(height: Gaps.sm),
                Wrap(
                  spacing: Gaps.sm,
                  runSpacing: Gaps.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(amount, style: figureStyle(context, size: 18)),
                    if (claim.reduced) Text('of ${formatMinor(claim.totalMinor, currency: currency)} claimed', style: context.text.bodySmall),
                    Text(plural(claim.lineCount, 'line'), style: context.text.bodySmall),
                    if (claim.warningCount > 0) StatusChip('${claim.warningCount} to check', tone: StatusTone.warning, icon: Icons.flag_outlined),
                  ],
                ),
                if (trailingAction != null) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: trailingAction),
              ],
            ),
          ),
          if (onTap != null && leading == null) Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.chevron_right_rounded, color: t.textTertiary)),
        ],
      ),
    );
  }
}

/// "Nothing here" for a claim list, with the right words for the filter.
class ClaimsEmpty extends StatelessWidget {
  const ClaimsEmpty({super.key, required this.title, required this.message, this.actionLabel, this.onAction});
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => EmptyState(icon: Icons.receipt_long_outlined, title: title, message: message, compact: true, actionLabel: actionLabel, onAction: onAction);
}

/// One figure of the strip at the top of a tab: a count with its label and the amount.
class ClaimFigure {
  const ClaimFigure({required this.label, required this.amount, this.color, this.onTap});
  final String label;
  final ClaimAmount amount;
  final Color? color;
  final VoidCallback? onTap;
}

/// The totals at the top of a tab as ONE compact card (a row of figures: count, label, amount), so the list starts high on the screen.
/// A figure with a [ClaimFigure.onTap] filters the list below it.
class ClaimFigures extends StatelessWidget {
  const ClaimFigures({super.key, required this.figures, required this.currency});
  final List<ClaimFigure> figures;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AppCard(
      padding: EdgeInsets.zero,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, f) in figures.indexed) ...[
              if (i > 0) VerticalDivider(width: 1, thickness: 1, color: t.border),
              Expanded(
                child: Semantics(
                  button: f.onTap != null,
                  label: '${f.label}: ${f.amount.count}${f.amount.count == 0 ? '' : ', ${formatMinor(f.amount.amountMinor, currency: currency)}'}',
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: f.onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Gaps.sm, vertical: Gaps.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${f.amount.count}', style: figureStyle(context, size: 24, color: f.color == null ? null : Tint(f.color!).strong(t))),
                          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(f.label, maxLines: 1, style: context.text.labelMedium?.copyWith(color: t.textSecondary))),
                          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(f.amount.count == 0 ? '-' : formatMinor(f.amount.amountMinor, currency: currency), maxLines: 1, style: context.text.labelSmall?.copyWith(color: t.textTertiary))),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── lines and receipts ───────────────────────────────────────────────────────────────────────────

/// One expense line of a claim, with the approver's amount and reason, warnings and its receipts.
class ClaimLineCard extends StatelessWidget {
  const ClaimLineCard({super.key, required this.line, required this.currency, required this.warnings, required this.onOpenReceipt});
  final ClaimLine line;
  final String currency;
  final List<ClaimWarning> warnings;
  final void Function(int index) onOpenReceipt;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final detail = [if ((line.vendor ?? '').isNotEmpty) line.vendor!, if ((line.billNo ?? '').isNotEmpty) 'Bill ${line.billNo}'].join('  ·  ');
    return AppCard(
      padding: const EdgeInsets.all(Gaps.md),
      semanticLabel: 'Line ${line.lineNo}, ${line.categoryName}, ${line.description}, ${formatMinor(line.amountMinor, currency: currency)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: Gaps.sm,
                  runSpacing: Gaps.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusChip(line.categoryName),
                    if (line.date != null) Text(fmtDay(line.date!), style: context.text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Text(
                formatMinor(line.amountMinor, currency: currency),
                style: figureStyle(context, size: 16, color: line.reduced ? t.textTertiary : null).copyWith(decoration: line.reduced ? TextDecoration.lineThrough : null),
              ),
            ],
          ),
          const SizedBox(height: Gaps.sm),
          Text(line.description, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
          if (detail.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(detail, style: context.text.bodySmall)),
          if (line.approvedMinor != null && line.reduced) ...[
            const SizedBox(height: Gaps.sm),
            Row(
              children: [
                StatusChip(line.rejected ? 'Line rejected' : 'Allowed ${formatMinor(line.approvedMinor!, currency: currency)}', tone: line.rejected ? StatusTone.danger : StatusTone.warning, icon: line.rejected ? Icons.close_rounded : Icons.arrow_downward_rounded),
              ],
            ),
            if ((line.decisionNote ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: Text(line.decisionNote!, style: context.text.bodySmall?.copyWith(color: t.textSecondary))),
          ],
          for (final w in warnings) Padding(padding: const EdgeInsets.only(top: Gaps.sm), child: _InlineWarning(w.message)),
          const SizedBox(height: Gaps.sm),
          if (line.receipts.isEmpty)
            Row(children: [Icon(Icons.receipt_outlined, size: 16, color: t.textTertiary), const SizedBox(width: Gaps.xs), Text('No receipt attached', style: context.text.bodySmall?.copyWith(color: t.textTertiary))])
          else
            Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.sm,
              children: [
                for (final (i, r) in line.receipts.indexed) ReceiptThumb(fileId: r.fileId, name: r.name, isImage: r.isImage, isPdf: r.isPdf, onTap: () => onOpenReceipt(i)),
              ],
            ),
        ],
      ),
    );
  }
}

class _InlineWarning extends StatelessWidget {
  const _InlineWarning(this.message);
  final String message;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.flag_outlined, size: 16, color: t.warning)),
        const SizedBox(width: Gaps.xs),
        Expanded(child: Text(message, style: context.text.bodySmall?.copyWith(color: t.warning))),
      ],
    );
  }
}

/// The timeline of a claim: who did what and when, with the note they left.
class ClaimTimeline extends StatelessWidget {
  const ClaimTimeline({super.key, required this.events});
  final List<ClaimEvent> events;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.md, Gaps.md, Gaps.xs),
      child: Column(
        children: [
          for (final (i, e) in events.indexed)
            Builder(
              builder: (context) {
                final (word, icon) = claimEventStyle(e.kind);
                final who = [if ((e.actorName ?? '').isNotEmpty) e.actorName!, if (e.at != null) fmtDateTime(e.at!)].join('  ·  ');
                return Semantics(
                  container: true,
                  label: '$word. $who. ${e.note ?? ''}',
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: Gaps.md),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Column(
                            children: [
                              IconTile(icon: icon, size: 32, iconSize: 18, color: i == events.length - 1 ? t.brand.bright : t.textTertiary),
                            ],
                          ),
                          const SizedBox(width: Gaps.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(word, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                                if (who.isNotEmpty) Text(who, style: context.text.bodySmall),
                                if ((e.note ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: Gaps.xs), child: Text(e.note!, style: context.text.bodyMedium)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// A small section title for the claim screens.
class ClaimSectionTitle extends StatelessWidget {
  const ClaimSectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm),
    child: Row(
      children: [
        Expanded(child: Semantics(header: true, child: Text(text, style: context.text.titleMedium))),
        ?trailing,
      ],
    ),
  );
}

/// Opens a stored receipt: a picture in the viewer (swipe between the pictures of the line), a PDF in the phone's PDF app.
Future<void> openClaimReceipt(BuildContext context, WidgetRef ref, List<ClaimReceipt> receipts, int index) async {
  final r = receipts[index];
  if (r.isImage) {
    final images = receipts.where((x) => x.isImage).toList(growable: false);
    await Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => ReceiptViewerScreen(receipts: images, initial: images.indexOf(r))));
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(filesRepositoryProvider).openFileId(r.fileId, name: r.name);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(claimsError(e))));
  }
}
