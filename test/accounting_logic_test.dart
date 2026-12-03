import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/accounting/accounting_logic.dart';
import 'package:schoolsync/features/accounting/accounting_models.dart';
import 'package:schoolsync/features/accounting/accounting_period.dart';

import 'support/accounting_fixtures.dart';

Me _me(Map<String, String> permissions) => Me.fromJson({
  'id': 'u1',
  'userType': 'staff',
  'displayName': 'Test',
  'username': 'test',
  'experience': 'management',
  'roles': ['accountant'],
  'permissions': permissions,
  'profile': {'staffId': 's1'},
});

class _Row implements TreeRow {
  const _Row(this.treeId, this.level, [this.isGroup = false]);
  @override
  final String treeId;
  @override
  final int level;
  @override
  final bool isGroup;
}

/// a (group)
///   b (group)
///     c
///     d (group)
///       e
///   f
/// g
/// h (group, empty)
const _tree = [_Row('a', 0, true), _Row('b', 1, true), _Row('c', 2), _Row('d', 2, true), _Row('e', 3), _Row('f', 1), _Row('g', 0), _Row('h', 0, true)];

List<String> _ids(List<TreeRow> rows) => [for (final r in rows) r.treeId];

void main() {
  group('who may see and download', () {
    test('ledger:view at school scope opens the books; export needs ledger:export as well', () {
      expect(AccountingAccess.of(_me({'ledger:view': 'school'})).view, isTrue);
      expect(AccountingAccess.of(_me({'ledger:view': 'school'})).export, isFalse);
      final both = AccountingAccess.of(_me({'ledger:view': 'school', 'ledger:export': 'school'}));
      expect((both.view, both.export), (true, true));
    });

    test('nothing without the permission, at a narrower scope, or without a person', () {
      expect(AccountingAccess.of(_me({'payroll:view': 'school'})).view, isFalse);
      expect(AccountingAccess.of(_me({'ledger:view': 'own'})).view, isFalse, reason: 'the books are school scope only');
      expect(AccountingAccess.of(_me({'ledger:export': 'school'})).export, isFalse, reason: 'export without view shows nothing to export');
      expect(AccountingAccess.of(null).view, isFalse);
      expect(AccountingAccess.none.export, isFalse);
    });
  });

  group('signs and figures', () {
    test('a signed balance reads debit or credit; zero has no side', () {
      expect(balanceText(350000), '₹3,500 Dr');
      expect(balanceText(-200000), '₹2,000 Cr');
      expect(balanceText(0), '₹0');
      expect(balanceParts(-12345), (amount: '₹123.45', side: 'Cr'));
      expect(balanceText(12345600, currency: 'INR'), '₹1,23,456 Dr');
    });

    test('a trial balance column is a dash when it is zero', () {
      expect(columnText(0), '-');
      expect(columnText(150000), '₹1,500');
    });

    test('surplus and deficit', () {
      expect(surplusLabel(1650000), 'Surplus');
      expect(surplusLabel(-1), 'Deficit');
      expect(surplusLabel(0), 'Break-even');
    });

    test('a change against the comparison: sign, size and percentage, and no percentage of nothing', () {
      expect(changeText(1500000, 1000000), '+₹5,000 (50%)');
      expect(changeText(750000, 1000000), '-₹2,500 (25%)');
      expect(changeText(1000000, 1000000), 'No change');
      expect(changeText(500000, 0), '+₹5,000');
      expect(changeText(-500000, -1000000), '+₹5,000 (50%)', reason: 'the percentage is of the size of what it was');
    });
  });

  group('periods in words', () {
    test('this year says so, a financial year is named, dates are spelled out', () {
      expect(periodTitle(const AccountingPeriod.thisYear()), 'This financial year so far');
      expect(periodTitle(const AccountingPeriod.thisYear(), fiscalYear: '2026-27'), 'FY 2026-27 so far');
      final fy = AccountingPeriod.fiscalYear(FiscalYear.list(fiscalYearsJson).last);
      expect(periodTitle(fy), 'FY 2025-26');
      expect(periodTitle(AccountingPeriod.fromRoute({'fy': 'x'}), fiscalYear: '2024-25'), 'FY 2024-25', reason: 'a year opened from a route is named by the answer');
      expect(periodTitle(AccountingPeriod.custom(DateTime(2026, 4, 1), DateTime(2026, 6, 30))), '1 Apr 2026 to 30 Jun 2026');
      expect(fiscalYearLabel('2025-26 – 2026-27'), '2025-26 – 2026-27', reason: 'a name that is not one plain year stays as it is');
      expect(fiscalYearLabel('2026'), 'FY 2026');
    });

    test('the dates under the title come from the answer, or from the choice while the answer is on its way', () {
      expect(periodSubtitle(const AccountingPeriod.thisYear()), isNull);
      expect(periodSubtitle(const AccountingPeriod.thisYear(), from: DateTime(2026, 4, 1), to: DateTime(2026, 11, 23)), '1 Apr 2026 to 23 Nov 2026');
      final fy = AccountingPeriod.fiscalYear(FiscalYear.list(fiscalYearsJson).first);
      expect(periodSubtitle(fy), '1 Apr 2026 to 31 Mar 2027');
      expect(periodSubtitle(AccountingPeriod.custom(DateTime(2026, 4, 1), DateTime(2026, 6, 30))), isNull, reason: 'the title already is the dates');
    });

    test('financial years newest first, and the date of a balance sheet cut at a year', () {
      final years = FiscalYear.list(fiscalYearsJson).reversed.toList();
      expect(newestFirst(years).map((y) => y.name), ['2026-27', '2025-26']);
      final today = DateTime(2026, 11, 23, 15, 30);
      expect(balanceSheetDateFor(years.last, today), DateTime(2026, 11, 23), reason: 'a year still running is cut today');
      expect(balanceSheetDateFor(years.first, today), DateTime(2026, 3, 31), reason: 'a finished year is cut at its last day');
    });
  });

  group('collapsing groups', () {
    test('nothing folded shows everything', () {
      expect(_ids(visibleRows(_tree, {})), ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']);
    });

    test('a folded group stays and hides everything below it, and nothing after it', () {
      expect(_ids(visibleRows(_tree, {'a'})), ['a', 'g', 'h']);
      expect(_ids(visibleRows(_tree, {'b'})), ['a', 'b', 'f', 'g', 'h']);
      expect(_ids(visibleRows(_tree, {'d'})), ['a', 'b', 'c', 'd', 'f', 'g', 'h']);
      expect(_ids(visibleRows(_tree, {'b', 'd'})), ['a', 'b', 'f', 'g', 'h']);
      expect(_ids(visibleRows(_tree, {'h'})), ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']);
      expect(_ids(visibleRows(_tree, {'c', 'g'})), ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'], reason: 'only a group can be folded');
    });

    test('folding the outer group hides an inner group that is also folded', () {
      expect(_ids(visibleRows(_tree, {'a', 'd'})), ['a', 'g', 'h']);
    });

    test('where a list starts: top-level groups open, deeper groups folded', () {
      expect(defaultCollapsed(_tree), {'b', 'd'});
      expect(defaultCollapsed(_tree, fromLevel: 2), {'d'});
      expect(defaultCollapsed(_tree, fromLevel: 0), {'a', 'b', 'd', 'h'});
      expect(_ids(visibleRows(_tree, defaultCollapsed(_tree))), ['a', 'b', 'f', 'g', 'h']);
      expect(groupIds(_tree), {'a', 'b', 'd', 'h'});
    });

    test('toggling opens a folded group and folds an open one, without changing the set it was given', () {
      const start = <String>{'b'};
      expect(toggled(start, 'b'), isEmpty);
      expect(toggled(start, 'd'), {'b', 'd'});
      expect(start, {'b'});
    });

    test('how many accounts a folded group hides (the groups in between are not counted)', () {
      expect(hiddenUnder(_tree, 'a'), 3, reason: 'c, e and f; b and d are groups');
      expect(hiddenUnder(_tree, 'b'), 2);
      expect(hiddenUnder(_tree, 'd'), 1);
      expect(hiddenUnder(_tree, 'h'), 0);
      expect(hiddenUnder(_tree, 'nope'), 0);
    });
  });

  group('the chart as a tree', () {
    test('roots and their accounts in code order, each a level deeper than its parent', () {
      final tree = buildChart(ChartOfAccounts.fromJson(chartJson()).accounts.reversed.toList());
      expect(tree.map((r) => '${r.level}:${r.account.code}'), ['0:1000', '1:1100', '2:1110', '2:1120', '3:1121', '2:1140', '0:2000', '1:2110', '1:2190']);
      expect(tree.where((r) => r.isGroup).map((r) => r.account.code), ['1000', '1100', '1120', '2000']);
    });

    test('an account whose parent is missing becomes a root, and a parent loop cannot hang it', () {
      const orphan = Account(id: 'o', code: '9100', name: 'Orphan', parentId: 'gone');
      const a = Account(id: 'a', code: '9200', name: 'A', parentId: 'b', isGroup: true);
      const b = Account(id: 'b', code: '9300', name: 'B', parentId: 'a', isGroup: true);
      const self = Account(id: 's', code: '9400', name: 'Self', parentId: 's');
      final tree = buildChart([orphan, a, b, self]);
      expect(tree.map((r) => r.account.id), ['o', 's'], reason: 'the loop a <-> b has no root and is left out rather than looping');
      expect(tree.every((r) => r.level == 0), isTrue);
      expect(buildChart(const []), isEmpty);
    });
  });

  group('statement rows as drawn', () {
    test('the wrapper group that is the section itself is dropped and its children move up', () {
      final income = ProfitLoss.fromJson(profitLossJson()).section('income')!;
      expect(income.rows.map((r) => r.level), [0, 1, 2, 2]);
      final shown = displayRows(income);
      expect(shown.map((r) => r.name), ['Fee income', 'Tuition fees', 'Transport fees']);
      expect(shown.map((r) => r.level), [0, 1, 1]);
      expect(shown.first.amountMinor, income.totalMinor, reason: 'amounts are untouched');
    });

    test('a section with other top-level lines is left whole (equity with the surplus line)', () {
      const group = StatementRow(accountId: 'g', code: '3000', name: 'Equity', isGroup: true, amountMinor: 500);
      const child = StatementRow(accountId: 'c', code: '3100', name: 'Reserves', level: 1, amountMinor: 500);
      const surplus = StatementRow(accountId: 's', code: '', name: 'Surplus', amountMinor: 100);
      const section = StatementSection(key: 'equity', label: 'Equity', rows: [group, child, surplus], totalMinor: 600);
      expect(displayRows(section).map((r) => r.name), ['Equity', 'Reserves', 'Surplus']);
      expect(displayRows(const StatementSection(key: 'x', label: 'X')), isEmpty);
    });

    test('on the balance sheet the main heads start open and the groups inside them folded', () {
      final assets = BalanceSheet.fromJson(balanceSheetJson()).section('asset')!;
      final shown = displayRows(assets);
      expect(shown.map((r) => r.name), ['Current assets', 'Cash in hand', 'Bank accounts', 'Bank - main account', 'Fees receivable']);
      final folded = defaultCollapsed(shown);
      expect(folded, {'a-banks'});
      expect(visibleRows(shown, folded).map((r) => r.name), ['Current assets', 'Cash in hand', 'Bank accounts', 'Fees receivable']);
    });
  });

  group('do the books balance', () {
    test('a trial balance agrees when every column matches', () {
      final ok = trialBalanceCheck(TrialBalance.fromJson(trialBalanceJson()));
      expect(ok.ok, isTrue);
      expect(ok.differenceMinor, 0);
    });

    test('a column that does not match fails with the size of the gap', () {
      final bad = trialBalanceCheck(TrialBalance.fromJson(trialBalanceJson(balanced: false)));
      expect(bad.ok, isFalse);
      expect(bad.differenceMinor, 100);
    });

    test('the phone also believes the server when it says no, even if the totals add up', () {
      final j = trialBalanceJson()..['balanced'] = false;
      final check = trialBalanceCheck(TrialBalance.fromJson(j));
      expect(check.ok, isFalse);
      expect(check.differenceMinor, 0);
    });

    test('the balance sheet agrees when assets equal liabilities plus equity, on both dates', () {
      expect(balanceSheetCheck(BalanceSheet.fromJson(balanceSheetJson())).ok, isTrue);
      expect(balanceSheetCheck(BalanceSheet.fromJson(balanceSheetJson(compare: true))).ok, isTrue);
      final bad = balanceSheetCheck(BalanceSheet.fromJson(balanceSheetJson(balanced: false)));
      expect((bad.ok, bad.differenceMinor), (false, 10000));
      final j = balanceSheetJson(compare: true)..['compareLiabilitiesAndEquityMinor'] = 900000;
      final onlyThen = balanceSheetCheck(BalanceSheet.fromJson(j));
      expect((onlyThen.ok, onlyThen.differenceMinor), (false, 25000), reason: 'a gap on the comparison date counts too');
    });

    test('the whole books: every debit equals every credit', () {
      expect(overviewCheck(AccountingOverview.fromJson(overviewJson())).ok, isTrue);
      final bad = overviewCheck(AccountingOverview.fromJson(overviewJson(balanced: false)));
      expect((bad.ok, bad.differenceMinor), (false, 1000));
    });

    test('the accounting equation holds in the fixtures: assets = liabilities + equity, and the surplus is the difference of income and expenses', () {
      final bs = BalanceSheet.fromJson(balanceSheetJson());
      expect(bs.section('asset')!.totalMinor, bs.section('liability')!.totalMinor + bs.section('equity')!.totalMinor);
      final pl = ProfitLoss.fromJson(profitLossJson());
      expect(pl.section('income')!.totalMinor - pl.section('expense')!.totalMinor, pl.surplusMinor);
      expect(pl.surplusMinor, bs.surplusMinor);
    });
  });

  group('cash book and overview helpers', () {
    test('days newest first, without changing the book', () {
      final book = CashBook.fromJson(cashBookJson());
      expect(daysNewestFirst(book).map((d) => d.date.day), [10, 5, 2]);
      expect(book.days.map((d) => d.date.day), [2, 5, 10]);
      expect(cashKindLabel('bank'), 'Bank');
      expect(cashKindLabel('all'), 'All');
      expect(cashBookKinds, ['all', 'cash', 'bank']);
    });

    test('the month chart is drawn against its largest figure', () {
      expect(monthlyPeak(AccountingOverview.fromJson(overviewJson()).monthly), 1900000);
      expect(monthlyPeak(const []), 0);
    });
  });
}
