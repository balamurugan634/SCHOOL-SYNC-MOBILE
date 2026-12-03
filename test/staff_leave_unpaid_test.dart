import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/features/workspace/workspace.dart' show MeterBar;
import 'package:schoolsync/data/json.dart' show isoDay;
import 'package:schoolsync/features/workspace/me/my_leave_screen.dart';

import 'staff_test_support.dart';
import 'support/fonts.dart';
import 'workspace_test_support.dart';

Map<String, dynamic> _balance({bool withLossOfPay = true}) => {
  'staffId': 'st',
  'academicYear': '2026-27',
  'yearStart': '2026-04-01',
  'yearEnd': '2027-03-31',
  'byType': [
    {'leaveType': 'casual', 'approvedDays': 3, 'pendingDays': 1, 'allowanceDays': 12, 'remainingDays': 9, 'unpaidDays': 0, 'pendingUnpaidDays': 0},
    {'leaveType': 'sick', 'approvedDays': 12, 'pendingDays': 0, 'allowanceDays': 10, 'remainingDays': 0, 'unpaidDays': 2, 'pendingUnpaidDays': 0},
    {'leaveType': 'unpaid', 'approvedDays': 2, 'pendingDays': 0, 'allowanceDays': null, 'remainingDays': null, 'unpaidDays': 2, 'pendingUnpaidDays': 0},
  ],
  'totalApprovedDays': 17,
  'totalPendingDays': 1,
  'unpaidDays': withLossOfPay ? 4 : 0,
  'pendingUnpaidDays': withLossOfPay ? 1 : 0,
  'excessLeaveIsUnpaid': true,
};

Map<String, dynamic> _request({String id = 'lv1', String type = 'casual', String status = 'pending', int days = 5, int unpaid = 2, String? note = '2 of these 5 days will be loss of pay (casual leave allowance 12 days a year)'}) => {
  'id': id,
  'staffId': 'st',
  'staffName': 'Sunita Verma',
  'employeeId': 'EMP1',
  'designation': 'Teacher',
  'leaveType': type,
  'fromDate': '2026-12-14',
  'toDate': '2026-12-18',
  'days': days,
  'unpaidDays': unpaid,
  'lossOfPayNote': note,
  'reason': 'Family function',
  'status': status,
  'decidedBy': null,
  'decidedByName': null,
  'decidedAt': null,
  'decisionNote': null,
  'createdAt': '2026-10-21T10:00:00.000Z',
  'canDecide': false,
  'canCancel': status == 'pending',
};

Map<String, dynamic> _list(List<Map<String, dynamic>> items) => {'data': items, 'meta': {'page': 1, 'pageSize': 20, 'total': items.length, 'totalPages': 1}};

Map<String, dynamic> _preview({String type = 'casual', int days = 1, int unpaid = 0, int? allowance = 12, int? remaining = 9, String? warning}) => {'leaveType': type, 'days': days, 'unpaidDays': unpaid, 'allowanceDays': allowance, 'remainingDays': remaining, 'warning': warning};

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Opens the apply sheet and picks today as the only day (the picker always offers it).
Future<DateTime> _pickToday(WidgetTester tester) async {
  final today = DateTime.now();
  await tester.tap(find.text('Pick a date').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('${today.day}').last);
  await tester.pump();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Pick a date').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('${today.day}').last);
  await tester.pump();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  return today;
}

FakeServer _server({Map<String, dynamic>? balance, List<Map<String, dynamic>> requests = const []}) => FakeServer()
  ..on('GET /staff-leave', _list(requests))
  ..on('GET /staff-leave/balance', balance ?? _balance())
  ..on('POST /staff-leave', {'ok': true}, status: 201);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  group('my leave: allowance and loss of pay', () {
    testWidgets('each type shows its yearly allowance, what is left, and where the days beyond it are loss of pay', (tester) async {
      _tall(tester);
      await tester.pumpWidget(workspaceHarness(_server(), const MyLeaveScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Leave in 2026-27'), findsOneWidget);
      expect(find.text('3 of 12 days used  ·  9 left  ·  1 waiting'), findsOneWidget);
      expect(find.text('12 of 10 days used  ·  0 left  ·  2 loss of pay'), findsOneWidget);
      expect(find.text('Unpaid leave (loss of pay)'), findsOneWidget);
      expect(find.text('2 days taken'), findsOneWidget);
      expect(find.byType(MeterBar), findsNWidgets(2), reason: 'a bar for each type with an allowance, none for unpaid leave');
      expect(find.text('Loss of pay (no salary)'), findsOneWidget);
      expect(find.text('4 days this year, 1 day more if the waiting requests are approved'), findsOneWidget);
      expect(find.text('Leave beyond a yearly allowance is loss of pay.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no loss of pay: no loss-of-pay row', (tester) async {
      _tall(tester);
      await tester.pumpWidget(workspaceHarness(_server(balance: _balance(withLossOfPay: false)), const MyLeaveScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Loss of pay (no salary)'), findsNothing);
    });

    testWidgets('a request shows its loss-of-pay note, and an unpaid request is titled as it is', (tester) async {
      _tall(tester);
      final server = _server(requests: [_request(), _request(id: 'lv2', type: 'unpaid', status: 'approved', days: 1, unpaid: 1, note: 'All of this leave is without pay.')]);
      await tester.pumpWidget(workspaceHarness(server, const MyLeaveScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Casual leave'), findsOneWidget);
      expect(find.text('2 of these 5 days will be loss of pay (casual leave allowance 12 days a year)'), findsOneWidget);
      expect(find.text('Unpaid leave (loss of pay)'), findsWidgets);
      expect(find.text('All of this leave is without pay.'), findsOneWidget);
    });

    testWidgets('a fully paid request has no warning', (tester) async {
      _tall(tester);
      await tester.pumpWidget(workspaceHarness(_server(requests: [_request(unpaid: 0, note: null)]), const MyLeaveScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Casual leave'), findsOneWidget);
      expect(find.textContaining('loss of pay ('), findsNothing);
    });

    testWidgets('fits 360 px at 200% text', (tester) async {
      _tall(tester);
      await tester.pumpWidget(workspaceHarness(_server(requests: [_request()]), const MyLeaveScreen(), textScale: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('the apply sheet: live warning while choosing dates', () {
    testWidgets('the unpaid kind is offered, and says it is always without salary', (tester) async {
      _tall(tester);
      await tester.pumpWidget(workspaceHarness(_server(), const MyLeaveScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply for leave').first);
      await tester.pumpAndSettle();
      for (final kind in ['Sick', 'Casual', 'Family', 'Event', 'Other', 'Unpaid leave (loss of pay)']) {
        expect(find.widgetWithText(ChoiceChip, kind), findsOneWidget, reason: kind);
      }
      expect(find.text('9 paid days left of 12 this year (1 waiting for a decision).'), findsOneWidget, reason: 'casual is chosen first: its allowance from the balance');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Unpaid leave (loss of pay)'));
      await tester.pump();
      expect(find.textContaining('always without salary'), findsOneWidget);
    });

    testWidgets('nothing is asked until both dates are chosen; then the warning appears and sending is never blocked', (tester) async {
      _tall(tester);
      final server = _server()..on('GET /staff-leave/preview', _preview(days: 1, unpaid: 1, remaining: 0, warning: '1 of these 1 days will be loss of pay (casual leave allowance 12 days a year)'));
      await tester.pumpWidget(workspaceHarness(server, const MyLeaveScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply for leave').first);
      await tester.pumpAndSettle();
      expect(server.requests.where((r) => r.path == '/staff-leave/preview'), isEmpty);

      final today = await _pickToday(tester);
      await _settle(tester);
      final asked = server.requests.where((r) => r.path == '/staff-leave/preview').toList();
      expect(asked, isNotEmpty);
      expect(asked.last.query, {'leaveType': 'casual', 'fromDate': isoDay(today), 'toDate': isoDay(today)});
      expect(find.text('Part of this leave is not paid'), findsOneWidget);
      expect(find.text('1 of these 1 days will be loss of pay (casual leave allowance 12 days a year)'), findsOneWidget);
      // the warning informs, it does not block
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send request')).onPressed, isNotNull);
      await tester.enterText(find.widgetWithText(TextField, 'Reason'), 'Family function');
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();
      final post = server.requests.where((r) => r.method == 'POST').single;
      expect(post.path, '/staff-leave');
      expect(post.body, {'leaveType': 'casual', 'fromDate': isoDay(today), 'toDate': isoDay(today), 'reason': 'Family function'});
    });

    testWidgets('all days paid: a calm line with the days left, no warning', (tester) async {
      _tall(tester);
      final server = _server()..on('GET /staff-leave/preview', _preview(days: 1, unpaid: 0, remaining: 8));
      await tester.pumpWidget(workspaceHarness(server, const MyLeaveScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply for leave').first);
      await tester.pumpAndSettle();
      await _pickToday(tester);
      await _settle(tester);
      expect(find.text('1 school day, all paid. You have 8 paid days left of 12 this year.'), findsOneWidget);
      expect(find.text('Part of this leave is not paid'), findsNothing);
    });

    testWidgets('choosing the unpaid kind asks for that kind and sends it', (tester) async {
      _tall(tester);
      final server = _server()..on('GET /staff-leave/preview', _preview(type: 'unpaid', days: 1, unpaid: 1, allowance: null, remaining: null, warning: 'All of this leave is without pay.'));
      await tester.pumpWidget(workspaceHarness(server, const MyLeaveScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply for leave').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Unpaid leave (loss of pay)'));
      await tester.pump();
      final today = await _pickToday(tester);
      await _settle(tester);
      expect(server.requests.where((r) => r.path == '/staff-leave/preview').last.query['leaveType'], 'unpaid');
      expect(find.text('All of this leave is without pay.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Reason'), 'Personal work');
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();
      expect(server.requests.where((r) => r.method == 'POST').single.body, {'leaveType': 'unpaid', 'fromDate': isoDay(today), 'toDate': isoDay(today), 'reason': 'Personal work'});
    });

    testWidgets('changing the kind asks again for the new kind', (tester) async {
      _tall(tester);
      final server = _server()..on('GET /staff-leave/preview', _preview());
      await tester.pumpWidget(workspaceHarness(server, const MyLeaveScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply for leave').first);
      await tester.pumpAndSettle();
      await _pickToday(tester);
      await _settle(tester);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Sick'));
      await _settle(tester);
      final kinds = server.requests.where((r) => r.path == '/staff-leave/preview').map((r) => r.query['leaveType']).toList();
      expect(kinds, containsAllInOrder(['casual', 'sick']));
    });

    testWidgets('when the preview fails nothing is shown and the request can still be sent', (tester) async {
      _tall(tester);
      final server = _server()..on('GET /staff-leave/preview', {'title': 'Down', 'code': 'X', 'status': 500}, status: 500);
      await tester.pumpWidget(workspaceHarness(server, const MyLeaveScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply for leave').first);
      await tester.pumpAndSettle();
      await _pickToday(tester);
      await _settle(tester);
      expect(find.text('Part of this leave is not paid'), findsNothing);
      expect(find.textContaining('Checking your leave balance'), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, 'Reason'), 'Family function');
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();
      expect(server.requests.where((r) => r.method == 'POST'), hasLength(1));
    });
  });
}
