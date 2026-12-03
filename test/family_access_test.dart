import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/learner_dashboard.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/dashboard/family_cards.dart';
import 'package:schoolsync/features/dashboard/student_home_screen.dart';
import 'package:schoolsync/features/fees/fees_screen.dart';
import 'package:schoolsync/features/fees/invoice_screen.dart';
import 'package:schoolsync/features/leave/leave_screen.dart';
import 'package:schoolsync/features/learner/learner_access.dart';
import 'package:schoolsync/features/learner/learner_hub_screens.dart';
import 'package:schoolsync/features/meetings/meeting_request_screen.dart';
import 'package:schoolsync/features/meetings/meetings_screen.dart';

import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

/// One login per family: the student's login carries `payments:create`, `meetings:create` and `leave:edit`, and what is shown follows
/// those permissions (and the school's features), never the account type.

/// The old-style student (parent sign-ins kept): no pay, no meetings, no leave edit.
Me _plainStudent() => loadMe('student');

/// The family's login: the same student with the three rights the server adds while parent sign-ins are off.
Me _familyStudent() => loadMe('student_family');

Me _without(Me me, Iterable<String> keys) => me.copyWith(permissions: {for (final e in me.permissions.entries) if (!keys.contains(e.key)) e.key: e.value});

const _onlinePay = SiteFeatures(onlinePayments: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 7000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  FakeApi api0() => FakeApi()
    ..on('GET /dashboard/student', fixture('dashboard_student_family'))
    ..fallback = serveFixtures;

  group('the rules', () {
    const info = SiteInfo(code: 'd', name: 'D', primaryColor: '#0E5A63', features: _onlinePay);

    test('Meetings need both the list and the request right', () {
      expect(LearnerAccess.canUseMeetings(_familyStudent()), isTrue);
      expect(LearnerAccess.canUseMeetings(loadMe('parent')), isTrue);
      expect(LearnerAccess.canUseMeetings(_plainStudent()), isFalse, reason: 'a student of a school that keeps parent sign-ins holds meetings:view only');
      expect(LearnerAccess.canUseMeetings(_without(_familyStudent(), ['meetings:create'])), isFalse);
      expect(LearnerAccess.canUseMeetings(_without(_familyStudent(), ['meetings:view'])), isFalse);
      expect(LearnerAccess.canUseMeetings(null), isFalse);
    });

    test('Pay needs payments:create, the fees feature, online payments on, and an active subscription', () {
      expect(LearnerAccess.canPayOnline(_familyStudent(), info), isTrue);
      expect(LearnerAccess.canPayOnline(loadMe('parent'), info), isTrue, reason: 'a parent login keeps working the same way');
      expect(LearnerAccess.canPayOnline(_plainStudent(), info), isFalse, reason: 'no payments:create');
      expect(LearnerAccess.canPayOnline(_without(_familyStudent(), ['payments:create']), info), isFalse);
      expect(LearnerAccess.canPayOnline(_familyStudent(), const SiteInfo(code: 'd', name: 'D', primaryColor: '#0E5A63')), isFalse, reason: 'online payments are off at the school');
      expect(LearnerAccess.canPayOnline(_familyStudent(), const SiteInfo(code: 'd', name: 'D', primaryColor: '#0E5A63', features: SiteFeatures(fees: false, onlinePayments: true))), isFalse, reason: 'fees are off');
      expect(LearnerAccess.canPayOnline(_familyStudent(), const SiteInfo(code: 'd', name: 'D', primaryColor: '#0E5A63', features: _onlinePay, readOnly: true)), isFalse, reason: 'the subscription lapsed');
    });

    test('Withdraw follows what the API allows: leave:edit (the family\'s login) or leave:create', () {
      expect(LearnerAccess.canWithdrawLeave(_familyStudent()), isTrue);
      expect(LearnerAccess.canWithdrawLeave(_plainStudent()), isTrue, reason: 'leave:create always could take a request back');
      expect(LearnerAccess.canWithdrawLeave(_without(_familyStudent(), ['leave:edit', 'leave:create'])), isFalse);
      expect(LearnerAccess.canWithdrawLeave(_without(_familyStudent(), ['leave:create'])), isTrue);
      expect(LearnerAccess.canApplyLeave(_without(_familyStudent(), ['leave:create'])), isFalse);
    });
  });

  group('the student dashboard', () {
    test('carries fees, meetings and the pending leave count (and an older server without them still parses)', () {
      final d = StudentDashboard.fromJson(fixture('dashboard_student_family') as Json);
      expect(d.fees, isNotNull);
      expect(d.fees!.outstandingMinor, 1560000);
      expect(d.fees!.nextDueInvoiceId, isNotNull);
      expect(d.meetings, hasLength(2));
      expect(d.pendingLeaveCount, 2);
      final old = StudentDashboard.fromJson(fixture('dashboard_student') as Json);
      expect(old.fees, isNull);
      expect(old.meetings, isEmpty);
      expect(old.pendingLeaveCount, 0);
      final nullFees = StudentDashboard.fromJson({...(fixture('dashboard_student_family') as Json), 'fees': null});
      expect(nullFees.fees, isNull, reason: 'null when fees are off or the login has no fees permission');
    });
  });

  group('student home', () {
    testWidgets('shows fees with Pay now, the meetings and the leave requests waiting', (tester) async {
      phone(tester);
      late GoRouter router;
      final api = api0();
      await tester.pumpWidget(await appAround(api, _familyStudent(), const StudentHomeScreen(), features: _onlinePay, onRouter: (r) => router = r));
      await tester.pump();
      unawaited(router.push('/screen'));
      await settle(tester);
      expect(find.byType(FeesDashCard), findsOneWidget);
      expect(find.text('₹15,600'), findsWidgets);
      expect(find.text('Pay now'), findsOneWidget);
      expect(find.byType(MeetingsDashCard), findsOneWidget);
      expect(find.text('Settling in and attendance this term'), findsOneWidget, reason: 'an upcoming meeting is listed');
      expect(find.text('Request'), findsOneWidget);
      expect(find.byType(LeaveDashTile), findsOneWidget);
      expect(find.textContaining('2 requests waiting'), findsOneWidget);
      await tester.ensureVisible(find.text('Pay now'));
      await tester.pump();
      await tester.tap(find.text('Pay now'));
      await settle(tester);
      expect(find.textContaining('pay 01a15f30-1416-720f-ac78-0546c434a295'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('without payments:create there is no Pay now, and without the meetings rights no meetings card', (tester) async {
      phone(tester);
      final api = api0();
      await tester.pumpWidget(await appAround(api, _plainStudent(), const StudentHomeScreen(), features: _onlinePay));
      await settle(tester);
      expect(find.byType(FeesDashCard), findsOneWidget, reason: 'the fees are still shown to a login that may view them');
      expect(find.text('Pay now'), findsNothing);
      expect(find.byType(MeetingsDashCard), findsNothing);
      expect(find.text('Request'), findsNothing);
      await leave(tester);
    });

    testWidgets('an older server that does not send the new fields shows the old home', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const StudentHomeScreen(), features: _onlinePay));
      await settle(tester);
      expect(find.byType(FeesDashCard), findsNothing);
      expect(find.byType(LeaveDashTile), findsNothing);
      expect(find.byType(MeetingsDashCard), findsOneWidget, reason: 'the meetings card is permission-driven and stays, empty');
      await leave(tester);
    });

    testWidgets('no fees from the server means no fees card, even with the permission', (tester) async {
      phone(tester);
      final api = FakeApi()
        ..on('GET /dashboard/student', {...(fixture('dashboard_student_family') as Json), 'fees': null})
        ..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const StudentHomeScreen(), features: _onlinePay));
      await settle(tester);
      expect(find.byType(FeesDashCard), findsNothing);
      expect(find.text('Pay now'), findsNothing);
      await leave(tester);
    });
  });

  group('fees', () {
    testWidgets('the family\'s login sees Pay now on the fees screen when the school takes online payments', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const FeesScreen(), features: _onlinePay));
      await settle(tester);
      expect(find.text('Pay now'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('a student without payments:create never does', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _plainStudent(), const FeesScreen(), features: _onlinePay));
      await settle(tester);
      expect(find.text('Pending amount'), findsOneWidget);
      expect(find.text('Pay now'), findsNothing);
      await leave(tester);
    });

    testWidgets('the family\'s login without online payments at the school sees no Pay now', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const FeesScreen()));
      await settle(tester);
      expect(find.text('Pay now'), findsNothing);
      await leave(tester);
    });

    testWidgets('an invoice offers Pay to the family\'s login, and says why not when online payments are off', (tester) async {
      phone(tester);
      var api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const InvoiceScreen(invoiceId: 'i1'), features: _onlinePay));
      await settle(tester);
      expect(find.textContaining('Pay ₹'), findsOneWidget);
      await leave(tester);

      api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const InvoiceScreen(invoiceId: 'i1')));
      await settle(tester);
      expect(find.textContaining('Pay ₹'), findsNothing);
      expect(find.textContaining('Online payment is not turned on'), findsOneWidget);
      await leave(tester);

      api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _plainStudent(), const InvoiceScreen(invoiceId: 'i1'), features: _onlinePay));
      await settle(tester);
      expect(find.textContaining('Pay ₹'), findsNothing);
      expect(find.textContaining('Online payment'), findsNothing, reason: 'nothing to explain to a login that cannot pay');
      await leave(tester);
    });
  });

  group('leave', () {
    Map<String, dynamic> pending() => {
      'id': 'l1',
      'studentName': 'Ishaan Bose',
      'leaveType': 'sick',
      'fromDate': '2026-12-01',
      'toDate': '2026-12-01',
      'days': 1,
      'reason': 'Fever',
      'status': 'pending',
      'canCancel': true,
    };

    FakeApi withLeave() => FakeApi()
      ..on('GET /leave', {
        'data': [pending()],
        'meta': {'page': 1, 'pageSize': 30, 'total': 1, 'totalPages': 1},
      })
      ..fallback = serveFixtures;

    testWidgets('the family\'s login can withdraw a pending request, and the call goes to the cancel route', (tester) async {
      phone(tester);
      final api = withLeave();
      await tester.pumpWidget(await appAround(api, _familyStudent(), const LeaveScreen()));
      await settle(tester);
      expect(find.text('Withdraw request'), findsOneWidget);
      expect(find.text('Apply for leave'), findsWidgets);
      await tester.tap(find.text('Withdraw request'));
      await settle(tester);
      expect(api.count('POST', '/leave/l1/cancel'), 1);
      await leave(tester);
    });

    testWidgets('a login with neither leave:edit nor leave:create sees no Withdraw (and no Apply)', (tester) async {
      phone(tester);
      final api = withLeave();
      await tester.pumpWidget(await appAround(api, _without(_familyStudent(), ['leave:edit', 'leave:create']), const LeaveScreen()));
      await settle(tester);
      expect(find.text('Fever'), findsOneWidget, reason: 'the request itself is still listed');
      expect(find.text('Withdraw request'), findsNothing);
      expect(find.text('Apply for leave'), findsNothing);
      await leave(tester);
    });

    testWidgets('a request the person did not make (the server says canCancel: false) has no Withdraw', (tester) async {
      phone(tester);
      final api = FakeApi()
        ..on('GET /leave', {
          'data': [
            {...pending(), 'canCancel': false},
          ],
          'meta': {'page': 1, 'pageSize': 30, 'total': 1, 'totalPages': 1},
        })
        ..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const LeaveScreen()));
      await settle(tester);
      expect(find.text('Withdraw request'), findsNothing);
      await leave(tester);
    });
  });

  group('meetings', () {
    testWidgets('the student requests a meeting for themselves: teachers of their own class, their own student id, no child picker', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      late GoRouter router;
      final me = _familyStudent();
      await tester.pumpWidget(await appAround(api, me, const MeetingRequestScreen(), onRouter: (r) => router = r));
      await tester.pump();
      unawaited(router.push('/screen'));
      await settle(tester);
      expect(api.find('GET', '/meetings/teachers')!.query['studentId'], me.profile.studentId);
      expect(find.text('No child selected'), findsNothing);
      await tester.tap(find.text('Sunita Verma'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'What would you like to discuss?'), 'Progress in English');
      await tester.scrollUntilVisible(find.text('Send request'), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Send request'));
      await settle(tester);
      final body = api.find('POST', '/meetings')!.body as Map;
      expect(body['studentId'], me.profile.studentId);
      expect(body['topic'], 'Progress in English');
      await leave(tester);
    });

    testWidgets('without meetings:create the request screen says so and loads nothing', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _plainStudent(), const MeetingRequestScreen()));
      await settle(tester);
      expect(find.text('Meetings are not available'), findsOneWidget);
      expect(api.count('GET', '/meetings/teachers'), 0);
      await leave(tester);
    });

    testWidgets('the list shows the student\'s meetings with a request button, wording for a student, and cancel for the ones the API lets go', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const MeetingsScreen()));
      await settle(tester);
      expect(find.text('Request a meeting'), findsWidgets);
      expect(api.find('GET', '/meetings')!.query.containsKey('studentId'), isFalse, reason: 'the API infers the student');
      expect(find.text('Cancel meeting'), findsWidgets);
      await leave(tester);
    });

    testWidgets('an empty list talks to the student, not about "your child"', (tester) async {
      phone(tester);
      final api = FakeApi()
        ..on('GET /meetings', {
          'data': <Object>[],
          'meta': {'page': 1, 'pageSize': 30, 'total': 0, 'totalPages': 1},
        })
        ..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const MeetingsScreen()));
      await settle(tester);
      expect(find.text('Ask one of your teachers for a meeting.'), findsOneWidget);
      expect(find.textContaining('your child'), findsNothing);
      await leave(tester);
    });

    testWidgets('the Profile tab lists "Meetings with teachers" only for a login that may use them', (tester) async {
      phone(tester);
      var api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const SingleChildScrollView(child: MySchoolLinks())));
      await settle(tester);
      expect(find.text('Meetings with teachers'), findsOneWidget);
      await leave(tester);

      api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _plainStudent(), const SingleChildScrollView(child: MySchoolLinks())));
      await settle(tester);
      expect(find.text('Meetings with teachers'), findsNothing);
      await leave(tester);
    });

    testWidgets('the More hub shows it to a parent and to the family\'s login, but not to a student without the rights', (tester) async {
      phone(tester);
      for (final (me, expected) in [(_familyStudent(), true), (loadMe('parent'), true), (_plainStudent(), false)]) {
        final api = FakeApi()..fallback = serveFixtures;
        await tester.pumpWidget(await appAround(api, me, const LearnerMoreScreen()));
        await settle(tester);
        expect(find.text('Meetings with teachers'), expected ? findsOneWidget : findsNothing, reason: me.userType + (expected ? ' sees it' : ' does not'));
        await leave(tester);
      }
    });

    testWidgets('the Learning hub lists it among the school-life links for a permitted student', (tester) async {
      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, _familyStudent(), const LearningScreen()));
      await settle(tester);
      await tester.scrollUntilVisible(find.text('Meetings with teachers'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Meetings with teachers'), findsOneWidget);
      await leave(tester);
    });
  });
}
