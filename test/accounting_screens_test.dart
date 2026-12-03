import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/core/realtime/topic_map.dart';
import 'package:schoolsync/core/util/file_actions.dart';
import 'package:schoolsync/core/util/format.dart' show appNow;
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/accounting/accounting_entry.dart';
import 'package:schoolsync/features/accounting/accounting_files.dart';
import 'package:schoolsync/features/accounting/accounting_models.dart';
import 'package:schoolsync/features/accounting/accounting_period.dart';
import 'package:schoolsync/features/accounting/accounting_providers.dart';
import 'package:schoolsync/features/accounting/accounting_routes.dart';
import 'package:schoolsync/features/management/more/management_more_screen.dart';
import 'package:schoolsync/features/teacher/more/teacher_more_screen.dart';

import 'staff_test_support.dart' show FakeServer;
import 'support/accounting_fixtures.dart';
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/payroll_fixtures.dart' show meWith;
import 'support/routed_harness.dart';
import 'workspace_test_support.dart' show workspaceHarness;

class _Files extends AccountingFiles {
  _Files(super.api);
  final saved = <({String path, Map<String, dynamic>? query, String name})>[];

  /// When set, every download fails with it (the server said no).
  Object? failWith;

  @override
  Future<String> save(String apiPath, {Map<String, dynamic>? query, required String fileName}) async {
    if (failWith != null) throw failWith!;
    saved.add((path: apiPath, query: query, name: fileName));
    return '/tmp/accounting/$fileName';
  }
}

class _Opener implements FileOpener {
  final opened = <String>[];

  @override
  Future<OpenOutcome> open(String path, {String? mimeType}) async {
    opened.add('$path|$mimeType');
    return OpenOutcome.opened;
  }
}

class _Share implements ShareService {
  final files = <String>[];

  @override
  Future<void> shareText(String text, {String? subject, Rect? origin}) async {}

  @override
  Future<void> shareFile(String path, {String? mimeType, String? name, String? subject, Rect? origin}) async => files.add('$path|$mimeType');
}

class _Rig {
  _Rig(this.api, this.files, this.opener, this.share);
  final FakeApi api;
  final _Files files;
  final _Opener opener;
  final _Share share;
  late GoRouter router;
}

const _view = {'ledger:view': 'school'};
const _viewExport = {'ledger:view': 'school', 'ledger:export': 'school'};

Future<void> _settle(WidgetTester tester, [int steps = 14]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

/// A phone (390 px wide, dark theme, like the user's) around the accounting routes, opened at [path].
Future<_Rig> _open(
  WidgetTester tester, {
  String path = AccountingRoutes.home,
  Me? me,
  FakeApi? api,
  double textScale = 1,
  Brightness brightness = Brightness.dark,
  double width = 390,
  Widget? screen,
}) async {
  tester.view.physicalSize = Size(width * 3, 24000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final server = api ?? accountingApi();
  final files = _Files(clientFor(server));
  final rig = _Rig(server, files, _Opener(), _Share());
  await tester.pumpWidget(
    await routedApp(
      server,
      me ?? meWith('principal', _viewExport),
      routes: [
        ...accountingRoutes,
        if (screen != null)
          GoRoute(
            path: '/screen',
            builder: (_, _) => Scaffold(body: SingleChildScrollView(child: screen)),
          ),
      ],
      onRouter: (r) => rig.router = r,
      textScale: textScale,
      brightness: brightness,
      overrides: [accountingFilesProvider.overrideWithValue(files), fileOpenerProvider.overrideWithValue(rig.opener), shareServiceProvider.overrideWithValue(rig.share)],
    ),
  );
  unawaited(rig.router.push(path));
  await _settle(tester);
  return rig;
}

Finder _sem(String label) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.tap(f);
  await _settle(tester);
}

Future<void> _tapText(WidgetTester tester, String text) => _tap(tester, find.text(text));

/// The accounts of a trial balance or chart are drawn lower on screen the later they come.
double _top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text)).dy;

/// Opens the folded groups of a trial balance down to the cash account.
Future<void> _openCurrentAssets(WidgetTester tester) => _tapText(tester, 'Current assets');

final _refProbe = Provider<Ref>((ref) => ref);

void main() {
  late DateTime Function() realNow;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  setUp(() {
    realNow = appNow;
    appNow = () => DateTime(2026, 11, 23);
  });
  tearDown(() => appNow = realNow);

  group('the overview', () {
    testWidgets('cash and bank, what is owed, the result of the year, the books check and the way to every statement', (tester) async {
      await _open(tester);
      expect(find.text('Accounts'), findsOneWidget);
      expect(find.text('₹8,500'), findsOneWidget, reason: 'cash 3,500 + bank 5,000');
      expect(find.text('Cash ₹3,500  ·  Bank ₹5,000'), findsOneWidget);
      expect(find.text('Books balanced'), findsOneWidget);
      expect(find.text('2 not posted yet'), findsOneWidget);
      expect(find.text('₹10,000'), findsOneWidget, reason: 'owed to the school');
      expect(find.text('₹2,000'), findsOneWidget, reason: 'owed by the school');
      expect(find.text('Income and expenses, FY 2026-27'), findsOneWidget);
      expect(find.text('₹30,000'), findsOneWidget);
      expect(find.text('₹13,500'), findsOneWidget);
      expect(find.text('Surplus'), findsOneWidget);
      expect(find.text('₹16,500'), findsOneWidget);
      expect(find.text('Oct 2026 income'), findsOneWidget);
      expect(find.text('Salaries and wages'), findsOneWidget);
      for (final row in ['Trial balance', 'Profit and loss', 'Balance sheet', 'Chart of accounts', 'Cash and bank book']) {
        expect(find.text(row), findsOneWidget, reason: row);
      }
    });

    testWidgets('a school whose books are not set up is told where it is done', (tester) async {
      await _open(tester, api: accountingApi(setupDone: false));
      expect(find.text('The accounts are not set up yet'), findsOneWidget);
      expect(find.text('Books balanced'), findsNothing);
      expect(find.text('Trial balance'), findsNothing);
    });

    testWidgets('books that do not balance say by how much; a fee module that disagrees is flagged; an import in progress is explained', (tester) async {
      final api = accountingApi(balanced: false)..on('GET /accounting/overview', overviewJson(balanced: false, receivableOk: false, backfill: 'running'));
      await _open(tester, api: api);
      expect(find.text('Books do not balance by ₹10'), findsOneWidget);
      expect(find.text('Books balanced'), findsNothing);
      expect(find.textContaining('differ from the fee module'), findsOneWidget);
      expect(find.text('Importing history'), findsOneWidget);
      expect(find.textContaining('still being brought into the books'), findsOneWidget);
    });

    testWidgets('a failed load shows Try again, and trying again shows the books', (tester) async {
      final api = accountingApi()..on('GET /accounting/overview', {'title': 'Down', 'code': 'X', 'status': 500}, status: 500);
      await _open(tester, api: api);
      expect(find.text('Try again'), findsOneWidget);
      api.on('GET /accounting/overview', overviewJson());
      await _tapText(tester, 'Try again');
      expect(find.text('₹8,500'), findsOneWidget);
    });

    testWidgets('each statement row opens its screen', (tester) async {
      final rig = await _open(tester);
      await _tapText(tester, 'Trial balance');
      expect(find.text('Totals match'), findsOneWidget);
      rig.router.pop();
      await _settle(tester);
      await _tapText(tester, 'Cash and bank book');
      expect(find.text('Day by day'), findsOneWidget);
    });

    testWidgets('narrow phone, large text and light theme: nothing overflows', (tester) async {
      await _open(tester, width: 320, textScale: 1.3, brightness: Brightness.light);
      expect(find.text('Books balanced'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the trial balance', () {
    testWidgets('totals that match, and the main heads with their groups folded', (tester) async {
      await _open(tester, path: AccountingRoutes.trialBalance);
      expect(find.text('Trial balance'), findsOneWidget);
      expect(find.text('FY 2026-27 so far'), findsOneWidget);
      expect(find.text('1 Apr 2026 to 23 Nov 2026'), findsOneWidget);
      expect(find.text('Totals'), findsOneWidget);
      expect(find.text('Totals match'), findsOneWidget);
      expect(find.text('₹73,500'), findsNWidgets(2), reason: 'period debit and credit totals');
      for (final name in ['Assets', 'Current assets', 'Liabilities', 'Income', 'Fee income', 'Expenses', 'Salaries and wages', 'Operating expenses']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      for (final name in ['Cash in hand', 'Utilities', 'Tuition fees']) {
        expect(find.text(name), findsNothing, reason: '$name is inside a folded group');
      }
      expect(find.textContaining('1100  ·  3 accounts'), findsOneWidget, reason: 'Current assets hides cash, the bank account and fees receivable');
      expect(find.textContaining('4100  ·  2 accounts'), findsOneWidget, reason: 'Fee income hides tuition and transport');
      expect(find.textContaining('5300  ·  1 account'), findsOneWidget, reason: 'Operating expenses hides utilities');
    });

    testWidgets('closing balance on the right, signed: debit side Dr, credit side Cr, and the opening and period figures under it', (tester) async {
      await _open(tester, path: AccountingRoutes.trialBalance);
      expect(find.text('₹18,500 Dr'), findsNWidgets(2), reason: 'Assets and Current assets');
      expect(find.text('₹2,000 Cr'), findsNWidgets(2), reason: 'Liabilities and Current liabilities');
      expect(find.text('₹12,000 Dr'), findsOneWidget, reason: 'Salaries and wages');
      await _openCurrentAssets(tester);
      expect(find.text('₹3,500 Dr'), findsOneWidget, reason: 'cash in hand');
      expect(find.textContaining('Debit ₹5,000'), findsWidgets);
    });

    testWidgets('a tap opens a folded group and folds it again; "Fold all" and "Open all" move every group', (tester) async {
      await _open(tester, path: AccountingRoutes.trialBalance);
      await _openCurrentAssets(tester);
      expect(find.text('Cash in hand'), findsOneWidget);
      expect(find.text('Fees receivable'), findsOneWidget);
      expect(find.text('Bank accounts'), findsOneWidget);
      expect(find.text('Bank - main account'), findsNothing, reason: 'Bank accounts is a group of its own, still folded');
      await _openCurrentAssets(tester);
      expect(find.text('Cash in hand'), findsNothing);

      await _tapText(tester, 'Fold all groups');
      expect(find.text('Current assets'), findsNothing, reason: 'only the top-level heads are left');
      expect(find.text('Assets'), findsOneWidget);
      expect(find.text('Open all groups'), findsOneWidget);
      await _tapText(tester, 'Open all groups');
      for (final name in ['Cash in hand', 'Bank - main account', 'Utilities', 'Tuition fees', 'Transport fees', 'Salary payable']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(find.text('Fold all groups'), findsOneWidget);
    });

    testWidgets('totals that do not match say so and by how much', (tester) async {
      await _open(tester, path: AccountingRoutes.trialBalance, api: accountingApi(balanced: false));
      expect(find.text('Totals do not match by ₹1'), findsOneWidget);
      expect(find.text('Totals match'), findsNothing);
    });

    testWidgets('another financial year: the period sheet lists the years and the request carries the choice', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.trialBalance);
      await _tapText(tester, 'FY 2026-27 so far');
      expect(find.text('Choose a period'), findsOneWidget);
      expect(find.text('This financial year so far'), findsOneWidget);
      expect(find.text('FY 2026-27'), findsOneWidget);
      expect(find.text('FY 2025-26'), findsOneWidget);
      expect(find.text('Closed'), findsOneWidget, reason: '2025-26 is closed');
      expect(find.text('Choose dates'), findsOneWidget);
      await _tapText(tester, 'FY 2025-26');
      expect(rig.api.find('GET', '/accounting/trial-balance')!.query, {'fiscalYearId': 'fy-2025'});
      expect(find.text('Choose a period'), findsNothing);
      expect(find.text('FY 2025-26'), findsOneWidget, reason: 'the period bar now names the year');
    });

    testWidgets('an account opens its ledger with the same period', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.trialBalance);
      await _tapText(tester, 'FY 2026-27 so far');
      await _tapText(tester, 'FY 2025-26');
      await _openCurrentAssets(tester);
      await _tapText(tester, 'Cash in hand');
      final q = rig.api.find('GET', '/accounting/ledger')!.query;
      expect(q['accountId'], 'a-cash');
      expect(q['fiscalYearId'], 'fy-2025');
      expect(find.text('Opening balance'), findsOneWidget);
    });

    testWidgets('a period with nothing in it says so', (tester) async {
      final api = accountingApi()..on('GET /accounting/trial-balance', {...trialBalanceJson(), 'rows': <Object>[]});
      await _open(tester, path: AccountingRoutes.trialBalance, api: api);
      expect(find.text('No postings in this period'), findsOneWidget);
    });
  });

  group('profit and loss', () {
    testWidgets('income, expenses and the surplus, with the accounts under each head', (tester) async {
      await _open(tester, path: AccountingRoutes.profitLoss);
      expect(find.text('Profit and loss'), findsOneWidget);
      expect(find.text('Surplus'), findsOneWidget);
      expect(find.text('₹16,500'), findsOneWidget);
      expect(find.text('₹30,000'), findsNWidgets(3), reason: 'the tile, the section total and the Fee income group');
      expect(find.text('₹13,500'), findsNWidgets(2));
      for (final name in ['Fee income', 'Tuition fees', 'Transport fees', 'Salaries and wages', 'Operating expenses', 'Utilities']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(find.text('Before ₹15,000'), findsNothing, reason: 'no comparison was asked for');
    });

    testWidgets('a section folds from its header and opens again', (tester) async {
      await _open(tester, path: AccountingRoutes.profitLoss);
      await _tap(tester, _sem('Income, ₹30,000'));
      expect(find.text('Tuition fees'), findsNothing);
      expect(find.text('Utilities'), findsOneWidget, reason: 'the other section is untouched');
      await _tap(tester, _sem('Income, ₹30,000'));
      expect(find.text('Tuition fees'), findsOneWidget);
    });

    testWidgets('a group inside a section folds and says how many accounts it hides', (tester) async {
      await _open(tester, path: AccountingRoutes.profitLoss);
      await _tapText(tester, 'Operating expenses');
      expect(find.text('Utilities'), findsNothing);
      expect(find.textContaining('5300  ·  1 account'), findsOneWidget);
    });

    testWidgets('comparing with the previous period or last year asks the server and shows the earlier figures and the change', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.profitLoss);
      expect(find.text('No comparison'), findsOneWidget);
      await _tapText(tester, 'Previous period');
      expect(rig.api.find('GET', '/accounting/profit-and-loss')!.query, {'compare': 'previous'});
      expect(find.text('Compared with 1 Apr 2025 to 23 Nov 2025.'), findsOneWidget);
      expect(find.text('Before ₹15,000  ·  +₹15,000 (100%)'), findsWidgets);
      await _tapText(tester, 'Same period last year');
      expect(rig.api.find('GET', '/accounting/profit-and-loss')!.query, {'compare': 'year'});
      await _tapText(tester, 'No comparison');
      expect(rig.api.find('GET', '/accounting/profit-and-loss')!.query, isEmpty);
      expect(find.textContaining('Compared with'), findsNothing);
    });

    testWidgets('a deficit is named, signed and not drawn as a surplus', (tester) async {
      final api = accountingApi()..on('GET /accounting/profit-and-loss', profitLossJson(deficit: true));
      await _open(tester, path: AccountingRoutes.profitLoss, api: api);
      expect(find.text('Deficit'), findsOneWidget);
      expect(find.text('Surplus'), findsNothing);
      expect(find.text('-₹8,500'), findsOneWidget);
    });

    testWidgets('the period and the comparison go together in the request', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.profitLoss);
      await _tapText(tester, 'Same period last year');
      await _tapText(tester, 'FY 2026-27 so far');
      await _tapText(tester, 'FY 2025-26');
      expect(rig.api.find('GET', '/accounting/profit-and-loss')!.query, {'fiscalYearId': 'fy-2025', 'compare': 'year'});
    });

    testWidgets('an account opens its ledger', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.profitLoss);
      await _tapText(tester, 'Tuition fees');
      expect(rig.api.find('GET', '/accounting/ledger')!.query['accountId'], 'a-tuition');
    });
  });

  group('the balance sheet', () {
    testWidgets('assets against liabilities and equity, balanced, with the surplus explained', (tester) async {
      await _open(tester, path: AccountingRoutes.balanceSheet);
      expect(find.text('Balance sheet'), findsOneWidget);
      expect(find.text('As on 23 Nov 2026'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Balanced: assets equal liabilities and equity'), findsOneWidget);
      expect(find.text('₹18,500'), findsWidgets);
      expect(find.text('Liabilities and equity'), findsOneWidget);
      expect(find.textContaining('Equity includes the surplus of the year, ₹16,500, not yet moved to reserves'), findsOneWidget);
      expect(find.text('Salary payable'), findsOneWidget);
      expect(find.text('Surplus (deficit) of the year, not yet moved to reserves'), findsOneWidget);
    });

    testWidgets('groups start folded below the main heads and open on a tap', (tester) async {
      await _open(tester, path: AccountingRoutes.balanceSheet);
      expect(find.text('Cash in hand'), findsOneWidget);
      expect(find.text('Bank accounts'), findsOneWidget);
      expect(find.text('Bank - main account'), findsNothing);
      expect(find.textContaining('1120  ·  1 account'), findsOneWidget);
      await _tapText(tester, 'Bank accounts');
      expect(find.text('Bank - main account'), findsOneWidget);
    });

    testWidgets('a sheet that does not balance says so, with the gap', (tester) async {
      await _open(tester, path: AccountingRoutes.balanceSheet, api: accountingApi(balanced: false));
      expect(find.text('Assets and liabilities do not agree by ₹100'), findsOneWidget);
      expect(find.text('Balanced: assets equal liabilities and equity'), findsNothing);
    });

    testWidgets('the date: today, the end of a financial year, or any day; the request carries it', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.balanceSheet);
      await _tapText(tester, 'As on 23 Nov 2026');
      expect(find.text('Balance sheet as on'), findsOneWidget);
      expect(find.text('FY 2026-27 so far'), findsOneWidget);
      expect(find.text('End of FY 2025-26'), findsOneWidget);
      expect(find.text('Choose a date'), findsOneWidget);
      await _tapText(tester, 'End of FY 2025-26');
      expect(rig.api.find('GET', '/accounting/balance-sheet')!.query, {'asOn': '2026-03-31'});
      expect(find.text('As on 31 Mar 2026'), findsOneWidget);
      expect(find.text('Today'), findsNothing, reason: 'the subtitle "Today" only belongs to today');
    });

    testWidgets('the comparison is a year earlier or the end of last year', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.balanceSheet);
      expect(find.text('Same period last year'), findsNothing, reason: 'a balance sheet compares dates, not periods');
      await _tapText(tester, 'A year earlier');
      expect(rig.api.find('GET', '/accounting/balance-sheet')!.query, {'compare': 'year'});
      expect(find.text('Compared with the balance sheet as on 23 Nov 2025.'), findsOneWidget);
      expect(find.text('Before ₹9,250'), findsWidgets);
      await _tapText(tester, 'End of last year');
      expect(rig.api.find('GET', '/accounting/balance-sheet')!.query, {'compare': 'previous'});
    });
  });

  group('the chart of accounts', () {
    testWidgets('a tree with a balance on every account, the main heads open and the groups below them folded', (tester) async {
      await _open(tester, path: AccountingRoutes.chart);
      expect(find.text('Chart of accounts'), findsOneWidget);
      expect(find.textContaining('Balances as on 23 Nov 2026'), findsOneWidget);
      expect(find.text('Assets'), findsOneWidget);
      expect(find.text('Current assets'), findsOneWidget);
      expect(find.text('Cash in hand'), findsNothing);
      expect(find.text('₹18,500 Dr'), findsNWidgets(2), reason: 'Assets and Current assets');
      expect(find.text('Liabilities'), findsOneWidget);
      expect(find.text('Salary payable'), findsOneWidget);
      expect(find.text('₹2,000 Cr'), findsNWidgets(2), reason: 'Liabilities and Salary payable');
      expect(find.text('Old deposits'), findsOneWidget);
      expect(find.textContaining('Switched off'), findsOneWidget);
      expect(_top(tester, 'Assets') < _top(tester, 'Liabilities'), isTrue);
    });

    testWidgets('a group opens to its accounts, each with its kind and balance', (tester) async {
      await _open(tester, path: AccountingRoutes.chart);
      await _tapText(tester, 'Current assets');
      expect(find.text('Cash in hand'), findsOneWidget);
      expect(find.text('₹3,500 Dr'), findsOneWidget);
      expect(find.textContaining('Receivable'), findsOneWidget);
      expect(find.text('Bank accounts'), findsOneWidget);
      await _tapText(tester, 'Fold all groups');
      expect(find.text('Current assets'), findsNothing);
      await _tapText(tester, 'Open all groups');
      expect(find.text('Bank - main account'), findsOneWidget);
      expect(_top(tester, 'Cash in hand') < _top(tester, 'Fees receivable'), isTrue, reason: 'by code');
    });

    testWidgets('an account opens its ledger', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.chart);
      await _tapText(tester, 'Salary payable');
      expect(rig.api.find('GET', '/accounting/ledger')!.query['accountId'], 'a-salpay');
      expect(find.text('Closing balance'), findsOneWidget);
    });

    testWidgets('a chart with no accounts says the books are not set up', (tester) async {
      await _open(tester, path: AccountingRoutes.chart, api: accountingApi()..on('GET /accounting/accounts', {'data': <Object>[], 'asOn': '2026-11-23'}));
      expect(find.text('The accounts are not set up yet'), findsOneWidget);
    });
  });

  group('the ledger', () {
    String path([String query = '']) => '${AccountingRoutes.ledger('a-cash')}$query';

    testWidgets('opening balance, the totals, the lines with a running balance, and the closing balance', (tester) async {
      final rig = await _open(tester, path: path());
      expect(rig.api.find('GET', '/accounting/ledger')!.query, {'accountId': 'a-cash', 'limit': 50});
      expect(find.text('Cash in hand'), findsNWidgets(2), reason: 'the title and the summary');
      expect(find.text('Opening balance'), findsOneWidget);
      expect(find.text('Debits in the period'), findsOneWidget);
      expect(find.text('Credits in the period'), findsOneWidget);
      expect(find.text('Closing balance'), findsOneWidget);
      expect(find.text('₹3,500 Dr'), findsOneWidget, reason: 'closing');
      expect(find.text('PAY-2026-0001'), findsOneWidget);
      expect(find.text('PAY-2026-0002'), findsOneWidget);
      expect(find.text('Dr ₹3,000'), findsOneWidget);
      expect(find.text('Balance ₹3,000 Dr'), findsOneWidget);
      expect(find.text('Balance ₹5,000 Dr'), findsOneWidget);
      expect(find.textContaining('Fee receipt  ·  Asha Menon'), findsOneWidget);
      expect(find.text('Load more'), findsOneWidget);
      expect(find.text('EXP-2026-0001'), findsNothing);
    });

    testWidgets('"Load more" fetches the next page with the cursor and carries the running balance on', (tester) async {
      final rig = await _open(tester, path: path());
      await _tapText(tester, 'Load more');
      expect(rig.api.find('GET', '/accounting/ledger')!.query, {'accountId': 'a-cash', 'limit': 50, 'cursor': 'cursor-1'});
      expect(find.text('EXP-2026-0001'), findsOneWidget);
      expect(find.text('Cr ₹1,500'), findsOneWidget);
      expect(find.text('Balance ₹3,500 Dr'), findsOneWidget);
      expect(find.text('PAY-2026-0001'), findsOneWidget, reason: 'the first page is still there');
      expect(find.text('Load more'), findsNothing);
      expect(find.text('3 lines in this period'), findsOneWidget);
      expect(_top(tester, 'PAY-2026-0002') < _top(tester, 'EXP-2026-0001'), isTrue);
    });

    testWidgets('a failed page can be tried again', (tester) async {
      final api = accountingApi()..onFn('GET /accounting/ledger', (r) => r.query['cursor'] != null ? (500, {'title': 'Down', 'code': 'X', 'status': 500}) : (200, ledgerJson()));
      await _open(tester, path: path(), api: api);
      await _tapText(tester, 'Load more');
      expect(find.text('Could not load more. Try again'), findsOneWidget);
      expect(find.text('PAY-2026-0001'), findsOneWidget, reason: 'what was loaded stays');
      api.onFn('GET /accounting/ledger', (r) => (200, ledgerJson(secondPage: r.query['cursor'] != null)));
      await _tapText(tester, 'Could not load more. Try again');
      expect(find.text('EXP-2026-0001'), findsOneWidget);
    });

    testWidgets('a line opens its voucher: number, type, date, reference, who entered it, and every line with its debit or credit', (tester) async {
      final rig = await _open(tester, path: path());
      await _tapText(tester, 'Load more');
      await _tapText(tester, 'EXP-2026-0001');
      expect(rig.api.find('GET', '/accounting/vouchers/v-3'), isNotNull);
      expect(find.text('School expense'), findsWidgets);
      expect(find.text('Posted'), findsOneWidget);
      expect(find.text('Made automatically'), findsOneWidget);
      expect(find.text('Electricity bill, October'), findsWidgets);
      expect(find.text('10 Nov 2026'), findsOneWidget);
      expect(find.text('BILL-4411'), findsOneWidget);
      expect(find.text('Meena Iyer'), findsOneWidget);
      expect(find.text('Utilities'), findsOneWidget);
      expect(find.text('Dr ₹1,500'), findsWidgets);
      expect(find.text('Cr ₹1,500'), findsWidgets);
      expect(find.textContaining('TNEB'), findsOneWidget);
      expect(find.textContaining('Paid in cash'), findsOneWidget);
    });

    testWidgets('a voucher that cannot be read shows the problem with Try again', (tester) async {
      final api = accountingApi()..on('GET /accounting/vouchers/v-1', {'title': 'Not found', 'code': 'NOT_FOUND', 'status': 404}, status: 404);
      await _open(tester, path: path(), api: api);
      await _tapText(tester, 'PAY-2026-0001');
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('the period of the screen that opened it travels along', (tester) async {
      final fy = AccountingPeriod.fiscalYear(FiscalYear.list(fiscalYearsJson).last);
      final rig = await _open(tester, path: AccountingRoutes.ledger('a-cash', fy));
      expect(rig.api.find('GET', '/accounting/ledger')!.query, {'accountId': 'a-cash', 'fiscalYearId': 'fy-2025', 'limit': 50});
      expect(find.text('FY 2025-26'), findsOneWidget);
      final custom = await _open(tester, path: path('?from=2026-04-01&to=2026-06-30'));
      expect(custom.api.find('GET', '/accounting/ledger')!.query, {'accountId': 'a-cash', 'from': '2026-04-01', 'to': '2026-06-30', 'limit': 50});
      expect(find.text('1 Apr 2026 to 30 Jun 2026'), findsOneWidget);
    });

    testWidgets('choosing another period starts the statement again from the first page', (tester) async {
      final rig = await _open(tester, path: path());
      await _tapText(tester, 'Load more');
      await _tapText(tester, 'This financial year so far');
      await _tapText(tester, 'FY 2025-26');
      final q = rig.api.find('GET', '/accounting/ledger')!.query;
      expect(q['fiscalYearId'], 'fy-2025');
      expect(q.containsKey('cursor'), isFalse);
    });

    testWidgets('a quiet account says so; a group says it lists what is inside it', (tester) async {
      await _open(tester, path: path(), api: accountingApi()..on('GET /accounting/ledger', ledgerJson(empty: true)));
      expect(find.text('No lines in this period'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
      await _open(tester, path: path(), api: accountingApi()..on('GET /accounting/ledger', ledgerJson(group: true)));
      expect(find.textContaining('This is a group'), findsOneWidget);
    });

    testWidgets('a year-end closing line is marked', (tester) async {
      final j = ledgerJson();
      ((j['rows'] as List).first as Map<String, dynamic>)['isClosing'] = true;
      await _open(tester, path: path(), api: accountingApi()..on('GET /accounting/ledger', j));
      expect(find.text('Year-end closing'), findsOneWidget);
    });
  });

  group('the cash and bank book', () {
    testWidgets('the closing balance, what came in and went out, the accounts, and the days newest first', (tester) async {
      await _open(tester, path: AccountingRoutes.cashBook);
      expect(find.text('Cash and bank book'), findsOneWidget);
      expect(find.text('Closing balance'), findsOneWidget);
      expect(find.text('₹8,500'), findsNWidgets(2), reason: 'the closing balance, and the balance at the end of the last day');
      expect(find.text('+ ₹20,000'), findsOneWidget);
      expect(find.text('- ₹11,500'), findsOneWidget);
      expect(find.text('Cash in hand'), findsOneWidget);
      expect(find.text('Bank - main account'), findsOneWidget);
      expect(find.text('3 days'), findsOneWidget);
      expect(find.text('Received + ₹12,000'), findsOneWidget);
      expect(find.text('Paid out - ₹10,000'), findsOneWidget);
      expect(_top(tester, 'Tue, 10 Nov') < _top(tester, 'Thu, 5 Nov'), isTrue);
      expect(_top(tester, 'Thu, 5 Nov') < _top(tester, 'Mon, 2 Nov'), isTrue);
    });

    testWidgets('cash only or bank only', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.cashBook);
      await _tapText(tester, 'Bank');
      expect(rig.api.find('GET', '/accounting/cash-book')!.query, {'kind': 'bank'});
      expect(find.text('Bank - main account'), findsOneWidget);
      expect(find.text('Cash in hand'), findsNothing);
      await _tapText(tester, 'All');
      expect(rig.api.find('GET', '/accounting/cash-book')!.query, isEmpty);
    });

    testWidgets('an account opens its ledger for the same period', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.cashBook);
      await _tapText(tester, 'This financial year so far');
      await _tapText(tester, 'FY 2025-26');
      await _tapText(tester, 'Bank - main account');
      final q = rig.api.find('GET', '/accounting/ledger')!.query;
      expect((q['accountId'], q['fiscalYearId']), ('a-bank', 'fy-2025'));
    });

    testWidgets('no cash or bank accounts, and a quiet period', (tester) async {
      await _open(tester, path: AccountingRoutes.cashBook, api: accountingApi()..on('GET /accounting/cash-book', {...cashBookJson(), 'accounts': <Object>[]}));
      expect(find.text('No cash or bank accounts'), findsOneWidget);
      await _open(tester, path: AccountingRoutes.cashBook, api: accountingApi()..on('GET /accounting/cash-book', {...cashBookJson(), 'days': <Object>[]}));
      expect(find.text('Nothing came in or went out in this period.'), findsOneWidget);
    });
  });

  group('downloads', () {
    testWidgets('a statement is shared as PDF with the screen\'s own filters', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.profitLoss);
      await _tapText(tester, 'Same period last year');
      await _tap(tester, find.byTooltip('Download profit and loss'));
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Profit and loss (PDF)'), findsOneWidget);
      expect(find.text('Profit and loss (Excel)'), findsOneWidget);
      expect(find.text('Profit and loss (CSV)'), findsOneWidget);
      await _tap(tester, find.byTooltip('Share PDF'));
      final s = rig.files.saved.single;
      expect(s.path, '/accounting/export/profit-and-loss');
      expect(s.query, {'compare': 'year', 'format': 'pdf'});
      expect(rig.share.files, ['/tmp/accounting/profit-and-loss-2026-11-23.pdf|application/pdf']);
      expect(rig.opener.opened, isEmpty);
    });

    testWidgets('Excel and CSV are opened with the right type, and the month, account and date travel along', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.ledger('a-cash', null));
      await _tap(tester, find.byTooltip('Download ledger'));
      await _tap(tester, find.byTooltip('Open Excel'));
      expect(rig.files.saved.last.path, '/accounting/export/ledger');
      expect(rig.files.saved.last.query, {'accountId': 'a-cash', 'format': 'xlsx'});
      expect(rig.opener.opened, ['/tmp/accounting/ledger-2026-11-23.xlsx|application/vnd.openxmlformats-officedocument.spreadsheetml.sheet']);
      await _tap(tester, find.byTooltip('Open CSV'));
      expect(rig.opener.opened.last, '/tmp/accounting/ledger-2026-11-23.csv|text/csv');
    });

    testWidgets('every statement has its own download', (tester) async {
      final tb = await _open(tester, path: AccountingRoutes.trialBalance);
      await _tap(tester, find.byTooltip('Download trial balance'));
      await _tap(tester, find.byTooltip('Share CSV'));
      expect(tb.files.saved.single.path, '/accounting/export/trial-balance');

      final bs = await _open(tester, path: AccountingRoutes.balanceSheet);
      await _tapText(tester, 'As on 23 Nov 2026');
      await _tapText(tester, 'End of FY 2025-26');
      await _tap(tester, find.byTooltip('Download balance sheet'));
      await _tap(tester, find.byTooltip('Share PDF'));
      expect(bs.files.saved.single.query, {'asOn': '2026-03-31', 'format': 'pdf'});

      final cb = await _open(tester, path: AccountingRoutes.cashBook);
      await _tapText(tester, 'Cash');
      await _tap(tester, find.byTooltip('Download cash and bank book'));
      await _tap(tester, find.byTooltip('Share PDF'));
      expect(cb.files.saved.single.path, '/accounting/export/cash-book');
      expect(cb.files.saved.single.query, {'kind': 'cash', 'format': 'pdf'});
    });

    testWidgets('a download the server refuses shows a plain message and shares nothing', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.trialBalance);
      rig.files.failWith = AppException.fromProblem(403, {'title': 'Forbidden', 'code': 'FORBIDDEN', 'status': 403});
      await _tap(tester, find.byTooltip('Download trial balance'));
      await _tap(tester, find.byTooltip('Share PDF'));
      expect(find.text('Your role does not allow this.'), findsOneWidget);
      expect(rig.share.files, isEmpty);
      expect(rig.opener.opened, isEmpty);
    });
  });

  group('who sees and does what', () {
    testWidgets('without ledger:view every screen says "No access" and the server is never asked', (tester) async {
      final teacher = meWith('teacher', const {});
      for (final path in [
        AccountingRoutes.home,
        AccountingRoutes.trialBalance,
        AccountingRoutes.profitLoss,
        AccountingRoutes.balanceSheet,
        AccountingRoutes.chart,
        AccountingRoutes.cashBook,
        AccountingRoutes.ledger('a-cash'),
      ]) {
        final rig = await _open(tester, path: path, me: teacher);
        expect(find.text('No access'), findsOneWidget, reason: path);
        expect(rig.api.requests, isEmpty, reason: path);
      }
    });

    testWidgets('a principal with ledger:view alone reads everything and has no download', (tester) async {
      final rig = await _open(tester, path: AccountingRoutes.profitLoss, me: meWith('principal', _view));
      expect(find.text('₹16,500'), findsOneWidget);
      expect(find.byIcon(Icons.download_rounded), findsNothing);
      expect(rig.api.requests.where((r) => r.method != 'GET'), isEmpty);
      final ledger = await _open(tester, path: AccountingRoutes.ledger('a-cash'), me: meWith('principal', _view));
      expect(find.byIcon(Icons.download_rounded), findsNothing);
      expect(ledger.api.requests.where((r) => r.method != 'GET'), isEmpty);
    });

    testWidgets('ledger:export adds the download button to every statement', (tester) async {
      for (final path in [AccountingRoutes.trialBalance, AccountingRoutes.profitLoss, AccountingRoutes.balanceSheet, AccountingRoutes.cashBook, AccountingRoutes.ledger('a-cash')]) {
        await _open(tester, path: path);
        expect(find.byIcon(Icons.download_rounded), findsOneWidget, reason: path);
      }
      await _open(tester, path: AccountingRoutes.home);
      expect(find.byIcon(Icons.download_rounded), findsNothing, reason: 'the overview has nothing to download');
    });

    testWidgets('the More tab lists Accounts only with ledger:view', (tester) async {
      Future<void> pumpMore(Me me, Widget screen) async {
        tester.view.physicalSize = const Size(1080, 4800);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(workspaceHarness(FakeServer(), screen, me: me));
        await tester.pumpAndSettle();
      }

      await pumpMore(meWith('principal', _view), const ManagementMoreScreen());
      expect(find.text('Accounts'), findsOneWidget);
      expect(find.textContaining('trial balance'), findsOneWidget);
      await pumpMore(meWith('principal', const {}), const ManagementMoreScreen());
      expect(find.text('Accounts'), findsNothing);
      await pumpMore(meWith('principal', const {'ledger:view': 'own'}), const ManagementMoreScreen());
      expect(find.text('Accounts'), findsNothing, reason: 'the books are school scope only');
      await pumpMore(meWith('teacher', const {}), const TeacherMoreScreen());
      expect(find.text('Accounts'), findsNothing);
    });

    testWidgets('the home card shows the books at a glance to ledger:view and opens the overview', (tester) async {
      await _open(tester, path: '/screen', screen: const AccountingHomeCard());
      expect(find.text('Accounts'), findsOneWidget);
      expect(find.text('Cash and bank'), findsOneWidget);
      expect(find.text('₹8,500'), findsOneWidget);
      expect(find.text('Owed to us'), findsOneWidget);
      expect(find.text('We owe'), findsOneWidget);
      expect(find.text('Surplus'), findsOneWidget);
      expect(find.text('₹16,500'), findsOneWidget);
      expect(find.text('Books balanced'), findsOneWidget);
      expect(find.text('2 not posted'), findsOneWidget);
      await _tapText(tester, 'Open');
      expect(find.text('Income and expenses, FY 2026-27'), findsOneWidget);
    });

    testWidgets('the home card is absent without ledger:view, before the books are set up, and while the books are loading', (tester) async {
      final none = await _open(tester, path: '/screen', screen: const AccountingHomeCard(), me: meWith('principal', const {}));
      expect(find.text('Cash and bank'), findsNothing);
      expect(none.api.requests, isEmpty, reason: 'no permission, no request');
      await _open(tester, path: '/screen', screen: const AccountingHomeCard(), api: accountingApi(setupDone: false));
      expect(find.text('Cash and bank'), findsNothing);
      await _open(tester, path: '/screen', screen: const AccountingHomeCard(), api: accountingApi()..on('GET /accounting/overview', {'title': 'Down', 'code': 'X', 'status': 500}, status: 500));
      expect(find.text('Cash and bank'), findsNothing);
      expect(find.text('Try again'), findsNothing, reason: 'a glance is no place for an error');
    });

    testWidgets('books that do not balance are flagged on the home card too', (tester) async {
      await _open(tester, path: '/screen', screen: const AccountingHomeCard(), api: accountingApi(balanced: false));
      expect(find.text('Books do not balance by ₹10'), findsOneWidget);
    });
  });

  group('live sync', () {
    test('the accounting topic refreshes every accounting provider', () {
      expect(
        realtimeTopicMap['accounting'],
        containsAll([
          accountingOverviewProvider,
          fiscalYearsProvider,
          trialBalanceProvider,
          profitLossProvider,
          balanceSheetProvider,
          chartProvider,
          ledgerProvider,
          cashBookProvider,
          voucherProvider,
        ]),
      );
    });

    testWidgets('a change in the books reaches the screen that is open', (tester) async {
      final api = accountingApi();
      await _open(tester, api: api);
      expect(find.text('₹8,500'), findsOneWidget);
      api.on('GET /accounting/overview', {...overviewJson(), 'cashMinor': 460000});
      applyRealtimeTopics(ProviderScope.containerOf(tester.element(find.byType(Scaffold).first)).read(_refProbe), {'accounting'});
      await _settle(tester);
      expect(find.text('₹9,600'), findsOneWidget);
      expect(find.text('₹8,500'), findsNothing);
    });

    testWidgets('an open ledger keeps the pages that were loaded when it refreshes', (tester) async {
      final api = accountingApi();
      await _open(tester, path: AccountingRoutes.ledger('a-cash'), api: api);
      await _tapText(tester, 'Load more');
      expect(find.text('EXP-2026-0001'), findsOneWidget);
      applyRealtimeTopics(ProviderScope.containerOf(tester.element(find.byType(Scaffold).first)).read(_refProbe), {'accounting'});
      await _settle(tester);
      expect(find.text('EXP-2026-0001'), findsOneWidget, reason: 'two pages are read again, not one');
      expect(find.text('PAY-2026-0001'), findsOneWidget);
    });
  });
}
