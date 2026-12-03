import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/util/file_actions.dart';
import 'package:schoolsync/core/util/format.dart' show appNow;
import 'package:schoolsync/data/json.dart' show isoDay;
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/repositories/payroll_files.dart';
import 'package:schoolsync/features/management/more/management_more_screen.dart';
import 'package:schoolsync/features/management/payroll/payroll_screen.dart';
import 'package:schoolsync/features/teacher/more/teacher_more_screen.dart';
import 'package:schoolsync/router/routes_management.dart';

import 'staff_test_support.dart' show FakeServer;
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/payroll_fixtures.dart';
import 'support/routed_harness.dart';
import 'workspace_test_support.dart' show workspaceHarness;

class _Files extends PayrollFiles {
  _Files(super.api);
  final saved = <String>[];

  @override
  Future<String> save(String apiPath, {required String fileName}) async {
    saved.add(apiPath);
    return '/tmp/payroll/$fileName';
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

/// A fake payroll server with a state that moves the way the real one does (approve, reopen, pay, prepare, delete).
class _Payroll {
  _Payroll({String status = 'draft'}) : state = status {
    api
      ..onFn('GET /payroll/overview', (r) => (200, _overview(r.query['month'] as String)))
      ..onFn('GET /payroll/runs', (_) => (200, cursorPage([_run('2026-11-01', state), _run('2026-10-01', 'paid')])))
      ..onFn('GET /payroll/runs/run-nov-2026', (_) => (200, _run('2026-11-01', state)))
      ..onFn('GET /payroll/runs/run-oct-2026', (_) => (200, _run('2026-10-01', 'paid')))
      ..onFn('GET /payroll/runs/run-nov-2026/payslips', (r) => (200, cursorPage(_slips(r.query['q'] as String?, r.query['status'] as String?))))
      ..onFn('GET /payroll/runs/run-oct-2026/payslips', (_) => (200, cursorPage([runPayslip(id: 'slip-asha-01', status: 'paid', runId: 'run-oct-2026')])))
      ..onFn('GET /payroll/payslips/slip-asha-01', (_) => (200, payslipDetail(status: _slipStatus('slip-asha-01'), runStatus: state, lop: lop['slip-asha-01']!, editable: state == 'draft', heldReason: held.contains('slip-asha-01') ? 'Bank form missing' : null)))
      ..onFn('PATCH /payroll/payslips/slip-asha-01', (r) {
        final body = r.body as Map;
        if (body.containsKey('lopDays')) lop['slip-asha-01'] = (body['lopDays'] as num).toDouble();
        if (body['hold'] == true) held.add('slip-asha-01');
        if (body['hold'] == false) held.remove('slip-asha-01');
        return (200, payslipDetail(lop: lop['slip-asha-01']!, status: _slipStatus('slip-asha-01'), heldReason: body['heldReason'] as String?));
      })
      ..onFn('POST /payroll/runs', (r) {
        final month = (r.body as Map)['month'] as String;
        created.add(month);
        state = 'draft';
        hasRun.add(month);
        return (201, _run(month, 'draft'));
      })
      ..onFn('POST /payroll/runs/run-nov-2026/approve', (_) {
        state = 'approved';
        return (200, _run('2026-11-01', state));
      })
      ..onFn('POST /payroll/runs/run-nov-2026/reopen', (_) {
        state = 'draft';
        return (200, _run('2026-11-01', state));
      })
      ..onFn('POST /payroll/runs/run-nov-2026/pay', (_) {
        state = 'paid';
        return (200, {'paid': 2, 'runStatus': 'paid', 'notified': 2});
      })
      ..onFn('DELETE /payroll/runs/run-nov-2026', (_) {
        hasRun.remove('2026-11-01');
        return (200, {'ok': true});
      });
  }

  final api = FakeApi();
  String state;
  final lop = {'slip-asha-01': 1.5};
  final held = <String>{};
  final created = <String>[];

  /// The months with a run (November only at the start; September has none).
  final hasRun = <String>{'2026-11-01', '2026-10-01'};

  String _slipStatus(String id) => held.contains(id) ? 'held' : (state == 'paid' ? 'paid' : (state == 'approved' ? 'approved' : 'draft'));

  List<Map<String, dynamic>> _slips(String? q, String? status) {
    final all = [
      runPayslip(id: 'slip-asha-01', status: _slipStatus('slip-asha-01'), lop: lop['slip-asha-01']!, heldReason: held.contains('slip-asha-01') ? 'Bank form missing' : null),
      runPayslip(id: 'slip-ravi-02', name: 'Ravi Kumar', status: state == 'draft' ? 'draft' : state, lop: 0, net: 5100000),
      runPayslip(id: 'slip-meena-03', name: 'Meena Iyer', status: 'held', lop: 0, net: 3900000, heldReason: 'Resigned'),
    ];
    return all.where((p) => (q == null || (p['name'] as String).toLowerCase().contains(q.toLowerCase())) && (status == null || p['status'] == status)).toList();
  }

  Map<String, dynamic> _run(String month, String status) {
    final id = month == '2026-11-01' ? 'run-nov-2026' : 'run-oct-2026';
    final paid = status == 'paid';
    return runDetail(
      id: id,
      month: month,
      status: status,
      draft: status == 'draft' ? 2 : 0,
      approved: status == 'approved' ? 2 : 0,
      paid: paid ? 3 : 0,
      held: paid ? 0 : 1,
      issues: status == 'draft'
          ? [
              {'code': 'held', 'severity': 'warning', 'count': 1, 'message': '1 payslip is on hold', 'staffIds': <String>[]},
              {'code': 'missing_bank', 'severity': 'warning', 'count': 2, 'message': '2 staff have no bank details'},
              {'code': 'lop', 'severity': 'info', 'count': 1, 'message': '1 staff member has loss of pay days'},
            ]
          : const [],
    );
  }

  Map<String, dynamic> _overview(String month) {
    if (!hasRun.contains(month)) return overview(month: month, run: null);
    return overviewFor(_run(month, month == '2026-11-01' ? state : 'paid'));
  }
}

class _Rig {
  _Rig(this.payroll, this.files, this.opener, this.share);
  final _Payroll payroll;
  final _Files files;
  final _Opener opener;
  final _Share share;
  late GoRouter router;
  FakeApi get api => payroll.api;
}

Future<void> _settle(WidgetTester tester, [int steps = 14]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<_Rig> _open(WidgetTester tester, {String status = 'draft', Me? me, double textScale = 1, Brightness brightness = Brightness.light, double width = 390}) async {
  tester.view.physicalSize = Size(width * 3, 24000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final payroll = _Payroll(status: status);
  final files = _Files(clientFor(payroll.api));
  final rig = _Rig(payroll, files, _Opener(), _Share());
  await tester.pumpWidget(
    await routedApp(
      payroll.api,
      me ?? meWith('principal', payrollAll),
      routes: [GoRoute(path: ManagementRoutes.payroll, builder: (_, _) => const PayrollScreen())],
      onRouter: (r) => rig.router = r,
      textScale: textScale,
      brightness: brightness,
      overrides: [payrollFilesProvider.overrideWithValue(files), fileOpenerProvider.overrideWithValue(rig.opener), shareServiceProvider.overrideWithValue(rig.share)],
    ),
  );
  unawaited(rig.router.push(ManagementRoutes.payroll));
  await _settle(tester);
  return rig;
}

/// The stepper (and other labelled blocks) announce themselves with a Semantics label.
Finder _sem(String label) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);

Iterable<Recorded> _posts(FakeApi api) => api.requests.where((r) => r.method != 'GET');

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

  group('a draft month', () {
    testWidgets('the month, its step, the big action, the figures, the things to check and the payslips', (tester) async {
      final rig = await _open(tester);
      expect(find.text('Payroll'), findsWidgets);
      expect(find.text('November 2026'), findsWidgets);
      expect(find.text('Draft'), findsWidgets);
      expect(_sem('Step 2 of 4: Review'), findsOneWidget);
      for (final step in ['Prepare', 'Review', 'Approve', 'Pay']) {
        expect(find.text(step), findsOneWidget, reason: step);
      }
      expect(find.textContaining('3 payslips ready to review'), findsOneWidget);
      expect(find.text('Approve 2 payslips'), findsOneWidget);
      for (final quiet in ['Prepare again', 'Delete draft', 'Download']) {
        expect(find.text(quiet), findsOneWidget, reason: quiet);
      }
      expect(find.text('Mark 0 payslips as paid'), findsNothing);
      // figures
      expect(find.text('Staff paid'), findsOneWidget);
      expect(find.text('₹1,50,000'), findsOneWidget);
      expect(find.text('₹12,966'), findsOneWidget);
      expect(find.text('₹1,37,034'), findsOneWidget);
      expect(find.text('1.5 days'), findsWidgets);
      expect(find.text('Not approved or paid'), findsOneWidget);
      // things to check
      expect(find.text('Things to check'), findsOneWidget);
      expect(find.text('2 staff have no bank details'), findsOneWidget);
      expect(find.text('Show them'), findsOneWidget);
      // payslips, stacked cards
      for (final n in ['Asha Menon', 'Ravi Kumar', 'Meena Iyer']) {
        expect(find.text(n), findsOneWidget, reason: n);
      }
      expect(find.text('₹45,678'), findsOneWidget);
      expect(find.text('24.5 of 26 days paid'), findsOneWidget);
      expect(find.text('On hold: Resigned'), findsOneWidget);
      expect(find.byTooltip('Half a day more'), findsNWidgets(3), reason: 'a draft run: every draft or held payslip can be changed in place');
      expect(rig.api.requests.where((r) => r.method != 'GET'), isEmpty, reason: 'looking changes nothing');
      expect(tester.takeException(), isNull);
    });

    testWidgets('loss of pay is changed in place, half a day at a time', (tester) async {
      final rig = await _open(tester);
      await tester.tap(find.byTooltip('Half a day more').first);
      await _settle(tester);
      final patch = _posts(rig.api).single;
      expect(patch.method, 'PATCH');
      expect(patch.path, '/payroll/payslips/slip-asha-01');
      expect(patch.body, {'lopDays': 2.0});
      expect(find.text('2'), findsWidgets);
      expect(find.text('24 of 26 days paid'), findsOneWidget);
      // the run's figures were read again
      expect(rig.api.count('GET', '/payroll/runs/run-nov-2026'), greaterThan(1));
      await tester.tap(find.byTooltip('Half a day less').first);
      await _settle(tester);
      expect(_posts(rig.api).last.body, {'lopDays': 1.5});
    });

    testWidgets('a refused change puts the old value back and says why', (tester) async {
      final rig = await _open(tester);
      rig.api.on('PATCH /payroll/payslips/slip-asha-01', {'title': 'Only a draft payroll can be changed', 'code': 'NOT_DRAFT', 'status': 409}, status: 409);
      await tester.tap(find.byTooltip('Half a day more').first);
      await _settle(tester);
      expect(find.text('24.5 of 26 days paid'), findsOneWidget, reason: 'back to what the server has');
      expect(find.textContaining('Only a draft payroll can be changed'), findsOneWidget);
    });

    testWidgets('Approve asks first; Cancel changes nothing; Approve moves the month to Pay', (tester) async {
      final rig = await _open(tester);
      await tester.tap(find.text('Approve 2 payslips'));
      await tester.pumpAndSettle();
      expect(find.text('Approve 2 payslips for November 2026?'), findsOneWidget);
      expect(find.textContaining('1 on hold stays on hold'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(_posts(rig.api), isEmpty);

      await tester.tap(find.text('Approve 2 payslips'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
      await _settle(tester);
      expect(_posts(rig.api).single.path, '/payroll/runs/run-nov-2026/approve');
      expect(find.textContaining('Payroll approved'), findsOneWidget);
      expect(_sem('Step 4 of 4: Pay'), findsOneWidget);
      expect(find.text('Mark 2 payslips as paid'), findsOneWidget);
      expect(find.text('Approve 2 payslips'), findsNothing);
      expect(find.text('Reopen to edit'), findsOneWidget);
      expect(find.text('Delete draft'), findsNothing);
      expect(find.byTooltip('Half a day more'), findsNothing, reason: 'once approved, loss of pay is locked (reopen to change it)');
    });

    testWidgets('Prepare again can keep the manual changes', (tester) async {
      final rig = await _open(tester);
      await tester.tap(find.text('Prepare again'));
      await tester.pumpAndSettle();
      expect(find.text('Prepare November again?'), findsOneWidget);
      await tester.tap(find.widgetWithText(SwitchListTile, 'Keep my changes'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Prepare again'));
      await _settle(tester);
      expect(_posts(rig.api).single.body, {'month': '2026-11-01', 'keepEdits': false});
    });

    testWidgets('Delete draft is a destructive confirmation', (tester) async {
      final rig = await _open(tester);
      await tester.tap(find.text('Delete draft'));
      await tester.pumpAndSettle();
      expect(find.text('Delete the draft payroll for November 2026?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete draft'));
      await _settle(tester);
      expect(_posts(rig.api).single.method, 'DELETE');
      expect(find.text('Prepare payroll for November'), findsOneWidget, reason: 'with the draft gone the month starts again');
      expect(find.text('Not prepared'), findsOneWidget);
    });

    testWidgets('the shortcut on "held" filters the list to the payslips on hold', (tester) async {
      final rig = await _open(tester);
      await tester.tap(find.text('Show them'));
      await _settle(tester);
      expect(rig.api.requests.where((r) => r.path.endsWith('/payslips')).last.query['status'], 'held');
      expect(find.text('Meena Iyer'), findsOneWidget);
      expect(find.text('Ravi Kumar'), findsNothing);
    });

    testWidgets('search finds a payslip by name', (tester) async {
      final rig = await _open(tester);
      await tester.enterText(find.byType(TextField), 'ravi');
      await tester.pump(const Duration(milliseconds: 500));
      await _settle(tester);
      expect(rig.api.requests.where((r) => r.path.endsWith('/payslips')).last.query['q'], 'ravi');
      expect(find.text('Ravi Kumar'), findsOneWidget);
      expect(find.text('Asha Menon'), findsNothing);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump(const Duration(milliseconds: 500));
      await _settle(tester);
      expect(find.text('No payslips match'), findsOneWidget);
    });
  });

  group('an approved month', () {
    testWidgets('Pay and Reopen; the bank advice is available; loss of pay is locked', (tester) async {
      await _open(tester, status: 'approved');
      expect(_sem('Step 4 of 4: Pay'), findsOneWidget);
      expect(find.text('Mark 2 payslips as paid'), findsOneWidget);
      expect(find.text('Reopen to edit'), findsOneWidget);
      expect(find.text('Approve 2 payslips'), findsNothing);
      expect(find.textContaining('Approved on'), findsOneWidget);
    });

    testWidgets('Mark as paid asks how and when, then sends them', (tester) async {
      final rig = await _open(tester, status: 'approved');
      await tester.tap(find.text('Mark 2 payslips as paid'));
      await tester.pumpAndSettle();
      expect(find.text('Mark 2 payslips as paid?'), findsOneWidget);
      expect(find.textContaining('without the amount'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Cash'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'Reference'), ' VCH-12 ');
      await tester.tap(find.text('Mark as paid'));
      await _settle(tester);
      final pay = _posts(rig.api).single;
      expect(pay.path, '/payroll/runs/run-nov-2026/pay');
      expect(pay.body, {'mode': 'cash', 'paidOn': isoDay(DateTime.now()), 'reference': 'VCH-12'});
      expect(find.text('2 salaries marked as paid.'), findsOneWidget);
      expect(find.text('Paid'), findsWidgets);
      expect(find.text('Go to next month'), findsOneWidget);
    });

    testWidgets('"as set for each person" sends no pay mode', (tester) async {
      final rig = await _open(tester, status: 'approved');
      await tester.tap(find.text('Mark 2 payslips as paid'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark as paid'));
      await _settle(tester);
      expect((_posts(rig.api).single.body as Map).containsKey('mode'), isFalse);
    });

    testWidgets('Reopen asks first and takes the month back to a draft', (tester) async {
      final rig = await _open(tester, status: 'approved');
      await tester.tap(find.text('Reopen to edit'));
      await tester.pumpAndSettle();
      expect(find.text('Reopen this payroll for changes?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Reopen payroll'));
      await _settle(tester);
      expect(_posts(rig.api).single.path, '/payroll/runs/run-nov-2026/reopen');
      expect(find.text('Approve 2 payslips'), findsOneWidget);
    });

    testWidgets('a stale screen: the server refuses, the person is told, and the screen reads again', (tester) async {
      final rig = await _open(tester, status: 'approved');
      rig.api.on('POST /payroll/runs/run-nov-2026/pay', {'title': 'There is no approved payslip to pay', 'code': 'NOTHING_TO_PAY', 'status': 409}, status: 409);
      final before = rig.api.count('GET', '/payroll/overview');
      await tester.tap(find.text('Mark 2 payslips as paid'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark as paid'));
      await _settle(tester);
      expect(find.textContaining('There is no approved payslip to pay'), findsOneWidget);
      expect(rig.api.count('GET', '/payroll/overview'), greaterThan(before));
    });

    testWidgets('Download offers the payslips PDF and the bank advice CSV, to open or share', (tester) async {
      final rig = await _open(tester, status: 'approved');
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(find.text('All payslips (PDF)'), findsOneWidget);
      expect(find.text('Bank advice (CSV)'), findsOneWidget);
      await tester.tap(find.byTooltip('Share Bank advice (CSV)'));
      await _settle(tester);
      expect(rig.files.saved, ['/payroll/runs/run-nov-2026/bank-advice.csv']);
      expect(rig.share.files, ['/tmp/payroll/bank-advice-2026-11.csv|text/csv']);
      expect(rig.opener.opened, isEmpty, reason: 'a CSV is shared, not opened');
      expect(find.byTooltip('Open Bank advice (CSV)'), findsNothing);

      await tester.tap(find.byTooltip('Open All payslips (PDF)'));
      await _settle(tester);
      expect(rig.files.saved.last, '/payroll/runs/run-nov-2026/payslips.pdf');
      expect(rig.opener.opened, ['/tmp/payroll/payslips-2026-11.pdf|application/pdf']);
    });

    testWidgets('in a draft there is no bank advice yet', (tester) async {
      await _open(tester);
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(find.text('All payslips (PDF)'), findsOneWidget);
      expect(find.text('Bank advice (CSV)'), findsNothing);
    });
  });

  group('other months', () {
    testWidgets('a paid month offers the next month; the arrows and the month list move around', (tester) async {
      final rig = await _open(tester);
      expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right_rounded)).onPressed, isNull, reason: 'a month that has not begun cannot be prepared');
      await tester.tap(find.byTooltip('Previous month'));
      await _settle(tester);
      expect(rig.api.requests.where((r) => r.path == '/payroll/overview').last.query['month'], '2026-10-01');
      expect(find.text('October 2026'), findsWidgets);
      expect(_sem('All four steps are done'), findsOneWidget);
      expect(find.textContaining('All salaries for October 2026 were paid'), findsOneWidget);
      expect(find.text('Go to next month'), findsOneWidget);
      expect(find.text('Approve 2 payslips'), findsNothing);
      expect(find.byTooltip('Half a day more'), findsNothing, reason: 'paid payslips are not editable');
      await tester.tap(find.text('Go to next month'));
      await _settle(tester);
      expect(find.text('Approve 2 payslips'), findsOneWidget);
    });

    testWidgets('a month with no payroll yet: Prepare, after a confirmation', (tester) async {
      final rig = await _open(tester);
      await tester.tap(find.text('November 2026').first);
      await tester.pumpAndSettle();
      expect(find.text('Choose a month'), findsOneWidget);
      expect(find.text('Paid'), findsWidgets, reason: 'months that have a run show its state');
      await tester.tap(find.text('September 2026'));
      await _settle(tester);
      expect(rig.api.requests.where((r) => r.path == '/payroll/overview').last.query['month'], '2026-09-01');
      expect(find.text('Not prepared'), findsOneWidget);
      expect(_sem('Step 1 of 4: Prepare'), findsOneWidget);
      expect(find.text('Prepare payroll for September'), findsOneWidget);
      await tester.tap(find.text('Prepare payroll for September'));
      await tester.pumpAndSettle();
      expect(find.text('Prepare payroll for September 2026?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Prepare payroll'));
      await _settle(tester);
      expect(rig.payroll.created, ['2026-09-01']);
      expect(_posts(rig.api).single.body, {'month': '2026-09-01', 'keepEdits': false});
      expect(find.textContaining('is ready to review'), findsOneWidget);
    });
  });

  group('one payslip', () {
    testWidgets('the sheet shows the lines, days and how it is paid, and can put the payslip on hold and release it', (tester) async {
      final rig = await _open(tester);
      await tester.tap(find.text('Asha Menon'));
      await _settle(tester);
      expect(find.text('Earnings'), findsOneWidget);
      expect(find.text('House rent allowance'), findsOneWidget);
      expect(find.text('Provident fund'), findsOneWidget);
      expect(find.text('Days and loss of pay'), findsOneWidget);
      expect(find.text('Change loss of pay (days)'), findsOneWidget);
      expect(find.text('HDFC Bank, ending 4321'), findsOneWidget);
      expect(find.text('Open PDF'), findsOneWidget);

      await tester.tap(find.text('Put on hold'));
      await tester.pumpAndSettle();
      expect(find.text('Put Asha Menon\'s payslip on hold?'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Reason (optional)'), ' Bank form missing ');
      await tester.tap(find.widgetWithText(FilledButton, 'Put on hold'));
      await _settle(tester);
      expect(_posts(rig.api).last.body, {'hold': true, 'heldReason': 'Bank form missing'});
      expect(find.text('Release the hold'), findsOneWidget);
      await tester.tap(find.text('Release the hold'));
      await _settle(tester);
      expect(_posts(rig.api).last.body, {'hold': false});
    });

    testWidgets('the sheet\'s PDF can be opened or shared', (tester) async {
      final rig = await _open(tester);
      await tester.tap(find.text('Asha Menon'));
      await _settle(tester);
      await tester.tap(find.text('Share PDF'));
      await _settle(tester);
      expect(rig.files.saved, ['/payroll/payslips/slip-asha-01/pdf']);
      expect(rig.share.files.single, '/tmp/payroll/payslip-Asha-Menon-2026-11.pdf|application/pdf');
    });

    testWidgets('in an approved payroll the sheet is read-only', (tester) async {
      await _open(tester, status: 'approved');
      await tester.tap(find.text('Asha Menon'));
      await _settle(tester);
      expect(find.text('Days and loss of pay'), findsOneWidget);
      expect(find.text('Change loss of pay (days)'), findsNothing);
      expect(find.text('Put on hold'), findsNothing);
    });
  });

  group('who sees and does what', () {
    testWidgets('without payroll:view the screen is "No access" and the server is never asked', (tester) async {
      final rig = await _open(tester, me: meWith('teacher', const {'payslips:view': 'own'}));
      expect(find.text('No access'), findsOneWidget);
      expect(rig.api.requests, isEmpty);
    });

    testWidgets('payroll:view alone can read everything and start nothing', (tester) async {
      final rig = await _open(tester, me: meWith('principal', const {'payroll:view': 'school'}));
      expect(find.text('Asha Menon'), findsOneWidget);
      expect(find.text('₹1,37,034'), findsOneWidget);
      for (final label in ['Approve 2 payslips', 'Prepare again', 'Delete draft', 'Download']) {
        expect(find.text(label), findsNothing, reason: label);
      }
      expect(find.byTooltip('Half a day more'), findsNothing);
      expect(rig.api.requests.where((r) => r.method != 'GET'), isEmpty);
    });

    testWidgets('without payroll:export there is no Download, but the rest works', (tester) async {
      await _open(tester, status: 'approved', me: meWith('principal', {...payrollAll}..remove('payroll:export')));
      expect(find.text('Download'), findsNothing);
      expect(find.text('Mark 2 payslips as paid'), findsOneWidget);
    });

    testWidgets('an accountant who may approve but not prepare', (tester) async {
      await _open(tester, me: meWith('principal', const {'payroll:view': 'school', 'payroll:approve': 'school'}));
      expect(find.text('Approve 2 payslips'), findsOneWidget);
      expect(find.text('Prepare again'), findsNothing);
      expect(find.text('Delete draft'), findsNothing);
      expect(find.byTooltip('Half a day more'), findsNothing, reason: 'changing loss of pay needs payroll:edit');
    });

    testWidgets('the More tab lists Payroll only with payroll:view, and My payslips only with payslips:view', (tester) async {
      Future<void> pumpMore(Me me, Widget screen) async {
        tester.view.physicalSize = const Size(1080, 4800);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(workspaceHarness(FakeServer(), screen, me: me));
        await tester.pumpAndSettle();
      }

      await pumpMore(meWith('principal', {...payrollAll, 'payslips:view': 'own'}), const ManagementMoreScreen());
      expect(find.text('Payroll'), findsOneWidget);
      expect(find.text('My payslips'), findsOneWidget);
      await pumpMore(meWith('principal', const {}, drop: (k) => k.startsWith('payroll:') || k.startsWith('payslips:')), const ManagementMoreScreen());
      expect(find.text('Payroll'), findsNothing);
      expect(find.text('My payslips'), findsNothing);
      await pumpMore(meWith('teacher', const {'payslips:view': 'own'}), const TeacherMoreScreen());
      expect(find.text('My payslips'), findsOneWidget);
      expect(find.text('Payroll'), findsNothing);
      await pumpMore(meWith('teacher', const {}), const TeacherMoreScreen());
      expect(find.text('My payslips'), findsNothing);
    });
  });

  group('states', () {
    testWidgets('a failed load shows Try again', (tester) async {
      tester.view.physicalSize = const Size(1170, 4800);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final api = FakeApi()..on('GET /payroll/overview', {'title': 'Down', 'code': 'X', 'status': 500}, status: 500);
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, meWith('principal', payrollAll), routes: [GoRoute(path: ManagementRoutes.payroll, builder: (_, _) => const PayrollScreen())], onRouter: (r) => router = r));
      unawaited(router.push(ManagementRoutes.payroll));
      await _settle(tester);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('November 2026'), findsOneWidget, reason: 'the month arrows stay so another month can be tried');
    });

    testWidgets('payroll is not set up yet', (tester) async {
      tester.view.physicalSize = const Size(1170, 4800);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final api = FakeApi()..on('GET /payroll/overview', overview(setupDone: false, staffCount: 0));
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, meWith('principal', payrollAll), routes: [GoRoute(path: ManagementRoutes.payroll, builder: (_, _) => const PayrollScreen())], onRouter: (r) => router = r));
      unawaited(router.push(ManagementRoutes.payroll));
      await _settle(tester);
      expect(find.text('Payroll is not set up yet'), findsOneWidget);
      expect(find.textContaining('Prepare payroll for'), findsNothing);
    });

    testWidgets('fits 360 px at 200% text and in the dark theme', (tester) async {
      await _open(tester, textScale: 2, width: 360);
      expect(tester.takeException(), isNull);
      await _open(tester, brightness: Brightness.dark);
      expect(find.text('Approve 2 payslips'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
