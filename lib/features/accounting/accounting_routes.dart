import 'package:go_router/go_router.dart';

import 'accounting_period.dart';
import 'accounting_screen.dart';
import 'cash_book_screen.dart';
import 'chart_screen.dart';
import 'ledger_screen.dart';
import 'statement_screens.dart';
import 'trial_balance_screen.dart';

/// Paths of the accounting screens (view only, for people with `ledger:view`). Each screen checks the permission itself.
abstract final class AccountingRoutes {
  static const prefix = '/management/accounting';

  /// The overview: cash and bank, receivables, payables, the surplus, and the way to every statement.
  static const home = prefix;
  static const trialBalance = '$prefix/trial-balance';
  static const profitLoss = '$prefix/profit-and-loss';
  static const balanceSheet = '$prefix/balance-sheet';
  static const chart = '$prefix/accounts';
  static const cashBook = '$prefix/cash-book';
  static const ledgerPattern = '$prefix/ledger/:accountId';

  /// The statement of one account; [period] carries the period of the screen that opens it (`?fy=<id>` or `?from=&to=`).
  static String ledger(String accountId, [AccountingPeriod? period]) {
    final q = period?.routeQuery ?? const <String, String>{};
    return Uri(path: '$prefix/ledger/$accountId', queryParameters: q.isEmpty ? null : q).toString();
  }
}

/// Registered with the management routes.
final List<RouteBase> accountingRoutes = <RouteBase>[
  GoRoute(path: AccountingRoutes.home, builder: (c, s) => const AccountingScreen()),
  GoRoute(path: AccountingRoutes.trialBalance, builder: (c, s) => const TrialBalanceScreen()),
  GoRoute(path: AccountingRoutes.profitLoss, builder: (c, s) => const ProfitLossScreen()),
  GoRoute(path: AccountingRoutes.balanceSheet, builder: (c, s) => const BalanceSheetScreen()),
  GoRoute(path: AccountingRoutes.chart, builder: (c, s) => const ChartScreen()),
  GoRoute(path: AccountingRoutes.cashBook, builder: (c, s) => const CashBookScreen()),
  GoRoute(
    path: AccountingRoutes.ledgerPattern,
    builder: (c, s) => LedgerScreen(accountId: s.pathParameters['accountId']!, initialPeriod: AccountingPeriod.fromRoute(s.uri.queryParameters)),
  ),
];
