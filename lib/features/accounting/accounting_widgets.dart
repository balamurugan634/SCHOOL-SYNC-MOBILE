import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../security/secure_scope.dart';
import '../workspace/workspace.dart';
import 'accounting_logic.dart';
import 'accounting_period.dart';

/// A figure in tabular numerals so a column of amounts lines up.
TextStyle moneyStyle(BuildContext context, {bool bold = false, Color? color, TextStyle? base}) =>
    (base ?? context.text.bodyMedium)!.copyWith(fontWeight: bold ? FontWeight.w700 : FontWeight.w600, color: color, fontFeatures: const [FontFeature.tabularFigures()]);

/// The colour a result is drawn in: green for a surplus, red for a deficit, plain for zero.
Color resultColor(BuildContext context, int minor) {
  final t = context.tokens;
  return minor > 0 ? t.success : (minor < 0 ? t.danger : t.text);
}

// ── period bar ────────────────────────────────────────────────────────────────────────────────

/// The period of a statement under the header: what it covers in words and dates; a tap opens the picker.
class PeriodBar extends StatelessWidget {
  const PeriodBar({super.key, required this.title, this.subtitle, required this.onTap, this.label = 'Period'});
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// The first word of the screen reader's sentence ("Period: FY 2026-27 so far. Choose another").
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.page, 0, Gaps.page, Gaps.sm),
      child: Semantics(
        button: true,
        label: '$label: $title${subtitle == null ? '' : ', $subtitle'}. Choose another',
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: Radii.field,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.sm),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: Radii.field,
              border: Border.all(color: t.border),
            ),
            child: Row(
              children: [
                Icon(Icons.event_outlined, size: 20, color: t.brand.ink),
                const SizedBox(width: Gaps.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: context.text.bodySmall?.copyWith(color: t.textSecondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                Icon(Icons.arrow_drop_down_rounded, color: t.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What a statement is compared with: three chips in a row.
class CompareChips extends StatelessWidget {
  const CompareChips({super.key, required this.selected, required this.onSelected, this.modes = CompareMode.values, this.labelOf});
  final CompareMode selected;
  final ValueChanged<CompareMode> onSelected;
  final List<CompareMode> modes;

  /// Another wording for a mode (the balance sheet compares dates, not periods).
  final String Function(CompareMode)? labelOf;

  @override
  Widget build(BuildContext context) => FilterChips<CompareMode>(
    options: modes,
    selected: selected,
    onSelected: onSelected,
    labelOf: labelOf ?? (m) => m.label,
    padding: const EdgeInsets.symmetric(horizontal: Gaps.page),
  );
}

// ── balance badge ─────────────────────────────────────────────────────────────────────────────

/// "Books balanced" (green) or "Does not balance" with the gap (red): the colour is never the only signal, there is an icon and a word.
class BalanceBadge extends StatelessWidget {
  const BalanceBadge({super.key, required this.check, required this.okLabel, this.failLabel = 'Does not balance', required this.currency});
  final BalanceCheck check;
  final String okLabel;
  final String failLabel;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final label = check.ok ? okLabel : (check.differenceMinor > 0 ? '$failLabel by ${balanceParts(check.differenceMinor, currency: currency).amount}' : failLabel);
    return Semantics(
      container: true,
      label: label,
      excludeSemantics: true,
      child: StatusChip(label, tone: check.ok ? StatusTone.success : StatusTone.danger, icon: check.ok ? Icons.check_circle_rounded : Icons.error_rounded),
    );
  }
}

// ── trees ─────────────────────────────────────────────────────────────────────────────────────

/// The frame of one row of an account tree: indented by its depth, a chevron on a group (a tap folds or opens it), a tap on an account
/// opens its statement. The content of the row is [child].
class TreeRowFrame extends StatelessWidget {
  const TreeRowFrame({super.key, required this.level, required this.isGroup, required this.expanded, required this.child, this.onToggle, this.onOpen, this.semanticLabel, this.tint = false});
  final int level;
  final bool isGroup;
  final bool expanded;
  final Widget child;
  final VoidCallback? onToggle;
  final VoidCallback? onOpen;
  final String? semanticLabel;

  /// A soft wash under the row (the header of a section).
  final bool tint;

  static const double _indent = 14;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tap = isGroup ? onToggle : onOpen;
    final depth = level < 0 ? 0 : (level > 5 ? 5 : level);
    return Semantics(
      button: tap != null,
      expanded: isGroup ? expanded : null,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: InkWell(
        onTap: tap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          color: tint ? t.subtle : null,
          padding: EdgeInsets.fromLTRB(Gaps.lg + depth * _indent, Gaps.sm, Gaps.lg, Gaps.sm),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: isGroup
                    ? AnimatedRotation(
                        turns: expanded ? 0.25 : 0,
                        duration: Motion.fast,
                        child: Icon(Icons.chevron_right_rounded, size: 22, color: t.textSecondary),
                      )
                    : null,
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Expand all" / "Collapse all" for a list of groups.
class FoldAllButton extends StatelessWidget {
  const FoldAllButton({super.key, required this.allFolded, required this.onPressed});
  final bool allFolded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(minimumSize: const Size(48, 44), foregroundColor: context.tokens.brand.ink),
      icon: Icon(allFolded ? Icons.unfold_more_rounded : Icons.unfold_less_rounded, size: 18),
      label: Text(allFolded ? 'Open all groups' : 'Fold all groups'),
    ),
  );
}

/// A name with its account code under it, for a row of any list of accounts.
class AccountTitle extends StatelessWidget {
  const AccountTitle({super.key, required this.name, this.code = '', this.note, this.bold = false});
  final String name;
  final String code;

  /// A word after the code ("5 accounts", "Switched off").
  final String? note;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final sub = [if (code.isNotEmpty) code, ?note].join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          style: context.text.bodyMedium?.copyWith(fontWeight: bold ? FontWeight.w600 : FontWeight.w500),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (sub.isNotEmpty)
          Text(
            sub,
            style: context.text.labelSmall?.copyWith(color: t.textTertiary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }
}

/// A small `label value` pair for the figures under a row.
class MiniFigure extends StatelessWidget {
  const MiniFigure(this.label, this.value, {super.key, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label ',
            style: TextStyle(color: t.textTertiary),
          ),
          TextSpan(
            text: value,
            style: TextStyle(color: color ?? t.textSecondary, fontWeight: FontWeight.w500),
          ),
        ],
      ),
      style: context.text.labelSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    );
  }
}

// ── states ────────────────────────────────────────────────────────────────────────────────────

/// What a screen shows while it loads: a few card skeletons.
class AccountingSkeleton extends StatelessWidget {
  const AccountingSkeleton({super.key, this.cards = 3});
  final int cards;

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
            for (var i = 0; i < cards; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: Gaps.sm),
                child: SkeletonCard(lines: 3),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The books are not set up yet: it is done on the website, so this says so and stops.
class NotSetUpState extends StatelessWidget {
  const NotSetUpState({super.key});

  @override
  Widget build(BuildContext context) => const EmptyState(
    icon: Icons.menu_book_outlined,
    title: 'The accounts are not set up yet',
    message: 'Ask your school office to open Accounting on the website and set it up. The statements appear here once the books have started.',
    compact: true,
  );
}

/// Every accounting screen sits inside this: no screenshots while it is open (these are the school's books), and a calm "No access" for a
/// role without `ledger:view`. Nothing is asked of the server until the gate has let the person in.
class AccountingGate extends StatelessWidget {
  const AccountingGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SecureScope(
    child: FeatureGate(label: 'Accounting', anyPermission: const ['ledger:view'], child: child),
  );
}
