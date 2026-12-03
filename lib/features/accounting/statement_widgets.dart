import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../../core/util/format.dart';
import 'accounting_logic.dart';
import 'accounting_models.dart';
import 'accounting_widgets.dart';

/// The key under which a whole section (not an account) is folded in the set of folded groups.
String sectionKey(StatementSection s) => 'section:${s.key}';

/// One row of a statement as a stacked line: the account and its code on the left, the amount on the right (in the natural sign of the
/// account), and with a comparison the earlier figure and the change under the name. A group folds and opens; an account opens its ledger.
class StatementRowTile extends StatelessWidget {
  const StatementRowTile({super.key, required this.row, required this.currency, required this.expanded, required this.hidden, required this.hasCompare, this.onToggle, this.onOpen});
  final StatementRow row;
  final String currency;
  final bool expanded;

  /// How many rows a folded group hides.
  final int hidden;
  final bool hasCompare;
  final VoidCallback? onToggle;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final amount = formatMinor(row.amountMinor, currency: currency);
    final compare = row.compareMinor;
    final before = compare == null ? null : formatMinor(compare, currency: currency);
    final change = compare == null ? null : changeText(row.amountMinor, compare, currency: currency);
    final note = row.isGroup && !expanded && hidden > 0 ? plural(hidden, 'account') : null;
    return TreeRowFrame(
      level: row.level,
      isGroup: row.isGroup,
      expanded: expanded,
      onToggle: onToggle,
      onOpen: row.hasLedger ? onOpen : null,
      semanticLabel: [row.name, if (row.code.isNotEmpty) 'code ${row.code}', amount, if (before != null) 'before $before, $change', if (row.isGroup) (expanded ? 'open' : 'folded')].join(', '),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AccountTitle(name: row.name, code: row.code, note: note, bold: row.isGroup),
                if (hasCompare && before != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('Before $before  ·  $change', style: context.text.labelSmall?.copyWith(color: t.textTertiary)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: Gaps.sm),
          Text(amount, style: moneyStyle(context, bold: row.isGroup)),
        ],
      ),
    );
  }
}

/// A section of a statement (Income, Expenses, Assets ...) as a card: its name and total, then its accounts and groups. The header folds the
/// whole section; the groups inside fold on their own.
class StatementSectionCard extends StatelessWidget {
  const StatementSectionCard({super.key, required this.section, required this.currency, required this.collapsed, required this.onToggle, required this.hasCompare, this.onOpenAccount});
  final StatementSection section;
  final String currency;

  /// Folded groups and folded sections.
  final Set<String> collapsed;
  final ValueChanged<String> onToggle;
  final bool hasCompare;
  final ValueChanged<StatementRow>? onOpenAccount;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final folded = collapsed.contains(sectionKey(section));
    final all = displayRows(section);
    final rows = folded ? const <StatementRow>[] : visibleRows(all, collapsed);
    final total = formatMinor(section.totalMinor, currency: currency);
    final compare = section.compareTotalMinor;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: !folded,
            label: '${section.label}, $total${compare == null ? '' : ', before ${formatMinor(compare, currency: currency)}'}',
            excludeSemantics: true,
            child: InkWell(
              onTap: () => onToggle(sectionKey(section)),
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.sm),
                child: Row(
                  children: [
                    AnimatedRotation(
                      turns: folded ? 0 : 0.25,
                      duration: Motion.fast,
                      child: Icon(Icons.chevron_right_rounded, color: t.textSecondary),
                    ),
                    const SizedBox(width: Gaps.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(section.label, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                          if (hasCompare && compare != null)
                            Text(
                              'Before ${formatMinor(compare, currency: currency)}  ·  ${changeText(section.totalMinor, compare, currency: currency)}',
                              style: context.text.labelSmall?.copyWith(color: t.textTertiary),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Gaps.sm),
                    Text(total, style: moneyStyle(context, bold: true, base: context.text.titleMedium)),
                  ],
                ),
              ),
            ),
          ),
          if (!folded && rows.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, Gaps.md),
              child: Text('Nothing in this period.', style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
            ),
          for (final r in rows) ...[
            const Divider(height: 1),
            StatementRowTile(
              row: r,
              currency: currency,
              expanded: !collapsed.contains(r.treeId),
              hidden: r.isGroup ? hiddenUnder(all, r.treeId) : 0,
              hasCompare: hasCompare,
              onToggle: () => onToggle(r.treeId),
              onOpen: onOpenAccount == null ? null : () => onOpenAccount!(r),
            ),
          ],
        ],
      ),
    );
  }
}

/// Two figures side by side with a verdict under them, for "assets against liabilities and equity" and "debit against credit".
class SideBySide extends StatelessWidget {
  const SideBySide({super.key, required this.leftLabel, required this.left, required this.rightLabel, required this.right, required this.badge, this.leftCaption, this.rightCaption});
  final String leftLabel;
  final String left;
  final String rightLabel;
  final String right;
  final Widget badge;
  final String? leftCaption;
  final String? rightCaption;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget side(String label, String value, String? caption) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: figureStyle(context, size: 22), maxLines: 1),
          ),
          if (caption != null) Text(caption, style: context.text.labelSmall?.copyWith(color: t.textTertiary)),
        ],
      ),
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              side(leftLabel, left, leftCaption),
              const SizedBox(width: Gaps.md),
              side(rightLabel, right, rightCaption),
            ],
          ),
          const SizedBox(height: Gaps.md),
          badge,
        ],
      ),
    );
  }
}
