import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../data/json.dart';
import 'accounting_files.dart';
import 'accounting_models.dart';
import 'accounting_period.dart';

/// The statements that can be downloaded (`GET /accounting/export/:statement`).
enum ExportStatement {
  trialBalance('trial-balance', 'Trial balance'),
  profitLoss('profit-and-loss', 'Profit and loss'),
  balanceSheet('balance-sheet', 'Balance sheet'),
  ledger('ledger', 'Ledger'),
  cashBook('cash-book', 'Cash and bank book');

  const ExportStatement(this.path, this.title);

  /// The `:statement` of the route.
  final String path;
  final String title;
}

/// The formats a statement can be downloaded in.
enum ExportFormat {
  pdf('pdf', 'PDF', 'application/pdf'),
  xlsx('xlsx', 'Excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
  csv('csv', 'CSV', 'text/csv');

  const ExportFormat(this.wire, this.label, this.mime);
  final String wire;
  final String label;
  final String mime;
}

/// Accounting for the people who read the books (accountant, principal, administrator): the statements of a school, view only.
/// Every route needs `ledger:view` at school scope (downloads `ledger:export`). Money is minor units; a balance is signed, debit minus credit.
class AccountingRepository {
  AccountingRepository(this._api, this._files);
  final ApiClient _api;
  final AccountingFiles _files;

  /// Is the accounting set up, and how far the import of the history has got.
  Future<AccountingStatus> status() async => AccountingStatus.fromJson(await _api.get('/accounting/status'));

  /// The home cards: cash and bank, receivables, payables, this year's surplus, the books-balanced check, unposted records.
  Future<AccountingOverview> overview() async => AccountingOverview.fromJson(jsonMap(await _api.get('/accounting/overview')));

  /// The financial years, for the period picker.
  Future<List<FiscalYear>> fiscalYears() async => FiscalYear.list(await _api.get('/accounting/fiscal-years'));

  Future<TrialBalance> trialBalance(AccountingPeriod period) async => TrialBalance.fromJson(jsonMap(await _api.get('/accounting/trial-balance', query: period.query)));

  Future<ProfitLoss> profitLoss(AccountingPeriod period, {CompareMode compare = CompareMode.none}) async =>
      ProfitLoss.fromJson(jsonMap(await _api.get('/accounting/profit-and-loss', query: {...period.query, 'compare': ?compare.wire})));

  /// The balance sheet as on [asOn] (null = today). A comparison is the same date a year earlier (`year`) or the end of the previous year (`previous`).
  Future<BalanceSheet> balanceSheet({DateTime? asOn, CompareMode compare = CompareMode.none}) async =>
      BalanceSheet.fromJson(jsonMap(await _api.get('/accounting/balance-sheet', query: {'asOn': ?(asOn == null ? null : isoDay(asOn)), 'compare': ?compare.wire})));

  /// The chart of accounts with the balance of each account as on [asOn] (null = today); a group carries the total of what is inside it.
  Future<ChartOfAccounts> chart({DateTime? asOn}) async =>
      ChartOfAccounts.fromJson(jsonMap(await _api.get('/accounting/accounts', query: {'balances': 1, 'asOn': ?(asOn == null ? null : isoDay(asOn))})));

  /// A page of the statement of one account. The first page has no [cursor]; pass the previous page's `nextCursor` for the next one, with
  /// the same account and period.
  Future<LedgerPage> ledger(String accountId, AccountingPeriod period, {String? cursor, int limit = 50}) async =>
      LedgerPage.fromJson(jsonMap(await _api.get('/accounting/ledger', query: {'accountId': accountId, ...period.query, 'limit': limit, 'cursor': ?cursor})));

  /// The cash and bank accounts of a period with their daily receipts and payments. [kind] is `all`, `cash` or `bank`.
  Future<CashBook> cashBook(AccountingPeriod period, {String kind = 'all'}) async =>
      CashBook.fromJson(jsonMap(await _api.get('/accounting/cash-book', query: {...period.query, if (kind != 'all') 'kind': kind})));

  /// One voucher with its lines and the record it came from.
  Future<VoucherDetail> voucher(String id) async => VoucherDetail.fromJson(jsonMap(await _api.get('/accounting/vouchers/$id')));

  // ── downloads (permission ledger:export) ──

  /// Downloads a statement with the same filters as the screen ([filters] are the query parameters: the period, `compare`, `asOn`,
  /// `accountId` ...). Returns the local path.
  Future<String> downloadStatement(ExportStatement statement, ExportFormat format, {Map<String, dynamic> filters = const {}, required DateTime today}) =>
      _files.save('/accounting/export/${statement.path}', query: {...filters, 'format': format.wire}, fileName: '${statement.path}-${isoDay(today)}.${format.wire}');
}

final accountingRepositoryProvider = Provider<AccountingRepository>((ref) => AccountingRepository(ref.watch(apiClientProvider), ref.watch(accountingFilesProvider)));
