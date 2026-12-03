import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/features/accounting/accounting_files.dart';
import 'package:schoolsync/features/accounting/accounting_models.dart';
import 'package:schoolsync/features/accounting/accounting_period.dart';
import 'package:schoolsync/features/accounting/accounting_repository.dart';

import 'support/accounting_fixtures.dart';
import 'support/fake_api.dart';

/// Saves nothing: records what would be downloaded.
class _Files extends AccountingFiles {
  _Files(super.api);
  final saved = <({String path, Map<String, dynamic>? query, String name})>[];

  @override
  Future<String> save(String apiPath, {Map<String, dynamic>? query, required String fileName}) async {
    saved.add((path: apiPath, query: query, name: fileName));
    return '/tmp/accounting/$fileName';
  }
}

void main() {
  group('parsing', () {
    test('the overview: positions, the result of the year, the books check, unposted records, months and top expenses', () {
      final o = AccountingOverview.fromJson(overviewJson());
      expect(o.setupDone, isTrue);
      expect(o.asOn, DateTime(2026, 11, 23));
      expect(o.fiscalYear!.name, '2026-27');
      expect(o.fiscalYear!.closed, isFalse);
      expect(o.cashMinor, 350000);
      expect(o.bankMinor, 500000);
      expect(o.cashAndBankMinor, 850000);
      expect(o.receivablesMinor, 1000000);
      expect(o.payablesMinor, 200000);
      expect((o.incomeMinor, o.expenseMinor, o.surplusMinor), (3000000, 1350000, 1650000));
      expect(o.balanced, isTrue);
      expect(o.unposted, 2);
      expect(o.receivable.ok, isTrue);
      expect(o.monthly.map((m) => m.month), [DateTime(2026, 10), DateTime(2026, 11)]);
      expect(o.monthly.last.cashMinor, 850000);
      expect(o.topExpenses.first.name, 'Salaries and wages');
      expect(o.sync.backfill, 'done');
      expect(o.sync.importing, isFalse);
      expect(AccountingOverview.fromJson(overviewJson(backfill: 'running')).sync.importing, isTrue);
    });

    test('an empty or odd payload never throws', () {
      final o = AccountingOverview.fromJson({});
      expect(o.setupDone, isFalse);
      expect(o.fiscalYear, isNull);
      expect(o.balanced, isTrue, reason: 'no verdict is not a failed verdict');
      expect(o.monthly, isEmpty);
      expect(TrialBalance.fromJson({}).rows, isEmpty);
      expect(LedgerPage.fromJson({}).account.id, '');
      expect(CashBook.fromJson({'days': 'nope'}).days, isEmpty);
      expect(VoucherDetail.fromJson({}).lines, isEmpty);
      expect(AccountRootType.parse('from-the-future'), AccountRootType.asset);
      expect(accountTypeLabel('from-the-future'), 'from-the-future');
      expect(voucherTypeLabel(null), 'Voucher');
      expect(voucherTypeLabel('fee_receipt'), 'Fee receipt / refund');
    });

    test('the status of a school that is not set up, and of one that is', () {
      final off = AccountingStatus.fromJson({'setupDone': false, 'startDate': null, 'booksClosedThrough': null, 'requireApproval': false, 'accounts': 0, 'sync': syncJson(backfill: 'none')});
      expect(off.setupDone, isFalse);
      expect(off.startDate, isNull);
      final on = AccountingStatus.fromJson({'setupDone': true, 'startDate': '2026-04-01', 'booksClosedThrough': '2026-03-31', 'requireApproval': true, 'accounts': 54, 'sync': syncJson(unposted: 3)});
      expect(on.startDate, DateTime(2026, 4, 1));
      expect(on.booksClosedThrough, DateTime(2026, 3, 31));
      expect(on.accounts, 54);
      expect(on.sync.unposted, 3);
    });

    test('financial years, open and closed', () {
      final years = FiscalYear.list(fiscalYearsJson);
      expect(years.map((y) => y.name), ['2026-27', '2025-26']);
      expect(years.map((y) => y.closed), [false, true]);
      expect(years.first.startDate, DateTime(2026, 4, 1));
      expect(years.first.endDate, DateTime(2027, 3, 31));
    });

    test('the trial balance: rows with a depth, signed balances and the totals', () {
      final tb = TrialBalance.fromJson(trialBalanceJson());
      expect(tb.fiscalYear, '2026-27');
      expect(tb.rows, hasLength(17));
      final cash = tb.rows.firstWhere((r) => r.code == '1110');
      expect(cash.level, 2);
      expect(cash.isGroup, isFalse);
      expect(cash.closingMinor, 350000, reason: 'a debit balance is positive');
      final salary = tb.rows.firstWhere((r) => r.code == '2110');
      expect(salary.closingMinor, -200000, reason: 'a credit balance is negative');
      expect(salary.rootType, AccountRootType.liability);
      expect(tb.rows.first.isGroup, isTrue);
      expect(tb.totals.periodDebitMinor, 7350000);
      expect(tb.balanced, isTrue);
    });

    test('profit and loss and the balance sheet, with and without a comparison', () {
      final plain = ProfitLoss.fromJson(profitLossJson());
      expect(plain.hasCompare, isFalse);
      expect(plain.section('income')!.totalMinor, 3000000);
      expect(plain.section('expense')!.rows.last.name, 'Utilities');
      expect(plain.section('expense')!.rows.last.compareMinor, isNull);
      expect(plain.surplusMinor, 1650000);
      final cmp = ProfitLoss.fromJson(profitLossJson(compare: true));
      expect(cmp.hasCompare, isTrue);
      expect(cmp.compareFrom, DateTime(2025, 4, 1));
      expect(cmp.section('income')!.compareTotalMinor, 1500000);
      expect(cmp.compareSurplusMinor, 825000);

      final bs = BalanceSheet.fromJson(balanceSheetJson(compare: true));
      expect(bs.sections.map((s) => s.key), ['asset', 'liability', 'equity']);
      expect(bs.assetsMinor, 1850000);
      expect(bs.liabilitiesAndEquityMinor, 1850000);
      expect(bs.compareAsOn, DateTime(2025, 11, 23));
      expect(bs.compareAssetsMinor, 925000);
      expect(bs.balanced, isTrue);
      final surplusLine = bs.section('equity')!.rows.single;
      expect(surplusLine.code, '');
      expect(surplusLine.hasLedger, isFalse, reason: 'the surplus line stands for no account');
      expect(bs.section('asset')!.rows.every((r) => r.hasLedger), isTrue);
    });

    test('the chart with balances (a group carries the total of what is inside it)', () {
      final chart = ChartOfAccounts.fromJson(chartJson());
      expect(chart.asOn, DateTime(2026, 11, 23));
      expect(chart.accounts, hasLength(9));
      final assets = chart.accounts.first;
      expect((assets.code, assets.isGroup, assets.balanceMinor), ('1000', true, 1850000));
      expect(chart.accounts.firstWhere((a) => a.code == '2110').balanceMinor, -200000);
      expect(chart.accounts.firstWhere((a) => a.code == '2190').isActive, isFalse);
      expect(Account.fromJson({'id': 'x', 'code': '9', 'name': 'n'}).balanceMinor, isNull, reason: 'no balances asked for');
    });

    test('a ledger page: the account, the period, opening and closing balance, running balances and the cursor', () {
      final p = LedgerPage.fromJson(ledgerJson());
      expect(p.account.name, 'Cash in hand');
      expect(p.account.accountType, 'cash');
      expect((p.openingMinor, p.periodDebitMinor, p.periodCreditMinor, p.closingMinor), (0, 500000, 150000, 350000));
      expect(p.rows.map((r) => r.voucherNo), ['PAY-2026-0001', 'PAY-2026-0002']);
      expect(p.rows.map((r) => r.balanceMinor), [300000, 500000]);
      expect(p.rows.first.partyName, 'Asha Menon');
      expect(p.rows.first.voucherId, 'v-1');
      expect(p.nextCursor, 'cursor-1');
      final last = LedgerPage.fromJson(ledgerJson(secondPage: true));
      expect(last.rows.single.creditMinor, 150000);
      expect(last.nextCursor, isNull);
    });

    test('the cash book and a voucher', () {
      final book = CashBook.fromJson(cashBookJson());
      expect(book.accounts.map((a) => a.isBank), [false, true]);
      expect((book.openingMinor, book.receiptsMinor, book.paymentsMinor, book.closingMinor), (0, 2000000, 1150000, 850000));
      expect(book.openingMinor + book.receiptsMinor - book.paymentsMinor, book.closingMinor);
      expect(book.days, hasLength(3));
      expect(book.days.last.closingMinor, 850000);

      final v = VoucherDetail.fromJson(voucherJson());
      expect(v.voucherNo, 'EXP-2026-0001');
      expect(v.status, 'posted');
      expect(v.isAuto, isTrue);
      expect(v.sourceLabel, 'School expense');
      expect(v.lines.map((l) => l.accountName), ['Utilities', 'Cash in hand']);
      expect((v.debitTotalMinor, v.creditTotalMinor), (150000, 150000));
    });
  });

  group('periods', () {
    test('this year sends nothing, a financial year its id, two dates both, and a route round trip keeps the period', () {
      const year = AccountingPeriod.thisYear();
      expect(year.query, isEmpty);
      expect(year.routeQuery, isEmpty);
      final fy = AccountingPeriod.fiscalYear(FiscalYear.list(fiscalYearsJson).first);
      expect(fy.query, {'fiscalYearId': 'fy-2026'});
      expect(fy.name, '2026-27');
      final custom = AccountingPeriod.custom(DateTime(2026, 11, 23), DateTime(2026, 4, 1));
      expect(custom.from, DateTime(2026, 4, 1), reason: 'the earlier day is the start whichever way round it was chosen');
      expect(custom.query, {'from': '2026-04-01', 'to': '2026-11-23'});

      expect(AccountingPeriod.fromRoute(fy.routeQuery), AccountingPeriod.fromRoute({'fy': 'fy-2026'}));
      expect(AccountingPeriod.fromRoute(fy.routeQuery).query, fy.query);
      expect(AccountingPeriod.fromRoute(custom.routeQuery), custom);
      expect(AccountingPeriod.fromRoute({}), year);
      expect(AccountingPeriod.fromRoute({'from': '2026-04-01'}), year, reason: 'half a range is no range');
      expect(AccountingPeriod.fromRoute({'from': 'x', 'to': 'y'}), year);
    });

    test('periods compare by value (they are provider family keys)', () {
      expect(AccountingPeriod.custom(DateTime(2026, 4, 1), DateTime(2026, 5, 1)), AccountingPeriod.custom(DateTime(2026, 4, 1, 9), DateTime(2026, 5, 1, 17)));
      expect(AccountingPeriod.custom(DateTime(2026, 4, 1), DateTime(2026, 5, 1)), isNot(AccountingPeriod.custom(DateTime(2026, 4, 1), DateTime(2026, 5, 2))));
      expect(const AccountingPeriod.thisYear().hashCode, const AccountingPeriod.thisYear().hashCode);
      expect(CompareMode.none.wire, isNull);
      expect(CompareMode.previous.wire, 'previous');
      expect(CompareMode.year.wire, 'year');
    });
  });

  group('repository wire format', () {
    late FakeApi api;
    late _Files files;
    late AccountingRepository repo;

    setUp(() {
      api = accountingApi();
      files = _Files(clientFor(api));
      repo = AccountingRepository(clientFor(api), files);
    });

    test('the overview, the status and the financial years', () async {
      expect((await repo.overview()).cashAndBankMinor, 850000);
      api.on('GET /accounting/status', {'setupDone': true, 'startDate': '2026-04-01', 'accounts': 54, 'sync': syncJson()});
      expect((await repo.status()).accounts, 54);
      expect((await repo.fiscalYears()).map((y) => y.id), ['fy-2026', 'fy-2025']);
      expect(api.requests.map((r) => r.path), ['/accounting/overview', '/accounting/status', '/accounting/fiscal-years']);
    });

    test('trial balance and profit and loss send the period, and the comparison only when asked', () async {
      await repo.trialBalance(const AccountingPeriod.thisYear());
      expect(api.find('GET', '/accounting/trial-balance')!.query, isEmpty);
      await repo.trialBalance(AccountingPeriod.custom(DateTime(2026, 4, 1), DateTime(2026, 6, 30)));
      expect(api.find('GET', '/accounting/trial-balance')!.query, {'from': '2026-04-01', 'to': '2026-06-30'});

      await repo.profitLoss(const AccountingPeriod.thisYear());
      expect(api.find('GET', '/accounting/profit-and-loss')!.query, isEmpty);
      final fy = AccountingPeriod.fiscalYear(FiscalYear.list(fiscalYearsJson).last);
      final pl = await repo.profitLoss(fy, compare: CompareMode.year);
      expect(api.find('GET', '/accounting/profit-and-loss')!.query, {'fiscalYearId': 'fy-2025', 'compare': 'year'});
      expect(pl.hasCompare, isTrue);
    });

    test('the balance sheet sends the date and the comparison', () async {
      await repo.balanceSheet();
      expect(api.find('GET', '/accounting/balance-sheet')!.query, isEmpty);
      await repo.balanceSheet(asOn: DateTime(2026, 3, 31), compare: CompareMode.previous);
      expect(api.find('GET', '/accounting/balance-sheet')!.query, {'asOn': '2026-03-31', 'compare': 'previous'});
    });

    test('the chart asks for balances; the ledger sends the account, the period, the page size and the cursor', () async {
      await repo.chart();
      expect(api.find('GET', '/accounting/accounts')!.query, {'balances': 1});
      final first = await repo.ledger('a-cash', AccountingPeriod.fiscalYear(FiscalYear.list(fiscalYearsJson).first));
      expect(api.find('GET', '/accounting/ledger')!.query, {'accountId': 'a-cash', 'fiscalYearId': 'fy-2026', 'limit': 50});
      expect(first.nextCursor, 'cursor-1');
      final second = await repo.ledger('a-cash', const AccountingPeriod.thisYear(), cursor: first.nextCursor, limit: 20);
      expect(api.find('GET', '/accounting/ledger')!.query, {'accountId': 'a-cash', 'limit': 20, 'cursor': 'cursor-1'});
      expect(second.nextCursor, isNull);
    });

    test('the cash book sends the kind only when it is not "all"; a voucher is read by id', () async {
      await repo.cashBook(const AccountingPeriod.thisYear());
      expect(api.find('GET', '/accounting/cash-book')!.query, isEmpty);
      final bank = await repo.cashBook(const AccountingPeriod.thisYear(), kind: 'bank');
      expect(api.find('GET', '/accounting/cash-book')!.query, {'kind': 'bank'});
      expect(bank.accounts.single.isBank, isTrue);
      expect((await repo.voucher('v-3')).lines, hasLength(2));
    });

    test('downloads carry the screen\'s own filters and the format, and are named for the statement and the day', () async {
      final path = await repo.downloadStatement(ExportStatement.profitLoss, ExportFormat.xlsx, filters: {'fiscalYearId': 'fy-2026', 'compare': 'year'}, today: DateTime(2026, 11, 23));
      expect(path, '/tmp/accounting/profit-and-loss-2026-11-23.xlsx');
      final s = files.saved.single;
      expect(s.path, '/accounting/export/profit-and-loss');
      expect(s.query, {'fiscalYearId': 'fy-2026', 'compare': 'year', 'format': 'xlsx'});
      await repo.downloadStatement(ExportStatement.ledger, ExportFormat.csv, filters: {'accountId': 'a-cash'}, today: DateTime(2026, 11, 23));
      expect(files.saved.last.path, '/accounting/export/ledger');
      expect(files.saved.last.name, 'ledger-2026-11-23.csv');
      expect({for (final e in ExportStatement.values) e.path}, {'trial-balance', 'profit-and-loss', 'balance-sheet', 'ledger', 'cash-book'});
      expect([for (final f in ExportFormat.values) f.mime], ['application/pdf', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'text/csv']);
    });

    test('a refusal from the server arrives as an AppException with its words', () async {
      api.on('GET /accounting/overview', {'title': 'Forbidden', 'detail': 'You may not see the books', 'code': 'FORBIDDEN', 'status': 403}, status: 403);
      await expectLater(repo.overview(), throwsA(isA<AppException>().having((e) => e.code, 'code', 'FORBIDDEN')));
    });
  });

  group('AccountingFiles', () {
    test('safe names keep letters, digits and dots, and an empty name gets a default', () {
      expect(AccountingFiles.safeName('trial-balance-2026-11-23.pdf'), 'trial-balance-2026-11-23.pdf');
      expect(AccountingFiles.safeName('../../etc/passwd'), 'etc-passwd');
      expect(AccountingFiles.safeName('...'), 'statement');
    });
  });
}
