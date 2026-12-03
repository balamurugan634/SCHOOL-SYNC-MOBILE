import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/core/providers.dart' show apiClientProvider;
import 'package:schoolsync/core/realtime/topic_map.dart';
import 'package:schoolsync/core/util/file_actions.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/repositories/payroll_files.dart';
import 'package:schoolsync/features/management/payroll/payroll_providers.dart';
import 'package:schoolsync/features/payslips/payslips_providers.dart';
import 'package:schoolsync/router/routes_payroll.dart';

import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/payroll_fixtures.dart';
import 'support/routed_harness.dart';

class _Files extends PayrollFiles {
  _Files(super.api);
  final saved = <String>[];
  bool fail = false;

  @override
  Future<String> save(String apiPath, {required String fileName}) async {
    if (fail) throw const AppException(kind: ErrorKind.network, code: 'NETWORK', message: 'No connection');
    saved.add('$apiPath|$fileName');
    return '/tmp/payroll/$fileName';
  }
}

class _Opener implements FileOpener {
  final opened = <String>[];
  OpenOutcome outcome = OpenOutcome.opened;

  @override
  Future<OpenOutcome> open(String path, {String? mimeType}) async {
    opened.add('$path|$mimeType');
    return outcome;
  }
}

class _Share implements ShareService {
  final files = <String>[];

  @override
  Future<void> shareText(String text, {String? subject, Rect? origin}) async {}

  @override
  Future<void> shareFile(String path, {String? mimeType, String? name, String? subject, Rect? origin}) async => files.add('$path|$mimeType|$subject');
}

class _Rig {
  _Rig(this.api, this.files, this.opener, this.share);
  final FakeApi api;
  final _Files files;
  final _Opener opener;
  final _Share share;
  late GoRouter router;
}

Future<_Rig> _open(WidgetTester tester, FakeApi api, {Me? me, String location = PayrollRoutes.myPayslips, double textScale = 1, Brightness brightness = Brightness.light, double width = 390}) async {
  tester.view.physicalSize = Size(width * 3, 24000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final files = _Files(clientFor(api));
  final rig = _Rig(api, files, _Opener(), _Share());
  await tester.pumpWidget(
    await routedApp(
      api,
      me ?? meWith('teacher', const {'payslips:view': 'own'}),
      routes: payslipRoutes,
      onRouter: (r) => rig.router = r,
      textScale: textScale,
      brightness: brightness,
      overrides: [payrollFilesProvider.overrideWithValue(files), fileOpenerProvider.overrideWithValue(rig.opener), shareServiceProvider.overrideWithValue(rig.share)],
    ),
  );
  unawaited(rig.router.push(location));
  await _settle(tester);
  return rig;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

FakeApi _api({Map<String, dynamic>? page, Map<String, dynamic>? detail}) => FakeApi()
  ..on('GET /payroll/me/payslips', page ?? myPayslipPage([myPayslip(lop: 1.5, paidOn: '2026-11-30'), myPayslip(id: 'ps-oct-2026', month: '2026-10-01', net: 4800000, paidOn: '2026-10-31')]))
  ..on('GET /payroll/me/payslips/ps-nov-2026', detail ?? myPayslipDetail())
  ..on('GET /payroll/me/payslips/ps-oct-2026', myPayslipDetail(id: 'ps-oct-2026', lop: 0, lopSummary: null));

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  group('providers', () {
    test('the first page, then the next one by its cursor', () async {
      final api = FakeApi()
        ..onFn('GET /payroll/me/payslips', (r) => r.query['cursor'] == 'c1' ? (200, myPayslipPage([myPayslip(id: 'ps-sep-2026', month: '2026-09-01')])) : (200, myPayslipPage([myPayslip(), myPayslip(id: 'ps-oct-2026', month: '2026-10-01')], nextCursor: 'c1')));
      final c = containerFor(api);
      addTearDown(c.dispose);
      c.listen(myPayslipsProvider(null), (_, _) {});
      final first = await c.read(myPayslipsProvider(null).future);
      expect(first.items.map((p) => p.id), ['ps-nov-2026', 'ps-oct-2026']);
      expect(first.year, 2026);
      expect(first.yearChoices, [2026, 2025]);
      expect(first.hasMore, isTrue);
      expect(first.cards.count, 2);

      await c.read(myPayslipsProvider(null).notifier).loadMore();
      final all = c.read(myPayslipsProvider(null)).requireValue;
      expect(all.items.map((p) => p.id), ['ps-nov-2026', 'ps-oct-2026', 'ps-sep-2026']);
      expect(all.hasMore, isFalse);
      expect(api.requests.map((r) => r.query['cursor']), [null, 'c1']);
      expect(api.requests.last.query['year'], 2026, reason: 'the next page is for the same year');
    });

    test('a year is asked for by number, and the chips always include the year on show', () async {
      final api = FakeApi()..on('GET /payroll/me/payslips', myPayslipPage(const [], year: 2024, years: const [2026, 2025], count: 0));
      final c = containerFor(api);
      addTearDown(c.dispose);
      c.listen(myPayslipsProvider(2024), (_, _) {});
      final s = await c.read(myPayslipsProvider(2024).future);
      expect(api.requests.single.query['year'], 2024);
      expect(s.items, isEmpty);
      expect(s.yearChoices, [2026, 2025, 2024]);
    });

    test('a failed "load more" keeps what is on screen and can be tried again', () async {
      var fail = true;
      final api = FakeApi()
        ..onFn('GET /payroll/me/payslips', (r) {
          if (r.query['cursor'] == null) return (200, myPayslipPage([myPayslip()], nextCursor: 'c1'));
          if (fail) return (500, {'title': 'Down', 'code': 'X', 'status': 500});
          return (200, myPayslipPage([myPayslip(id: 'ps-oct-2026', month: '2026-10-01')]));
        });
      final c = containerFor(api);
      addTearDown(c.dispose);
      c.listen(myPayslipsProvider(null), (_, _) {});
      await c.read(myPayslipsProvider(null).future);
      final n = c.read(myPayslipsProvider(null).notifier);
      await n.loadMore();
      final failed = c.read(myPayslipsProvider(null)).requireValue;
      expect(failed.items, hasLength(1));
      expect(failed.loadMoreError, isNotNull);
      expect(failed.hasMore, isTrue);
      fail = false;
      await n.loadMore();
      expect(c.read(myPayslipsProvider(null)).requireValue.items, hasLength(2));
    });

    test('one payslip by id, and a payslip that is not mine is an error, not data', () async {
      final api = FakeApi()
        ..on('GET /payroll/me/payslips/ps-nov-2026', myPayslipDetail())
        ..on('GET /payroll/me/payslips/ps-other-1', {'title': 'Payslip not found', 'code': 'NOT_FOUND', 'status': 404}, status: 404);
      // no automatic retry: a refused payslip must stay refused
      final c = ProviderContainer(retry: (_, _) => null, overrides: [apiClientProvider.overrideWithValue(clientFor(api))]);
      addTearDown(c.dispose);
      c.listen(myPayslipProvider('ps-nov-2026'), (_, _) {});
      c.listen(myPayslipProvider('ps-other-1'), (_, _) {});
      expect((await c.read(myPayslipProvider('ps-nov-2026').future)).netMinor, 4567800);
      await expectLater(c.read(myPayslipProvider('ps-other-1').future), throwsA(anything));
    });

    test('live sync: the payroll topic refreshes my payslips and the office\'s payroll screens', () async {
      expect(realtimeTopicMap['payroll'], containsAll([myPayslipsProvider, myPayslipProvider, payrollOverviewProvider, payrollRunProvider, runPayslipsProvider, payslipDetailProvider]));
      final api = _api();
      final c = containerFor(api);
      addTearDown(c.dispose);
      c.listen(myPayslipsProvider(null), (_, _) {});
      await c.read(myPayslipsProvider(null).future);
      expect(api.count('GET', '/payroll/me/payslips'), 1);
      applyRealtimeTopics(c.read(Provider<Ref>((ref) => ref)), {'payroll'});
      await c.read(myPayslipsProvider(null).future);
      expect(api.count('GET', '/payroll/me/payslips'), 2, reason: '"Salary paid" arrives, the open list reads again');
    });
  });

  group('the list', () {
    testWidgets('the year\'s take-home pay, the totals and one card per paid payslip, newest first', (tester) async {
      final rig = await _open(tester, _api());
      expect(find.text('My payslips'), findsWidgets);
      expect(find.text('Take-home pay in 2026'), findsOneWidget);
      expect(find.text('₹91,356'), findsOneWidget, reason: 'money is paise on the wire, rupees on screen');
      expect(find.text('2 payslips paid'), findsOneWidget);
      expect(find.text('Gross pay'), findsOneWidget);
      expect(find.text('₹1,00,000'), findsOneWidget);
      expect(find.text('Loss of pay'), findsOneWidget);
      expect(find.text('1.5 days'), findsOneWidget);
      final nov = tester.getTopLeft(find.text('November 2026')).dy;
      final oct = tester.getTopLeft(find.text('October 2026')).dy;
      expect(nov, lessThan(oct), reason: 'newest month first');
      expect(find.text('Paid 30 Nov 2026  ·  Bank transfer'), findsOneWidget);
      expect(find.text('₹45,678'), findsOneWidget);
      expect(find.text('1.5 days loss of pay'), findsOneWidget);
      expect(rig.api.requests.single.query.containsKey('year'), isFalse, reason: 'no year = the school\'s current year');
      expect(tester.takeException(), isNull);
    });

    testWidgets('year chips ask the server for that year', (tester) async {
      final api = _api();
      api.onFn('GET /payroll/me/payslips', (r) => (200, r.query['year'] == 2025 ? myPayslipPage([myPayslip(id: 'ps-dec-2025', month: '2025-12-01', paidOn: '2025-12-31')], year: 2025, count: 1, net: 4000000) : myPayslipPage([myPayslip()])));
      await _open(tester, api);
      await tester.tap(find.text('2025'));
      await _settle(tester);
      expect(api.requests.last.query['year'], 2025);
      expect(find.text('Take-home pay in 2025'), findsOneWidget);
      expect(find.text('December 2025'), findsOneWidget);
      expect(find.text('November 2026'), findsNothing);
    });

    testWidgets('a year with no payslip says so and points to the other years', (tester) async {
      final api = _api(page: myPayslipPage(const [], count: 0));
      await _open(tester, api);
      expect(find.text('No payslips in 2026'), findsOneWidget);
      expect(find.text('Choose another year to see the payslips of that year.'), findsOneWidget);
    });

    testWidgets('someone who has never been paid sees a calm empty state', (tester) async {
      await _open(tester, _api(page: myPayslipPage(const [], years: const [], count: 0)));
      expect(find.text('No payslips yet'), findsOneWidget);
      expect(find.textContaining('appear here after your salary is paid'), findsOneWidget);
      expect(find.text('Take-home pay in 2026'), findsNothing);
    });

    testWidgets('a failed load shows Try again, and trying again works', (tester) async {
      var fail = true;
      final api = FakeApi()..onFn('GET /payroll/me/payslips', (r) => fail ? (500, {'title': 'Down', 'code': 'X', 'status': 500}) : (200, myPayslipPage([myPayslip()])));
      await _open(tester, api);
      expect(find.text('Try again'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect(find.text('November 2026'), findsOneWidget);
    });

    testWidgets('without payslips:view it is "No access" and nothing is asked of the server', (tester) async {
      final rig = await _open(tester, _api(), me: meWith('teacher', const {}));
      expect(find.text('No access'), findsOneWidget);
      expect(rig.api.requests.where((r) => r.path.startsWith('/payroll')), isEmpty);
    });

    testWidgets('"Load more" appears while there is another page', (tester) async {
      final api = FakeApi()
        ..onFn('GET /payroll/me/payslips', (r) => r.query['cursor'] == null ? (200, myPayslipPage([myPayslip()], nextCursor: 'c1')) : (200, myPayslipPage([myPayslip(id: 'ps-oct-2026', month: '2026-10-01')])));
      await _open(tester, api);
      expect(find.text('Load more'), findsOneWidget);
      await tester.tap(find.text('Load more'));
      await _settle(tester);
      expect(find.text('October 2026'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
    });

    testWidgets('fits a 360 px phone at 200% text and in the dark theme', (tester) async {
      await _open(tester, _api(), textScale: 2, width: 360);
      expect(tester.takeException(), isNull);
      await _open(tester, _api(), brightness: Brightness.dark);
      expect(find.text('November 2026'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('one payslip', () {
    testWidgets('tapping a payslip opens it with earnings, deductions, days and how it was paid', (tester) async {
      final rig = await _open(tester, _api());
      await tester.tap(find.text('November 2026'));
      await _settle(tester);
      expect(GoRouter.of(tester.element(find.text('Net pay, November 2026'))).state.uri.path, '/payroll/me/payslips/ps-nov-2026');
      expect(rig.api.count('GET', '/payroll/me/payslips/ps-nov-2026'), 1);
      expect(find.text('Net pay, November 2026'), findsOneWidget);
      expect(find.text('Paid on 30 Nov 2026'), findsOneWidget);
      // employee
      expect(find.text('Sunita Verma'), findsOneWidget);
      expect(find.text('EMP-014'), findsOneWidget);
      // earnings and deductions, each with its total
      for (final line in ['Basic', 'House rent allowance', 'Festival bonus', 'Provident fund', 'Professional tax', 'Advance recovery']) {
        expect(find.text(line), findsOneWidget, reason: line);
      }
      expect(find.text('₹35,000'), findsOneWidget);
      expect(find.text('One-time adjustment'), findsOneWidget);
      expect(find.text('Added to this payslip by the office'), findsOneWidget);
      expect(find.text('Gross pay'), findsOneWidget);
      expect(find.text('₹50,000'), findsWidgets);
      expect(find.text('Total deductions'), findsOneWidget);
      expect(find.text('₹4,322'), findsWidgets);
      expect(find.text('Net pay'), findsOneWidget);
      expect(find.text('₹45,678'), findsWidgets);
      // days and loss of pay
      expect(find.text('Working days in the month'), findsOneWidget);
      expect(find.text('Paid days'), findsOneWidget);
      expect(find.text('23.5'), findsOneWidget);
      expect(find.text('2.5 days'), findsWidgets);
      expect(find.text('Absent'), findsOneWidget);
      expect(find.text('Unpaid leave'), findsOneWidget);
      // payment: the bank account is only its last four digits
      expect(find.text('Bank transfer'), findsOneWidget);
      expect(find.text('HDFC Bank, account ending 4321'), findsOneWidget);
      expect(find.text('UTR-77120'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a month without loss of pay says "None"', (tester) async {
      await _open(tester, _api(), location: PayrollRoutes.myPayslip('ps-oct-2026'));
      expect(find.text('Loss of pay'), findsOneWidget);
      expect(find.text('None'), findsOneWidget);
      expect(find.text('Absent'), findsNothing);
    });

    testWidgets('Download opens the PDF with the system viewer; Share hands it to the share sheet', (tester) async {
      final rig = await _open(tester, _api(), location: PayrollRoutes.myPayslip('ps-nov-2026'));
      await tester.tap(find.text('Download payslip'));
      await _settle(tester);
      expect(rig.files.saved, ['/payroll/me/payslips/ps-nov-2026/pdf|payslip-2026-11.pdf']);
      expect(rig.opener.opened, ['/tmp/payroll/payslip-2026-11.pdf|application/pdf']);
      expect(rig.share.files, isEmpty);

      await tester.tap(find.text('Share PDF'));
      await _settle(tester);
      expect(rig.share.files, ['/tmp/payroll/payslip-2026-11.pdf|application/pdf|Payslip November 2026']);
    });

    testWidgets('with no PDF viewer on the phone the person is offered the share sheet', (tester) async {
      final rig = await _open(tester, _api(), location: PayrollRoutes.myPayslip('ps-nov-2026'));
      rig.opener.outcome = OpenOutcome.noApp;
      await tester.tap(find.text('Download payslip'));
      await _settle(tester);
      expect(find.textContaining('No app on this phone can open this file'), findsOneWidget);
      await tester.tap(find.text('Share'));
      await _settle(tester);
      expect(rig.share.files, hasLength(1));
    });

    testWidgets('a failed download is explained, and the buttons work again', (tester) async {
      final rig = await _open(tester, _api(), location: PayrollRoutes.myPayslip('ps-nov-2026'));
      rig.files.fail = true;
      await tester.tap(find.text('Download payslip'));
      await _settle(tester);
      expect(find.textContaining('You are offline'), findsOneWidget);
      expect(rig.opener.opened, isEmpty);
      expect(tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed, isNotNull);
    });

    testWidgets('a payslip that is not found is a calm error', (tester) async {
      final api = _api()..on('GET /payroll/me/payslips/ps-other-001', {'title': 'Payslip not found', 'code': 'NOT_FOUND', 'status': 404}, status: 404);
      await _open(tester, api, location: PayrollRoutes.myPayslip('ps-other-001'));
      expect(find.text('Not found'), findsOneWidget);
      expect(find.text('Net pay'), findsNothing);
    });

    testWidgets('fits 360 px at 200% text', (tester) async {
      await _open(tester, _api(), location: PayrollRoutes.myPayslip('ps-nov-2026'), textScale: 2, width: 360);
      expect(find.text('Download payslip'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
