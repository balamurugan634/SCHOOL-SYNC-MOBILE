import '../../data/json.dart';

/// Models of the accounting API (`packages/shared/src/accounting.ts`). Money is integer minor units (paise); a "balance" is signed:
/// debit minus credit (positive = debit side). Statement amounts (profit and loss, balance sheet) use the natural sign of the account:
/// income, liabilities and equity read credit minus debit; assets and expenses debit minus credit. Parsing never throws: a missing
/// field becomes 0, '' or null, an unknown word keeps its text.

/// A row of an account tree that is shown flat with its depth (statement rows, trial balance rows, the chart), so one piece of logic
/// can collapse and expand groups for all of them.
abstract interface class TreeRow {
  /// Unique within one list (the account id).
  String get treeId;

  /// 0 = a top-level account.
  int get level;
  bool get isGroup;
}

/// The five kinds an account is filed under, in the order of a balance sheet and a profit and loss.
enum AccountRootType {
  asset('Assets'),
  liability('Liabilities'),
  equity('Equity (reserves)'),
  income('Income'),
  expense('Expenses');

  const AccountRootType(this.label);
  final String label;

  /// Debit-normal roots: assets and expenses.
  bool get debitNormal => this == asset || this == expense;

  static AccountRootType parse(String? v) => AccountRootType.values.firstWhere((e) => e.name == v, orElse: () => AccountRootType.asset);
}

/// What a kind of account is, in a few words (the API sends the key; `cash` and `bank` are the ones the cash book is made of).
const accountTypeLabels = <String, String>{
  'cash': 'Cash',
  'bank': 'Bank',
  'receivable': 'Receivable',
  'payable': 'Payable',
  'fixed_asset': 'Fixed asset',
  'accumulated_depreciation': 'Accumulated depreciation',
  'stock': 'Stock',
  'tax': 'Tax / statutory',
  'income': 'Income',
  'expense': 'Expense',
  'equity': 'Equity',
  'other': 'Other',
};

String accountTypeLabel(String? type) => accountTypeLabels[type] ?? (type == null || type.isEmpty ? '' : type);

/// The kinds of voucher, as the books call them.
const voucherTypeLabels = <String, String>{
  'journal': 'Journal voucher',
  'payment': 'Payment voucher',
  'receipt': 'Receipt voucher',
  'contra': 'Contra (cash/bank transfer)',
  'fee': 'Fee invoice',
  'fee_receipt': 'Fee receipt / refund',
  'expense': 'School expense',
  'payroll': 'Payroll',
  'claim': 'Expense claim',
  'asset': 'Asset purchase',
  'depreciation': 'Depreciation',
  'opening': 'Opening balances',
  'closing': 'Year-end closing',
};

String voucherTypeLabel(String? type) => voucherTypeLabels[type] ?? (type == null || type.isEmpty ? 'Voucher' : type);

DateTime _day(Object? v) => jDay(v) ?? DateTime.now();

// ── status, financial years ───────────────────────────────────────────────────────────────────

/// How far the first import of the school's history and the automatic posting have got.
class SyncProgress {
  const SyncProgress({this.running = false, this.lastRunAt, this.lastError, this.backfill = 'none', this.unposted = 0});
  final bool running;
  final DateTime? lastRunAt;
  final String? lastError;

  /// `none` | `running` | `done`.
  final String backfill;

  /// Records the engine could not post (they need someone on the website).
  final int unposted;

  bool get importing => backfill == 'running';

  factory SyncProgress.fromJson(Object? v) {
    final j = jsonMap(v);
    return SyncProgress(running: jBool(j['running']), lastRunAt: jDate(j['lastRunAt']), lastError: jStr(j['lastError']), backfill: jStrOr(j['backfill'], 'none'), unposted: jInt(j['unposted']));
  }
}

/// `GET /accounting/status`.
class AccountingStatus {
  const AccountingStatus({this.setupDone = false, this.startDate, this.booksClosedThrough, this.requireApproval = false, this.accounts = 0, this.sync = const SyncProgress()});
  final bool setupDone;
  final DateTime? startDate;
  final DateTime? booksClosedThrough;
  final bool requireApproval;
  final int accounts;
  final SyncProgress sync;

  factory AccountingStatus.fromJson(Object? v) {
    final j = jsonMap(v);
    return AccountingStatus(
      setupDone: jBool(j['setupDone']),
      startDate: jDay(j['startDate']),
      booksClosedThrough: jDay(j['booksClosedThrough']),
      requireApproval: jBool(j['requireApproval']),
      accounts: jInt(j['accounts']),
      sync: SyncProgress.fromJson(j['sync']),
    );
  }
}

/// A financial year (1 April to 31 March by default), open or closed.
class FiscalYear {
  const FiscalYear({required this.id, required this.name, required this.startDate, required this.endDate, this.closed = false});
  final String id;

  /// `2026-27`.
  final String name;
  final DateTime startDate;
  final DateTime endDate;
  final bool closed;

  factory FiscalYear.fromJson(Json j) => FiscalYear(id: jStrOr(j['id']), name: jStrOr(j['name']), startDate: _day(j['startDate']), endDate: _day(j['endDate']), closed: j['status'] == 'closed');

  static List<FiscalYear> list(Object? body) => jsonList(jsonMap(body)['data']).map(FiscalYear.fromJson).toList(growable: false);
}

// ── overview ──────────────────────────────────────────────────────────────────────────────────

/// Fees receivable in the books against the fee module's own outstanding: the two should agree.
class ReceivableCheck {
  const ReceivableCheck({this.ledgerMinor = 0, this.feesModuleMinor = 0, this.differenceMinor = 0, this.ok = true});
  final int ledgerMinor;
  final int feesModuleMinor;
  final int differenceMinor;
  final bool ok;

  factory ReceivableCheck.fromJson(Object? v) {
    final j = jsonMap(v);
    return ReceivableCheck(
      ledgerMinor: jInt(j['ledgerMinor']),
      feesModuleMinor: jInt(j['feesModuleMinor']),
      differenceMinor: jInt(j['differenceMinor']),
      ok: j.containsKey('ok') ? jBool(j['ok']) : true,
    );
  }
}

class MonthlyFigures {
  const MonthlyFigures({required this.month, this.incomeMinor = 0, this.expenseMinor = 0, this.cashMinor = 0});

  /// The first of the month.
  final DateTime month;
  final int incomeMinor;
  final int expenseMinor;

  /// Cash and bank at the end of the month.
  final int cashMinor;

  factory MonthlyFigures.fromJson(Json j) => MonthlyFigures(month: _day(j['month']), incomeMinor: jInt(j['incomeMinor']), expenseMinor: jInt(j['expenseMinor']), cashMinor: jInt(j['cashMinor']));
}

class ExpenseHead {
  const ExpenseHead({required this.accountId, required this.name, this.amountMinor = 0});
  final String accountId;
  final String name;
  final int amountMinor;

  factory ExpenseHead.fromJson(Json j) => ExpenseHead(accountId: jStrOr(j['accountId']), name: jStrOr(j['name']), amountMinor: jInt(j['amountMinor']));
}

/// `GET /accounting/overview`: the home cards.
class AccountingOverview {
  const AccountingOverview({
    required this.asOn,
    this.setupDone = false,
    this.fiscalYear,
    this.cashMinor = 0,
    this.bankMinor = 0,
    this.receivablesMinor = 0,
    this.payablesMinor = 0,
    this.incomeMinor = 0,
    this.expenseMinor = 0,
    this.surplusMinor = 0,
    this.balanced = true,
    this.debitTotalMinor = 0,
    this.creditTotalMinor = 0,
    this.unposted = 0,
    this.receivable = const ReceivableCheck(),
    this.monthly = const [],
    this.topExpenses = const [],
    this.sync = const SyncProgress(),
  });

  final DateTime asOn;
  final bool setupDone;

  /// The financial year today falls in (null when none is set up).
  final FiscalYear? fiscalYear;
  final int cashMinor;
  final int bankMinor;

  /// Money owed to the school.
  final int receivablesMinor;

  /// Money the school owes.
  final int payablesMinor;

  /// This year's income and expense (closing entries left out) and the difference.
  final int incomeMinor;
  final int expenseMinor;
  final int surplusMinor;

  /// All debits equal all credits, over the whole books.
  final bool balanced;
  final int debitTotalMinor;
  final int creditTotalMinor;
  final int unposted;
  final ReceivableCheck receivable;
  final List<MonthlyFigures> monthly;
  final List<ExpenseHead> topExpenses;
  final SyncProgress sync;

  /// Cash in hand plus the bank accounts.
  int get cashAndBankMinor => cashMinor + bankMinor;

  factory AccountingOverview.fromJson(Json j) => AccountingOverview(
    asOn: _day(j['asOn']),
    setupDone: jBool(j['setupDone']),
    fiscalYear: j['fiscalYear'] is Map ? FiscalYear.fromJson(jsonMap(j['fiscalYear'])) : null,
    cashMinor: jInt(j['cashMinor']),
    bankMinor: jInt(j['bankMinor']),
    receivablesMinor: jInt(j['receivablesMinor']),
    payablesMinor: jInt(j['payablesMinor']),
    incomeMinor: jInt(j['incomeMinor']),
    expenseMinor: jInt(j['expenseMinor']),
    surplusMinor: jInt(j['surplusMinor']),
    balanced: j.containsKey('balanced') ? jBool(j['balanced']) : true,
    debitTotalMinor: jInt(j['debitTotalMinor']),
    creditTotalMinor: jInt(j['creditTotalMinor']),
    unposted: jInt(j['unposted']),
    receivable: ReceivableCheck.fromJson(j['receivable']),
    monthly: jsonList(j['monthly']).map(MonthlyFigures.fromJson).toList(growable: false),
    topExpenses: jsonList(j['topExpenses']).map(ExpenseHead.fromJson).toList(growable: false),
    sync: SyncProgress.fromJson(j['sync']),
  );
}

// ── trial balance ─────────────────────────────────────────────────────────────────────────────

class TrialBalanceRow implements TreeRow {
  const TrialBalanceRow({
    required this.accountId,
    required this.code,
    required this.name,
    this.parentId,
    this.level = 0,
    this.isGroup = false,
    this.rootType = AccountRootType.asset,
    this.openingDebitMinor = 0,
    this.openingCreditMinor = 0,
    this.periodDebitMinor = 0,
    this.periodCreditMinor = 0,
    this.closingDebitMinor = 0,
    this.closingCreditMinor = 0,
  });

  final String accountId;
  final String code;
  final String name;
  final String? parentId;
  @override
  final int level;
  @override
  final bool isGroup;
  final AccountRootType rootType;
  final int openingDebitMinor;
  final int openingCreditMinor;
  final int periodDebitMinor;
  final int periodCreditMinor;
  final int closingDebitMinor;
  final int closingCreditMinor;

  @override
  String get treeId => accountId;

  /// Opening balance, signed (debit minus credit).
  int get openingMinor => openingDebitMinor - openingCreditMinor;

  /// Closing balance, signed (debit minus credit).
  int get closingMinor => closingDebitMinor - closingCreditMinor;

  factory TrialBalanceRow.fromJson(Json j) => TrialBalanceRow(
    accountId: jStrOr(j['accountId']),
    code: jStrOr(j['code']),
    name: jStrOr(j['name']),
    parentId: jStr(j['parentId']),
    level: jInt(j['level']),
    isGroup: jBool(j['isGroup']),
    rootType: AccountRootType.parse(jStr(j['rootType'])),
    openingDebitMinor: jInt(j['openingDebitMinor']),
    openingCreditMinor: jInt(j['openingCreditMinor']),
    periodDebitMinor: jInt(j['periodDebitMinor']),
    periodCreditMinor: jInt(j['periodCreditMinor']),
    closingDebitMinor: jInt(j['closingDebitMinor']),
    closingCreditMinor: jInt(j['closingCreditMinor']),
  );
}

class TrialBalanceTotals {
  const TrialBalanceTotals({this.openingDebitMinor = 0, this.openingCreditMinor = 0, this.periodDebitMinor = 0, this.periodCreditMinor = 0, this.closingDebitMinor = 0, this.closingCreditMinor = 0});
  final int openingDebitMinor;
  final int openingCreditMinor;
  final int periodDebitMinor;
  final int periodCreditMinor;
  final int closingDebitMinor;
  final int closingCreditMinor;

  factory TrialBalanceTotals.fromJson(Object? v) {
    final j = jsonMap(v);
    return TrialBalanceTotals(
      openingDebitMinor: jInt(j['openingDebitMinor']),
      openingCreditMinor: jInt(j['openingCreditMinor']),
      periodDebitMinor: jInt(j['periodDebitMinor']),
      periodCreditMinor: jInt(j['periodCreditMinor']),
      closingDebitMinor: jInt(j['closingDebitMinor']),
      closingCreditMinor: jInt(j['closingCreditMinor']),
    );
  }
}

/// `GET /accounting/trial-balance`.
class TrialBalance {
  const TrialBalance({required this.from, required this.to, this.fiscalYear, this.rows = const [], this.totals = const TrialBalanceTotals(), this.balanced = true});
  final DateTime from;
  final DateTime to;

  /// `2026-27` (or `2025-26 – 2026-27` for a period over two years); null for dates in no known year.
  final String? fiscalYear;

  /// Every account that has a balance or movement, groups first with their subtotal, flat with a depth.
  final List<TrialBalanceRow> rows;
  final TrialBalanceTotals totals;

  /// The server's verdict: debit total equals credit total in every column.
  final bool balanced;

  factory TrialBalance.fromJson(Json j) => TrialBalance(
    from: _day(j['from']),
    to: _day(j['to']),
    fiscalYear: jStr(j['fiscalYear']),
    rows: jsonList(j['rows']).map(TrialBalanceRow.fromJson).toList(growable: false),
    totals: TrialBalanceTotals.fromJson(j['totals']),
    balanced: j.containsKey('balanced') ? jBool(j['balanced']) : true,
  );
}

// ── profit and loss, balance sheet ────────────────────────────────────────────────────────────

class StatementRow implements TreeRow {
  const StatementRow({required this.accountId, required this.code, required this.name, this.level = 0, this.isGroup = false, this.amountMinor = 0, this.compareMinor});
  final String accountId;

  /// Empty for the balance sheet's "surplus not yet moved to reserves" line.
  final String code;
  final String name;
  @override
  final int level;
  @override
  final bool isGroup;

  /// In the natural sign of the account (income, liabilities, equity: credit minus debit; assets and expenses: debit minus credit).
  final int amountMinor;

  /// The same account in the comparison period; null when no comparison was asked for.
  final int? compareMinor;

  @override
  String get treeId => accountId;

  /// A line that stands for no account (the surplus line of the balance sheet): it has no ledger to open.
  bool get hasLedger => code.isNotEmpty && accountId.replaceAll(RegExp('[0-]'), '').isNotEmpty;

  StatementRow withLevel(int level) => StatementRow(accountId: accountId, code: code, name: name, level: level, isGroup: isGroup, amountMinor: amountMinor, compareMinor: compareMinor);

  factory StatementRow.fromJson(Json j) => StatementRow(
    accountId: jStrOr(j['accountId']),
    code: jStrOr(j['code']),
    name: jStrOr(j['name']),
    level: jInt(j['level']),
    isGroup: jBool(j['isGroup']),
    amountMinor: jInt(j['amountMinor']),
    compareMinor: jIntN(j['compareMinor']),
  );
}

/// One block of a statement: Income, Expenses, Assets, Liabilities, Equity.
class StatementSection {
  const StatementSection({required this.key, required this.label, this.rows = const [], this.totalMinor = 0, this.compareTotalMinor});
  final String key;
  final String label;
  final List<StatementRow> rows;
  final int totalMinor;
  final int? compareTotalMinor;

  factory StatementSection.fromJson(Json j) => StatementSection(
    key: jStrOr(j['key']),
    label: jStrOr(j['label']),
    rows: jsonList(j['rows']).map(StatementRow.fromJson).toList(growable: false),
    totalMinor: jInt(j['totalMinor']),
    compareTotalMinor: jIntN(j['compareTotalMinor']),
  );
}

/// `GET /accounting/profit-and-loss`.
class ProfitLoss {
  const ProfitLoss({required this.from, required this.to, this.compareFrom, this.compareTo, this.fiscalYear, this.sections = const [], this.surplusMinor = 0, this.compareSurplusMinor});
  final DateTime from;
  final DateTime to;
  final DateTime? compareFrom;
  final DateTime? compareTo;
  final String? fiscalYear;

  /// Income, then Expenses.
  final List<StatementSection> sections;

  /// Income minus expenses (negative = a deficit).
  final int surplusMinor;
  final int? compareSurplusMinor;

  bool get hasCompare => compareFrom != null;

  StatementSection? section(String key) => sections.where((s) => s.key == key).firstOrNull;

  factory ProfitLoss.fromJson(Json j) => ProfitLoss(
    from: _day(j['from']),
    to: _day(j['to']),
    compareFrom: jDay(j['compareFrom']),
    compareTo: jDay(j['compareTo']),
    fiscalYear: jStr(j['fiscalYear']),
    sections: jsonList(j['sections']).map(StatementSection.fromJson).toList(growable: false),
    surplusMinor: jInt(j['surplusMinor']),
    compareSurplusMinor: jIntN(j['compareSurplusMinor']),
  );
}

/// `GET /accounting/balance-sheet`.
class BalanceSheet {
  const BalanceSheet({
    required this.asOn,
    this.compareAsOn,
    this.sections = const [],
    this.surplusMinor = 0,
    this.compareSurplusMinor,
    this.assetsMinor = 0,
    this.liabilitiesAndEquityMinor = 0,
    this.compareAssetsMinor,
    this.compareLiabilitiesAndEquityMinor,
    this.balanced = true,
  });
  final DateTime asOn;
  final DateTime? compareAsOn;

  /// Assets, Liabilities, Equity.
  final List<StatementSection> sections;

  /// The surplus of years not yet moved to reserves (it is part of equity).
  final int surplusMinor;
  final int? compareSurplusMinor;
  final int assetsMinor;
  final int liabilitiesAndEquityMinor;
  final int? compareAssetsMinor;
  final int? compareLiabilitiesAndEquityMinor;

  /// The server's verdict: assets equal liabilities plus equity (and the same for the comparison date).
  final bool balanced;

  bool get hasCompare => compareAsOn != null;

  StatementSection? section(String key) => sections.where((s) => s.key == key).firstOrNull;

  factory BalanceSheet.fromJson(Json j) => BalanceSheet(
    asOn: _day(j['asOn']),
    compareAsOn: jDay(j['compareAsOn']),
    sections: jsonList(j['sections']).map(StatementSection.fromJson).toList(growable: false),
    surplusMinor: jInt(j['surplusMinor']),
    compareSurplusMinor: jIntN(j['compareSurplusMinor']),
    assetsMinor: jInt(j['assetsMinor']),
    liabilitiesAndEquityMinor: jInt(j['liabilitiesAndEquityMinor']),
    compareAssetsMinor: jIntN(j['compareAssetsMinor']),
    compareLiabilitiesAndEquityMinor: jIntN(j['compareLiabilitiesAndEquityMinor']),
    balanced: j.containsKey('balanced') ? jBool(j['balanced']) : true,
  );
}

// ── chart of accounts ─────────────────────────────────────────────────────────────────────────

class Account {
  const Account({
    required this.id,
    required this.code,
    required this.name,
    this.parentId,
    this.rootType = AccountRootType.asset,
    this.accountType = 'other',
    this.isGroup = false,
    this.isActive = true,
    this.isSystem = false,
    this.description,
    this.balanceMinor,
    this.hasPostings,
  });
  final String id;
  final String code;
  final String name;
  final String? parentId;
  final AccountRootType rootType;
  final String accountType;
  final bool isGroup;
  final bool isActive;
  final bool isSystem;
  final String? description;

  /// Signed (debit minus credit) as on the asked date; a group carries the total of what is inside it. Null without `balances=1`.
  final int? balanceMinor;
  final bool? hasPostings;

  factory Account.fromJson(Json j) => Account(
    id: jStrOr(j['id']),
    code: jStrOr(j['code']),
    name: jStrOr(j['name']),
    parentId: jStr(j['parentId']),
    rootType: AccountRootType.parse(jStr(j['rootType'])),
    accountType: jStrOr(j['accountType'], 'other'),
    isGroup: jBool(j['isGroup']),
    isActive: j.containsKey('isActive') ? jBool(j['isActive']) : true,
    isSystem: jBool(j['isSystem']),
    description: jStr(j['description']),
    balanceMinor: jIntN(j['balanceMinor']),
    hasPostings: j['hasPostings'] is bool ? j['hasPostings'] as bool : null,
  );
}

/// An account placed in the tree: how deep it is.
class ChartRow implements TreeRow {
  const ChartRow(this.account, this.level);
  final Account account;
  @override
  final int level;

  @override
  String get treeId => account.id;
  @override
  bool get isGroup => account.isGroup;
}

/// `GET /accounting/accounts?balances=1`.
class ChartOfAccounts {
  const ChartOfAccounts({this.accounts = const [], this.asOn});
  final List<Account> accounts;
  final DateTime? asOn;

  factory ChartOfAccounts.fromJson(Json j) => ChartOfAccounts(accounts: jsonList(j['data']).map(Account.fromJson).toList(growable: false), asOn: jDay(j['asOn']));
}

// ── ledger ────────────────────────────────────────────────────────────────────────────────────

class LedgerAccount {
  const LedgerAccount({required this.id, required this.code, required this.name, this.rootType = AccountRootType.asset, this.accountType = 'other', this.isGroup = false});
  final String id;
  final String code;
  final String name;
  final AccountRootType rootType;
  final String accountType;
  final bool isGroup;

  factory LedgerAccount.fromJson(Object? v) {
    final j = jsonMap(v);
    return LedgerAccount(
      id: jStrOr(j['id']),
      code: jStrOr(j['code']),
      name: jStrOr(j['name']),
      rootType: AccountRootType.parse(jStr(j['rootType'])),
      accountType: jStrOr(j['accountType'], 'other'),
      isGroup: jBool(j['isGroup']),
    );
  }
}

class LedgerRow {
  const LedgerRow({
    required this.id,
    required this.date,
    required this.voucherId,
    required this.voucherNo,
    this.voucherType = 'journal',
    this.narration,
    this.partyName,
    this.debitMinor = 0,
    this.creditMinor = 0,
    this.balanceMinor = 0,
    this.sourceType,
    this.sourceId,
    this.isClosing = false,
  });
  final String id;
  final DateTime date;
  final String voucherId;
  final String voucherNo;
  final String voucherType;
  final String? narration;
  final String? partyName;
  final int debitMinor;
  final int creditMinor;

  /// The running balance after this line (debit minus credit).
  final int balanceMinor;
  final String? sourceType;
  final String? sourceId;

  /// A year-end closing entry (moves the year's surplus to reserves).
  final bool isClosing;

  factory LedgerRow.fromJson(Json j) => LedgerRow(
    id: jStrOr(j['id']),
    date: _day(j['date']),
    voucherId: jStrOr(j['voucherId']),
    voucherNo: jStrOr(j['voucherNo']),
    voucherType: jStrOr(j['voucherType'], 'journal'),
    narration: jStr(j['narration']),
    partyName: jStr(j['partyName']),
    debitMinor: jInt(j['debitMinor']),
    creditMinor: jInt(j['creditMinor']),
    balanceMinor: jInt(j['balanceMinor']),
    sourceType: jStr(j['sourceType']),
    sourceId: jStr(j['sourceId']),
    isClosing: jBool(j['isClosing']),
  );
}

/// One page of `GET /accounting/ledger`. Every page repeats the account, the period and the opening balance and totals of the whole period;
/// the rows carry a running balance that continues from the page before (the server keeps it in the cursor).
class LedgerPage {
  const LedgerPage({
    required this.account,
    required this.from,
    required this.to,
    this.openingMinor = 0,
    this.periodDebitMinor = 0,
    this.periodCreditMinor = 0,
    this.closingMinor = 0,
    this.rows = const [],
    this.nextCursor,
  });
  final LedgerAccount account;
  final DateTime from;
  final DateTime to;
  final int openingMinor;
  final int periodDebitMinor;
  final int periodCreditMinor;
  final int closingMinor;
  final List<LedgerRow> rows;
  final String? nextCursor;

  factory LedgerPage.fromJson(Json j) => LedgerPage(
    account: LedgerAccount.fromJson(j['account']),
    from: _day(j['from']),
    to: _day(j['to']),
    openingMinor: jInt(j['openingMinor']),
    periodDebitMinor: jInt(j['periodDebitMinor']),
    periodCreditMinor: jInt(j['periodCreditMinor']),
    closingMinor: jInt(j['closingMinor']),
    rows: jsonList(j['rows']).map(LedgerRow.fromJson).toList(growable: false),
    nextCursor: jStr(j['nextCursor']),
  );
}

// ── cash book ─────────────────────────────────────────────────────────────────────────────────

class CashAccount {
  const CashAccount({required this.id, required this.code, required this.name, this.accountType = 'cash', this.openingMinor = 0, this.closingMinor = 0});
  final String id;
  final String code;
  final String name;

  /// `cash` | `bank`.
  final String accountType;
  final int openingMinor;
  final int closingMinor;

  bool get isBank => accountType == 'bank';

  factory CashAccount.fromJson(Json j) => CashAccount(
    id: jStrOr(j['id']),
    code: jStrOr(j['code']),
    name: jStrOr(j['name']),
    accountType: jStrOr(j['accountType'], 'cash'),
    openingMinor: jInt(j['openingMinor']),
    closingMinor: jInt(j['closingMinor']),
  );
}

/// One day that had a posting.
class CashDay {
  const CashDay({required this.date, this.receiptsMinor = 0, this.paymentsMinor = 0, this.closingMinor = 0});
  final DateTime date;
  final int receiptsMinor;
  final int paymentsMinor;
  final int closingMinor;

  factory CashDay.fromJson(Json j) => CashDay(date: _day(j['date']), receiptsMinor: jInt(j['receiptsMinor']), paymentsMinor: jInt(j['paymentsMinor']), closingMinor: jInt(j['closingMinor']));
}

/// `GET /accounting/cash-book`.
class CashBook {
  const CashBook({required this.from, required this.to, this.accounts = const [], this.openingMinor = 0, this.closingMinor = 0, this.receiptsMinor = 0, this.paymentsMinor = 0, this.days = const []});
  final DateTime from;
  final DateTime to;
  final List<CashAccount> accounts;
  final int openingMinor;
  final int closingMinor;
  final int receiptsMinor;
  final int paymentsMinor;

  /// Oldest first.
  final List<CashDay> days;

  factory CashBook.fromJson(Json j) => CashBook(
    from: _day(j['from']),
    to: _day(j['to']),
    accounts: jsonList(j['accounts']).map(CashAccount.fromJson).toList(growable: false),
    openingMinor: jInt(j['openingMinor']),
    closingMinor: jInt(j['closingMinor']),
    receiptsMinor: jInt(j['receiptsMinor']),
    paymentsMinor: jInt(j['paymentsMinor']),
    days: jsonList(j['days']).map(CashDay.fromJson).toList(growable: false),
  );
}

// ── voucher ───────────────────────────────────────────────────────────────────────────────────

class VoucherLine {
  const VoucherLine({required this.lineNo, required this.accountId, required this.accountCode, required this.accountName, this.debitMinor = 0, this.creditMinor = 0, this.narration, this.partyName});
  final int lineNo;
  final String accountId;
  final String accountCode;
  final String accountName;
  final int debitMinor;
  final int creditMinor;
  final String? narration;
  final String? partyName;

  factory VoucherLine.fromJson(Json j) => VoucherLine(
    lineNo: jInt(j['lineNo']),
    accountId: jStrOr(j['accountId']),
    accountCode: jStrOr(j['accountCode']),
    accountName: jStrOr(j['accountName']),
    debitMinor: jInt(j['debitMinor']),
    creditMinor: jInt(j['creditMinor']),
    narration: jStr(j['narration']),
    partyName: jStr(j['partyName']),
  );
}

/// `GET /accounting/vouchers/:id`: one entry of the books with its lines and where it came from.
class VoucherDetail {
  const VoucherDetail({
    required this.id,
    this.voucherNo,
    this.voucherType = 'journal',
    required this.postingDate,
    this.narration = '',
    this.reference,
    this.totalMinor = 0,
    this.status = 'posted',
    this.isAuto = false,
    this.sourceLabel,
    this.createdByName,
    this.postedAt,
    this.lines = const [],
    this.reversedByVoucherNo,
    this.reversalOfVoucherNo,
    this.cancelReason,
  });
  final String id;
  final String? voucherNo;
  final String voucherType;
  final DateTime postingDate;
  final String narration;
  final String? reference;
  final int totalMinor;

  /// `draft` | `posted` | `cancelled`.
  final String status;

  /// Made by the posting engine from a fee, payment, payroll run or claim (not typed in).
  final bool isAuto;

  /// The record it came from, in words ("Fee invoice").
  final String? sourceLabel;
  final String? createdByName;
  final DateTime? postedAt;
  final List<VoucherLine> lines;
  final String? reversedByVoucherNo;
  final String? reversalOfVoucherNo;
  final String? cancelReason;

  int get debitTotalMinor => lines.fold(0, (a, l) => a + l.debitMinor);
  int get creditTotalMinor => lines.fold(0, (a, l) => a + l.creditMinor);

  factory VoucherDetail.fromJson(Json j) => VoucherDetail(
    id: jStrOr(j['id']),
    voucherNo: jStr(j['voucherNo']),
    voucherType: jStrOr(j['voucherType'], 'journal'),
    postingDate: _day(j['postingDate']),
    narration: jStrOr(j['narration']),
    reference: jStr(j['reference']),
    totalMinor: jInt(j['totalMinor']),
    status: jStrOr(j['status'], 'posted'),
    isAuto: jBool(j['isAuto']),
    sourceLabel: jStr(j['sourceLabel']),
    createdByName: jStr(j['createdByName']),
    postedAt: jDate(j['postedAt']),
    lines: jsonList(j['lines']).map(VoucherLine.fromJson).toList(growable: false),
    reversedByVoucherNo: jStr(j['reversedByVoucherNo']),
    reversalOfVoucherNo: jStr(j['reversalOfVoucherNo']),
    cancelReason: jStr(j['cancelReason']),
  );
}
