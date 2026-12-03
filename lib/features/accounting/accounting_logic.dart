import '../../core/util/format.dart' show fmtFull, formatMinor;
import '../../data/models/me.dart';
import 'accounting_models.dart';
import 'accounting_period.dart';

/// What the signed-in person may do in the books (`ledger:*` at school scope: accountant, principal, administrator, super admin).
/// The API enforces every call; this only decides what to show.
class AccountingAccess {
  const AccountingAccess({this.view = false, this.export = false});

  /// Read every statement (`ledger:view`).
  final bool view;

  /// Download a statement as PDF, Excel or CSV (`ledger:export`).
  final bool export;

  static const none = AccountingAccess();

  factory AccountingAccess.of(Me? me) {
    if (me == null) return none;
    bool school(String key) => me.scopeOf(key) == PermissionScope.school;
    final view = school('ledger:view');
    return AccountingAccess(view: view, export: view && school('ledger:export'));
  }
}

// ── money ─────────────────────────────────────────────────────────────────────────────────────

/// A signed balance (debit minus credit) as a figure and the side it is on: `₹1,200` and `Dr`, `₹300` and `Cr`; nothing for zero.
({String amount, String side}) balanceParts(int signedMinor, {String currency = 'INR'}) =>
    (amount: formatMinor(signedMinor.abs(), currency: currency), side: signedMinor > 0 ? 'Dr' : (signedMinor < 0 ? 'Cr' : ''));

/// `₹1,200 Dr`, `₹300 Cr`, `₹0`.
String balanceText(int signedMinor, {String currency = 'INR'}) {
  final p = balanceParts(signedMinor, currency: currency);
  return p.side.isEmpty ? p.amount : '${p.amount} ${p.side}';
}

/// A column of a trial balance: the amount, or a dash when it is zero (an empty column reads better than a column of `₹0`).
String columnText(int minor, {String currency = 'INR'}) => minor == 0 ? '-' : formatMinor(minor, currency: currency);

/// "Surplus" for a positive result, "Deficit" for a negative one.
String surplusLabel(int minor) => minor < 0 ? 'Deficit' : (minor == 0 ? 'Break-even' : 'Surplus');

/// What a figure changed by against its comparison: `+₹1,200 (12%)`, `-₹300 (5%)`, `No change`. The percentage is left out when the
/// comparison was zero (nothing to be a percentage of).
String changeText(int amount, int compare, {String currency = 'INR'}) {
  final delta = amount - compare;
  if (delta == 0) return 'No change';
  final sign = delta > 0 ? '+' : '-';
  final pct = compare == 0 ? '' : ' (${(delta.abs() * 100 / compare.abs()).round()}%)';
  return '$sign${formatMinor(delta.abs(), currency: currency)}$pct';
}

// ── periods ───────────────────────────────────────────────────────────────────────────────────

/// `2026-27` -> `FY 2026-27`; a name that is not a plain year (`2025-26 - 2026-27`, a school's own name) is kept as it is.
String fiscalYearLabel(String name) => RegExp(r'^\d{4}(-\d{2})?$').hasMatch(name) ? 'FY $name' : name;

/// `1 Apr 2026 to 23 Nov 2026`.
String rangeText(DateTime from, DateTime to) => '${fmtFull(from)} to ${fmtFull(to)}';

/// The words on a period button: the financial year when the period is one (`FY 2026-27`, with `so far` for the running year), else the dates.
/// [fiscalYear] is the name the server answered with, so the default period reads right once it is known and sensibly before that.
String periodTitle(AccountingPeriod period, {String? fiscalYear}) => switch (period.kind) {
  PeriodKind.thisYear => fiscalYear == null ? 'This financial year so far' : '${fiscalYearLabel(fiscalYear)} so far',
  PeriodKind.fiscalYear => fiscalYearLabel(period.name ?? fiscalYear ?? 'Financial year'),
  PeriodKind.custom => rangeText(period.from!, period.to!),
};

/// The dates under the title: what the server answered with, or what the person chose while the answer is on its way (null for this year
/// before the first answer).
String? periodSubtitle(AccountingPeriod period, {DateTime? from, DateTime? to}) {
  if (period.kind == PeriodKind.custom) return null; // the title already is the dates
  final a = from ?? period.from, b = to ?? period.to;
  return a == null || b == null ? null : rangeText(a, b);
}

/// The financial years newest first, for the picker (the server lists them oldest first or in any order).
List<FiscalYear> newestFirst(List<FiscalYear> years) => [...years]..sort((a, b) => b.startDate.compareTo(a.startDate));

/// The date a balance sheet is cut at when a financial year is chosen: its last day, or today while the year is still running.
DateTime balanceSheetDateFor(FiscalYear fy, DateTime today) {
  final t = DateTime(today.year, today.month, today.day);
  return fy.endDate.isAfter(t) ? t : fy.endDate;
}

// ── trees: collapsing groups ──────────────────────────────────────────────────────────────────

/// The rows to draw when the groups in [collapsed] are folded: a folded group stays, everything below it goes. [rows] is a flat pre-order
/// list (a group, then what is inside it, deeper by one level), which is how the API sends statements and the trial balance.
List<T> visibleRows<T extends TreeRow>(List<T> rows, Set<String> collapsed) {
  final out = <T>[];
  int? hideBelow;
  for (final r in rows) {
    if (hideBelow != null) {
      if (r.level > hideBelow) continue;
      hideBelow = null;
    }
    out.add(r);
    if (r.isGroup && collapsed.contains(r.treeId)) hideBelow = r.level;
  }
  return out;
}

/// The ids of every group in [rows].
Set<String> groupIds<T extends TreeRow>(List<T> rows) => {
  for (final r in rows)
    if (r.isGroup) r.treeId,
};

/// Where a list starts: the groups from [fromLevel] down are folded, so a phone shows the main heads first and the person opens what
/// they want. Top-level groups stay open.
Set<String> defaultCollapsed<T extends TreeRow>(List<T> rows, {int fromLevel = 1}) => {
  for (final r in rows)
    if (r.isGroup && r.level >= fromLevel) r.treeId,
};

/// [collapsed] with the group [id] opened or folded.
Set<String> toggled(Set<String> collapsed, String id) => collapsed.contains(id) ? ({...collapsed}..remove(id)) : {...collapsed, id};

/// How many accounts a folded group hides (shown on its header, "5 accounts"): the accounts below it, not the groups in between.
int hiddenUnder<T extends TreeRow>(List<T> rows, String id) {
  final i = rows.indexWhere((r) => r.treeId == id);
  if (i < 0) return 0;
  var n = 0;
  for (var j = i + 1; j < rows.length && rows[j].level > rows[i].level; j++) {
    if (!rows[j].isGroup) n++;
  }
  return n;
}

/// The chart of accounts as a flat pre-order list: each root and its accounts below it, by code. An account whose parent is not in [accounts]
/// (a filtered list) counts as a root rather than disappearing. A parent loop in bad data cannot make this run forever.
List<ChartRow> buildChart(List<Account> accounts) {
  final ids = {for (final a in accounts) a.id};
  final byParent = <String?, List<Account>>{};
  for (final a in accounts) {
    final p = a.parentId != null && ids.contains(a.parentId) && a.parentId != a.id ? a.parentId : null;
    (byParent[p] ??= []).add(a);
  }
  for (final list in byParent.values) {
    list.sort((a, b) => a.code.compareTo(b.code));
  }
  final out = <ChartRow>[];
  final seen = <String>{};
  void walk(Account a, int level) {
    if (!seen.add(a.id)) return;
    out.add(ChartRow(a, level));
    for (final c in byParent[a.id] ?? const <Account>[]) {
      walk(c, level + 1);
    }
  }

  for (final root in byParent[null] ?? const <Account>[]) {
    walk(root, 0);
  }
  return out;
}

/// A section of a statement as it is drawn. The API sends the whole tree, starting with one top-level group that is the section itself
/// (`Income` inside `Income`); that wrapper is dropped and its children move up a level, so the card is not headed twice. A section that has
/// other top-level lines (the balance sheet's surplus line next to the equity group) is left whole.
List<StatementRow> displayRows(StatementSection s) {
  final rows = s.rows;
  final top = rows.where((r) => r.level == 0).toList();
  if (top.length == 1 && top.first.isGroup && rows.first.level == 0 && rows.first.isGroup) {
    return [for (final r in rows.skip(1)) r.withLevel(r.level - 1)];
  }
  return rows;
}

// ── checks ────────────────────────────────────────────────────────────────────────────────────

/// A "do the books agree" verdict with the size of what is off, so the screen can say how much.
class BalanceCheck {
  const BalanceCheck({required this.ok, this.differenceMinor = 0});
  final bool ok;

  /// The largest gap between the two sides, in minor units (0 when they match).
  final int differenceMinor;
}

/// The trial balance agrees when debits equal credits in every column (opening, period, closing). Worked out from the totals, and also
/// false when the server says so, so a flag the phone cannot reproduce is still shown.
BalanceCheck trialBalanceCheck(TrialBalance tb) {
  final t = tb.totals;
  final gaps = [(t.openingDebitMinor - t.openingCreditMinor).abs(), (t.periodDebitMinor - t.periodCreditMinor).abs(), (t.closingDebitMinor - t.closingCreditMinor).abs()];
  final gap = gaps.reduce((a, b) => a > b ? a : b);
  return BalanceCheck(ok: gap == 0 && tb.balanced, differenceMinor: gap);
}

/// The balance sheet agrees when assets equal liabilities plus equity (and the same on the comparison date).
BalanceCheck balanceSheetCheck(BalanceSheet bs) {
  var gap = (bs.assetsMinor - bs.liabilitiesAndEquityMinor).abs();
  final ca = bs.compareAssetsMinor, cl = bs.compareLiabilitiesAndEquityMinor;
  if (ca != null && cl != null) {
    final g = (ca - cl).abs();
    if (g > gap) gap = g;
  }
  return BalanceCheck(ok: gap == 0 && bs.balanced, differenceMinor: gap);
}

/// The whole books agree: every debit equals every credit.
BalanceCheck overviewCheck(AccountingOverview o) {
  final gap = (o.debitTotalMinor - o.creditTotalMinor).abs();
  return BalanceCheck(ok: gap == 0 && o.balanced, differenceMinor: gap);
}

// ── cash book ─────────────────────────────────────────────────────────────────────────────────

/// The days of a cash book, newest first (the API sends the oldest first).
List<CashDay> daysNewestFirst(CashBook book) => [...book.days]..sort((a, b) => b.date.compareTo(a.date));

/// The cash and bank accounts by kind: `all`, `cash`, `bank`.
const cashBookKinds = <String>['all', 'cash', 'bank'];

String cashKindLabel(String kind) => switch (kind) {
  'cash' => 'Cash',
  'bank' => 'Bank',
  _ => 'All',
};

// ── overview ──────────────────────────────────────────────────────────────────────────────────

/// The largest figure on the month-by-month chart, so every bar is drawn against the same scale.
int monthlyPeak(List<MonthlyFigures> months) {
  var peak = 0;
  for (final m in months) {
    if (m.incomeMinor > peak) peak = m.incomeMinor;
    if (m.expenseMinor > peak) peak = m.expenseMinor;
  }
  return peak;
}
