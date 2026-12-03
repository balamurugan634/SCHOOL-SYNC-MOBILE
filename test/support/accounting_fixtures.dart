import 'package:schoolsync/data/json.dart';

import 'fake_api.dart';

/// Small accounting payloads in the shapes of `packages/shared/src/accounting.ts`, from one set of vouchers that balances:
///
///  1. fee invoices      Dr Fees receivable 30,000     Cr Tuition 25,000, Cr Transport 5,000
///  2. fee receipts      Dr Cash 5,000, Dr Bank 15,000 Cr Fees receivable 20,000
///  3. salaries due      Dr Salaries 12,000            Cr Salary payable 12,000
///  4. salaries paid     Dr Salary payable 10,000      Cr Bank 10,000
///  5. electricity bill  Dr Utilities 1,500            Cr Cash 1,500
///
/// Money in paise. Closing balances: cash 3,500, bank 5,000, fees receivable 10,000 (assets 18,500), salary payable 2,000 (liabilities),
/// income 30,000, expenses 13,500, surplus 16,500 = equity, so assets (18,500) = liabilities (2,000) + equity (16,500).

const fiscalYearsJson = {
  'data': [
    {'id': 'fy-2026', 'name': '2026-27', 'startDate': '2026-04-01', 'endDate': '2027-03-31', 'status': 'open', 'closedAt': null, 'closingVoucherNo': null, 'canClose': false, 'canReopen': false},
    {
      'id': 'fy-2025',
      'name': '2025-26',
      'startDate': '2025-04-01',
      'endDate': '2026-03-31',
      'status': 'closed',
      'closedAt': '2026-04-10T05:00:00.000Z',
      'closingVoucherNo': 'CLS-2025-0001',
      'canClose': false,
      'canReopen': true,
    },
  ],
};

Json syncJson({String backfill = 'done', int unposted = 0, bool running = false}) => {
  'running': running,
  'lastRunAt': '2026-11-23T04:00:00.000Z',
  'lastError': null,
  'backfill': backfill,
  'sources': <Object>[],
  'unposted': unposted,
};

Json overviewJson({bool setupDone = true, bool balanced = true, int unposted = 2, bool receivableOk = true, String backfill = 'done'}) => {
  'asOn': '2026-11-23',
  'setupDone': setupDone,
  'fiscalYear': {'id': 'fy-2026', 'name': '2026-27', 'startDate': '2026-04-01', 'endDate': '2027-03-31', 'status': 'open'},
  'cashMinor': 350000,
  'bankMinor': 500000,
  'receivablesMinor': 1000000,
  'payablesMinor': 200000,
  'incomeMinor': 3000000,
  'expenseMinor': 1350000,
  'surplusMinor': 1650000,
  'balanced': balanced,
  'debitTotalMinor': 7350000,
  'creditTotalMinor': balanced ? 7350000 : 7349000,
  'unposted': unposted,
  'receivable': {'ledgerMinor': 1000000, 'feesModuleMinor': receivableOk ? 1000000 : 1200000, 'differenceMinor': receivableOk ? 0 : -200000, 'ok': receivableOk},
  'monthly': [
    {'month': '2026-10-01', 'incomeMinor': 1100000, 'expenseMinor': 400000, 'cashMinor': 300000},
    {'month': '2026-11-01', 'incomeMinor': 1900000, 'expenseMinor': 950000, 'cashMinor': 850000},
  ],
  'topExpenses': [
    {'accountId': 'a-salaries', 'name': 'Salaries and wages', 'amountMinor': 1200000},
    {'accountId': 'a-utilities', 'name': 'Utilities', 'amountMinor': 150000},
  ],
  'mix': {'assetsMinor': 1850000, 'liabilitiesMinor': 200000, 'equityMinor': 1650000},
  'sync': syncJson(backfill: backfill, unposted: unposted),
};

Json _tbRow(String id, String code, String name, int level, {bool group = false, String root = 'asset', int od = 0, int oc = 0, int pd = 0, int pc = 0, int cd = 0, int cc = 0}) => {
  'accountId': id,
  'code': code,
  'name': name,
  'parentId': null,
  'level': level,
  'isGroup': group,
  'rootType': root,
  'openingDebitMinor': od,
  'openingCreditMinor': oc,
  'periodDebitMinor': pd,
  'periodCreditMinor': pc,
  'closingDebitMinor': cd,
  'closingCreditMinor': cc,
};

/// The trial balance of the vouchers above. [balanced] false drops a rupee from the credit side.
Json trialBalanceJson({bool balanced = true, String? from = '2026-04-01', String to = '2026-11-23'}) => {
  'from': from,
  'to': to,
  'fiscalYear': '2026-27',
  'rows': [
    _tbRow('a-assets', '1000', 'Assets', 0, group: true, pd: 5000000, pc: 3150000, cd: 1850000),
    _tbRow('a-current', '1100', 'Current assets', 1, group: true, pd: 5000000, pc: 3150000, cd: 1850000),
    _tbRow('a-cash', '1110', 'Cash in hand', 2, pd: 500000, pc: 150000, cd: 350000),
    _tbRow('a-banks', '1120', 'Bank accounts', 2, group: true, pd: 1500000, pc: 1000000, cd: 500000),
    _tbRow('a-bank', '1121', 'Bank - main account', 3, pd: 1500000, pc: 1000000, cd: 500000),
    _tbRow('a-recv', '1140', 'Fees receivable', 2, pd: 3000000, pc: 2000000, cd: 1000000),
    _tbRow('a-liab', '2000', 'Liabilities', 0, group: true, root: 'liability', pd: 1000000, pc: 1200000, cc: 200000),
    _tbRow('a-curliab', '2100', 'Current liabilities', 1, group: true, root: 'liability', pd: 1000000, pc: 1200000, cc: 200000),
    _tbRow('a-salpay', '2110', 'Salary payable', 2, root: 'liability', pd: 1000000, pc: 1200000, cc: 200000),
    _tbRow('a-income', '4000', 'Income', 0, group: true, root: 'income', pc: 3000000, cc: 3000000),
    _tbRow('a-fee', '4100', 'Fee income', 1, group: true, root: 'income', pc: 3000000, cc: 3000000),
    _tbRow('a-tuition', '4110', 'Tuition fees', 2, root: 'income', pc: 2500000, cc: 2500000),
    _tbRow('a-transport', '4120', 'Transport fees', 2, root: 'income', pc: 500000, cc: 500000),
    _tbRow('a-expense', '5000', 'Expenses', 0, group: true, root: 'expense', pd: 1350000, cd: 1350000),
    _tbRow('a-salaries', '5100', 'Salaries and wages', 1, root: 'expense', pd: 1200000, cd: 1200000),
    _tbRow('a-opex', '5300', 'Operating expenses', 1, group: true, root: 'expense', pd: 150000, cd: 150000),
    _tbRow('a-utilities', '5310', 'Utilities', 2, root: 'expense', pd: 150000, cd: 150000),
  ],
  'totals': {
    'openingDebitMinor': 0,
    'openingCreditMinor': 0,
    'periodDebitMinor': 7350000,
    'periodCreditMinor': balanced ? 7350000 : 7349900,
    'closingDebitMinor': 3200000,
    'closingCreditMinor': 3200000,
  },
  'balanced': balanced,
};

Json _stRow(String id, String code, String name, int level, int amount, {bool group = false, int? compare}) => {
  'accountId': id,
  'code': code,
  'name': name,
  'level': level,
  'isGroup': group,
  'amountMinor': amount,
  'compareMinor': compare,
};

/// Profit and loss of the vouchers above; with [compare] each figure carries last period's.
Json profitLossJson({bool compare = false, bool deficit = false}) {
  int? c(int v) => compare ? v ~/ 2 : null;
  final income = deficit ? 500000 : 3000000;
  return {
    'from': '2026-04-01',
    'to': '2026-11-23',
    'compareFrom': compare ? '2025-04-01' : null,
    'compareTo': compare ? '2025-11-23' : null,
    'fiscalYear': '2026-27',
    'sections': [
      {
        'key': 'income',
        'label': 'Income',
        'rows': [
          _stRow('a-income', '4000', 'Income', 0, income, group: true, compare: c(income)),
          _stRow('a-fee', '4100', 'Fee income', 1, income, group: true, compare: c(income)),
          _stRow('a-tuition', '4110', 'Tuition fees', 2, deficit ? 400000 : 2500000, compare: c(deficit ? 400000 : 2500000)),
          _stRow('a-transport', '4120', 'Transport fees', 2, deficit ? 100000 : 500000, compare: c(deficit ? 100000 : 500000)),
        ],
        'totalMinor': income,
        'compareTotalMinor': c(income),
      },
      {
        'key': 'expense',
        'label': 'Expenses',
        'rows': [
          _stRow('a-expense', '5000', 'Expenses', 0, 1350000, group: true, compare: c(1350000)),
          _stRow('a-salaries', '5100', 'Salaries and wages', 1, 1200000, compare: c(1200000)),
          _stRow('a-opex', '5300', 'Operating expenses', 1, 150000, group: true, compare: c(150000)),
          _stRow('a-utilities', '5310', 'Utilities', 2, 150000, compare: c(150000)),
        ],
        'totalMinor': 1350000,
        'compareTotalMinor': c(1350000),
      },
    ],
    'surplusMinor': income - 1350000,
    'compareSurplusMinor': compare ? (income - 1350000) ~/ 2 : null,
  };
}

const _nil = '00000000-0000-0000-0000-000000000000';

/// The balance sheet of the vouchers above. [balanced] false leaves liabilities and equity 100 rupees short.
Json balanceSheetJson({bool balanced = true, bool compare = false, String asOn = '2026-11-23'}) {
  int? c(int v) => compare ? v ~/ 2 : null;
  return {
    'asOn': asOn,
    'compareAsOn': compare ? '2025-11-23' : null,
    'sections': [
      {
        'key': 'asset',
        'label': 'Assets',
        'rows': [
          _stRow('a-assets', '1000', 'Assets', 0, 1850000, group: true, compare: c(1850000)),
          _stRow('a-current', '1100', 'Current assets', 1, 1850000, group: true, compare: c(1850000)),
          _stRow('a-cash', '1110', 'Cash in hand', 2, 350000, compare: c(350000)),
          _stRow('a-banks', '1120', 'Bank accounts', 2, 500000, group: true, compare: c(500000)),
          _stRow('a-bank', '1121', 'Bank - main account', 3, 500000, compare: c(500000)),
          _stRow('a-recv', '1140', 'Fees receivable', 2, 1000000, compare: c(1000000)),
        ],
        'totalMinor': 1850000,
        'compareTotalMinor': c(1850000),
      },
      {
        'key': 'liability',
        'label': 'Liabilities',
        'rows': [
          _stRow('a-liab', '2000', 'Liabilities', 0, 200000, group: true, compare: c(200000)),
          _stRow('a-curliab', '2100', 'Current liabilities', 1, 200000, group: true, compare: c(200000)),
          _stRow('a-salpay', '2110', 'Salary payable', 2, 200000, compare: c(200000)),
        ],
        'totalMinor': 200000,
        'compareTotalMinor': c(200000),
      },
      {
        'key': 'equity',
        'label': 'Equity',
        'rows': [_stRow(_nil, '', 'Surplus (deficit) of the year, not yet moved to reserves', 0, 1650000, compare: c(1650000))],
        'totalMinor': 1650000,
        'compareTotalMinor': c(1650000),
      },
    ],
    'surplusMinor': 1650000,
    'compareSurplusMinor': c(1650000),
    'assetsMinor': 1850000,
    'liabilitiesAndEquityMinor': balanced ? 1850000 : 1840000,
    'compareAssetsMinor': c(1850000),
    'compareLiabilitiesAndEquityMinor': c(1850000),
    'balanced': balanced,
  };
}

Json _acc(String id, String code, String name, String? parent, String root, String type, {bool group = false, bool active = true, int? balance}) => {
  'id': id,
  'code': code,
  'name': name,
  'parentId': parent,
  'rootType': root,
  'accountType': type,
  'isGroup': group,
  'isActive': active,
  'isSystem': true,
  'description': null,
  'balanceMinor': balance,
  'hasPostings': !group,
};

/// The chart of accounts with balances (debit minus credit), by code, flat.
Json chartJson() => {
  'data': [
    _acc('a-assets', '1000', 'Assets', null, 'asset', 'other', group: true, balance: 1850000),
    _acc('a-current', '1100', 'Current assets', 'a-assets', 'asset', 'other', group: true, balance: 1850000),
    _acc('a-cash', '1110', 'Cash in hand', 'a-current', 'asset', 'cash', balance: 350000),
    _acc('a-banks', '1120', 'Bank accounts', 'a-current', 'asset', 'other', group: true, balance: 500000),
    _acc('a-bank', '1121', 'Bank - main account', 'a-banks', 'asset', 'bank', balance: 500000),
    _acc('a-recv', '1140', 'Fees receivable', 'a-current', 'asset', 'receivable', balance: 1000000),
    _acc('a-liab', '2000', 'Liabilities', null, 'liability', 'other', group: true, balance: -200000),
    _acc('a-salpay', '2110', 'Salary payable', 'a-liab', 'liability', 'payable', balance: -200000),
    _acc('a-old', '2190', 'Old deposits', 'a-liab', 'liability', 'payable', active: false, balance: 0),
  ],
  'asOn': '2026-11-23',
};

Json _line(String id, String date, String no, String type, int debit, int credit, int balance, {String? narration, String? party, bool closing = false}) => {
  'id': id,
  'date': date,
  'voucherId': 'v-$id',
  'voucherNo': no,
  'voucherType': type,
  'narration': narration,
  'partyName': party,
  'debitMinor': debit,
  'creditMinor': credit,
  'balanceMinor': balance,
  'sourceType': null,
  'sourceId': null,
  'isClosing': closing,
};

/// The cash account's statement in two pages: the first has two lines and a cursor, the second one line.
Json ledgerJson({bool secondPage = false, bool empty = false, bool group = false}) => {
  'account': {'id': 'a-cash', 'code': '1110', 'name': 'Cash in hand', 'rootType': 'asset', 'accountType': 'cash', 'isGroup': group},
  'from': '2026-04-01',
  'to': '2026-11-23',
  'openingMinor': empty ? 0 : 0,
  'periodDebitMinor': empty ? 0 : 500000,
  'periodCreditMinor': empty ? 0 : 150000,
  'closingMinor': empty ? 0 : 350000,
  'rows': empty
      ? <Object>[]
      : secondPage
      ? [_line('3', '2026-11-10', 'EXP-2026-0001', 'expense', 0, 150000, 350000, narration: 'Electricity bill, October')]
      : [
          _line('1', '2026-11-02', 'PAY-2026-0001', 'fee_receipt', 300000, 0, 300000, narration: 'Fee receipt', party: 'Asha Menon'),
          _line('2', '2026-11-05', 'PAY-2026-0002', 'fee_receipt', 200000, 0, 500000, narration: 'Fee receipt', party: 'Ravi Kumar'),
        ],
  'nextCursor': empty || secondPage ? null : 'cursor-1',
};

/// The voucher behind the ledger line `3`: the electricity bill.
Json voucherJson() => {
  'id': 'v-3',
  'voucherNo': 'EXP-2026-0001',
  'voucherType': 'expense',
  'postingDate': '2026-11-10',
  'narration': 'Electricity bill, October',
  'reference': 'BILL-4411',
  'totalMinor': 150000,
  'status': 'posted',
  'isAuto': true,
  'sourceType': 'expense',
  'sourceId': 'e-1',
  'reversalOfId': null,
  'createdByName': 'Meena Iyer',
  'postedAt': '2026-11-10T09:30:00.000Z',
  'lines': [
    {'id': 'l1', 'lineNo': 1, 'accountId': 'a-utilities', 'accountCode': '5310', 'accountName': 'Utilities', 'debitMinor': 150000, 'creditMinor': 0, 'narration': null, 'partyName': 'TNEB'},
    {'id': 'l2', 'lineNo': 2, 'accountId': 'a-cash', 'accountCode': '1110', 'accountName': 'Cash in hand', 'debitMinor': 0, 'creditMinor': 150000, 'narration': 'Paid in cash', 'partyName': null},
  ],
  'attachments': <Object>[],
  'reversedByVoucherNo': null,
  'reversedById': null,
  'reversalOfVoucherNo': null,
  'cancelReason': null,
  'sourceLabel': 'School expense',
};

/// The cash book of the vouchers above; [kind] `bank` or `cash` keeps only that kind of account.
Json cashBookJson({String kind = 'all'}) {
  final cash = {'id': 'a-cash', 'code': '1110', 'name': 'Cash in hand', 'accountType': 'cash', 'openingMinor': 0, 'closingMinor': 350000};
  final bank = {'id': 'a-bank', 'code': '1121', 'name': 'Bank - main account', 'accountType': 'bank', 'openingMinor': 0, 'closingMinor': 500000};
  final accounts = switch (kind) {
    'cash' => [cash],
    'bank' => [bank],
    _ => [cash, bank],
  };
  return {
    'from': '2026-04-01',
    'to': '2026-11-23',
    'accounts': accounts,
    'openingMinor': 0,
    'closingMinor': 850000,
    'receiptsMinor': 2000000,
    'paymentsMinor': 1150000,
    'days': [
      {'date': '2026-11-02', 'receiptsMinor': 800000, 'paymentsMinor': 0, 'closingMinor': 800000},
      {'date': '2026-11-05', 'receiptsMinor': 1200000, 'paymentsMinor': 1000000, 'closingMinor': 1000000},
      {'date': '2026-11-10', 'receiptsMinor': 0, 'paymentsMinor': 150000, 'closingMinor': 850000},
    ],
  };
}

/// A fake server for every accounting route the screens use, answering like the real one for the vouchers above. Override a route afterwards
/// with `api.on(...)` or `api.onFn(...)`.
FakeApi accountingApi({bool balanced = true, bool setupDone = true}) {
  final api = FakeApi();
  api
    ..on('GET /accounting/overview', overviewJson(balanced: balanced, setupDone: setupDone))
    ..on('GET /accounting/fiscal-years', fiscalYearsJson)
    ..onFn('GET /accounting/trial-balance', (_) => (200, trialBalanceJson(balanced: balanced)))
    ..onFn('GET /accounting/profit-and-loss', (r) => (200, profitLossJson(compare: r.query['compare'] != null)))
    ..onFn('GET /accounting/balance-sheet', (r) => (200, balanceSheetJson(balanced: balanced, compare: r.query['compare'] != null, asOn: (r.query['asOn'] as String?) ?? '2026-11-23')))
    ..on('GET /accounting/accounts', chartJson())
    ..onFn('GET /accounting/ledger', (r) => (200, ledgerJson(secondPage: r.query['cursor'] != null)))
    ..onFn('GET /accounting/cash-book', (r) => (200, cashBookJson(kind: (r.query['kind'] as String?) ?? 'all')))
    ..on('GET /accounting/vouchers/v-3', voucherJson());
  return api;
}
