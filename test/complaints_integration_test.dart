import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/push/local_notifications.dart';
import 'package:schoolsync/core/push/push_service.dart';
import 'package:schoolsync/core/realtime/topic_map.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/notifications.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/complaints/complaint_detail_screen.dart';
import 'package:schoolsync/features/complaints/complaint_form_screen.dart';
import 'package:schoolsync/features/complaints/complaint_providers.dart';
import 'package:schoolsync/features/complaints/complaint_queue_screen.dart';
import 'package:schoolsync/features/complaints/complaint_routes.dart';
import 'package:schoolsync/features/complaints/complaints_screen.dart';
import 'package:schoolsync/features/learner/learner_hub_screens.dart';
import 'package:schoolsync/features/management/more/management_more_screen.dart';
import 'package:schoolsync/features/management/home/management_home_providers.dart';
import 'package:schoolsync/features/notifications/notifications_providers.dart';
import 'package:schoolsync/features/notifications/notifications_screen.dart';
import 'package:schoolsync/features/teacher/more/teacher_more_screen.dart';

import 'management_test_support.dart' as mgmt;
import 'staff_test_support.dart' as staff;
import 'support/complaint_fixtures.dart';
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';
import 'support/routed_harness.dart';
import 'workspace_test_support.dart' as ws;

Me _with(Me base, Map<String, String> add) {
  final raw = Map<String, dynamic>.of(base.raw!);
  raw['permissions'] = {...(raw['permissions'] as Map).cast<String, dynamic>()..removeWhere((k, _) => k.startsWith('complaints:')), ...add};
  return Me.fromJson(raw);
}

Me _student(Map<String, String> add) => _with(Me.fromJson((jsonDecode(File('test/fixtures/me_student.json').readAsStringSync()) as Map).cast<String, dynamic>()), add);

const _own = {'complaints:create': 'own', 'complaints:view': 'own'};
const _manage = {'complaints:create': 'own', 'complaints:view': 'own', 'complaints:manage': 'school'};

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 4800);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

FakeApi _api() => FakeApi()
  ..on('GET /complaints/config', complaintConfig(canHandle: true))
  ..on('GET /complaints/staff', staffPicker())
  ..on('GET /complaints/$complaintId', mineDetail())
  ..on('GET /complaints/overview', complaintOverview())
  ..on('GET /complaints/queue', cursorOf([handlerItem()]))
  ..on('GET /complaints', cursorOf([mineItem()]))
  ..on('GET /notifications/unread-count', {'unread': 0})
  ..on('GET /pending-requests', {'data': <Object>[]});

/// A session whose person can be swapped, like a sign-out and a sign-in in the same run.
class _Switchable extends SessionController {
  _Switchable(this.first);
  final Me first;

  @override
  AppSession build() => AppSession(ready: true, introSeen: true, auth: AuthStatus.signedIn, me: first, tourSeen: true, primerStage: primerStageDone, siteInfo: const SiteInfo(code: 'demo', name: 'Demo', primaryColor: '#0E5A63'));

  void become(Me me) => state = state.copyWith(me: me);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  group('notification taps open the complaint', () {
    test('the server route maps to the detail screen; nothing odd gets through', () {
      expect(mapServerRoute('/complaints/$complaintId'), '/complaints/$complaintId');
      expect(mapServerRoute('/complaints/$complaintId', studentId: 'x'), '/complaints/$complaintId');
      expect(mapServerRoute('/complaintsx/1'), isNull);
      expect(mapServerRoute('https://evil.example/complaints/1'), isNull);
      expect(mapServerRoute('/complaints/$complaintId?next=https://evil.example'), '/complaints/$complaintId', reason: 'only the path is used');
    });

    test('a push tap carries the same route and passes the safety check; the payload keeps no complaint text', () {
      final data = PushData.fromMap({'notificationId': 'n1', 'type': 'complaint.reply', 'route': '/complaints/$complaintId', 'complaintId': complaintId});
      expect(data.route, '/complaints/$complaintId');
      expect(isSafeRoute(data.route), isTrue);
      expect(isSafeRoute('/complaints/$complaintId?next=https://evil.example'), isFalse, reason: 'a link to another site in a route is refused outright');
      final back = PushData.fromPayload(data.toPayload())!;
      expect(back.route, '/complaints/$complaintId');
    });

    test('the inbox row: type, category and route, with its own icon', () {
      final n = AppNotification.fromJson({
        'id': 'n1',
        'type': 'complaint.status',
        'category': 'complaint',
        'title': 'Your complaint C-2026-0007 is now Resolved',
        'body': 'Open the app to read it.',
        'data': {'route': '/complaints/$complaintId', 'complaintId': complaintId},
        'read': false,
        'createdAt': '2026-11-22T06:00:00.000Z',
      });
      expect(n.category, 'complaint');
      expect(mapServerRoute(n.route), '/complaints/$complaintId');
      final theme = buildTheme(kDefaultBrand, Brightness.light).extension<SchoolSyncTheme>()!;
      expect(NotificationsScreen.visualOf('complaint', theme).$1, isNot(NotificationsScreen.visualOf('something-else', theme).$1));
    });

    testWidgets('tapping a complaint notification in the inbox opens that complaint', (tester) async {
      _tall(tester);
      final api = _api()
        ..on('GET /notifications', {
          'data': [
            {
              'id': 'n1',
              'type': 'complaint.reply',
              'category': 'complaint',
              'title': 'Your complaint C-2026-0007 has a new reply',
              'body': 'Open the app to read it.',
              'data': {'route': '/complaints/$complaintId', 'complaintId': complaintId},
              'priority': 'normal',
              'read': true,
              'createdAt': '2026-11-22T06:00:00.000Z',
            },
          ],
          'nextCursor': null,
        });
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, _student(_own), routes: [GoRoute(path: '/screen', builder: (_, _) => const NotificationsScreen()), ...complaintRoutes], onRouter: (r) => router = r));
      unawaited(router.push<void>('/screen'));
      await _settle(tester);
      expect(find.text('Your complaint C-2026-0007 has a new reply'), findsOneWidget);
      await tester.tap(find.text('Your complaint C-2026-0007 has a new reply'));
      await _settle(tester);
      expect(find.byType(ComplaintDetailScreen), findsOneWidget);
      expect(find.text('Homework is too much'), findsOneWidget);
      expect(api.count('GET', '/complaints/$complaintId'), 1);
      await _leave(tester);
    });

    testWidgets('the fixed paths win over /complaints/:id, and each opens its own screen', (tester) async {
      _tall(tester);
      final api = _api();
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, _with(mgmt.meFixture('principal'), _manage), routes: [...complaintRoutes], onRouter: (r) => router = r));
      unawaited(router.push<void>(ComplaintRoutes.newComplaint));
      await _settle(tester);
      expect(find.byType(ComplaintFormScreen), findsOneWidget);
      router.pop();
      await _settle(tester);
      unawaited(router.push<void>(ComplaintRoutes.queue));
      await _settle(tester);
      expect(find.byType(ComplaintQueueScreen), findsOneWidget);
      router.pop();
      await _settle(tester);
      unawaited(router.push<void>(ComplaintRoutes.list));
      await _settle(tester);
      expect(find.byType(ComplaintsScreen), findsOneWidget);
      router.pop();
      await _settle(tester);
      unawaited(router.push<void>(ComplaintRoutes.detail(complaintId)));
      await _settle(tester);
      expect(find.byType(ComplaintDetailScreen), findsOneWidget);
      await _leave(tester);
    });
  });

  group('live sync: the complaints topic', () {
    test('the table lists the screens that show complaints', () {
      expect(realtimeTopicMap['complaints'], containsAll([complaintsMineProvider, complaintQueueProvider, complaintOverviewProvider, complaintDetailProvider]));
    });

    test('a `complaints` change refetches the open complaint and the lists, and nothing else', () async {
      final api = _api();
      final c = containerFor(api, overrides: [sessionProvider.overrideWith(() => _Switchable(_student(_own)))]);
      addTearDown(c.dispose);
      final subs = [c.listen(complaintDetailProvider(complaintId), (_, _) {}), c.listen(complaintsMineProvider(ComplaintTab.active), (_, _) {})];
      await pumpEventQueue(times: 30);
      expect(api.count('GET', '/complaints/$complaintId'), 1);
      expect(api.count('GET', '/complaints'), 1);
      final probe = Provider<Ref>((ref) => ref);
      applyRealtimeTopics(c.read(probe), {'complaints'});
      await pumpEventQueue(times: 30);
      expect(api.count('GET', '/complaints/$complaintId'), 2);
      expect(api.count('GET', '/complaints'), 2);
      applyRealtimeTopics(c.read(probe), {'homework'});
      await pumpEventQueue(times: 30);
      expect(api.count('GET', '/complaints/$complaintId'), 2, reason: 'an unrelated topic leaves it alone');
      for (final s in subs) {
        s.close();
      }
    });
  });

  group('nothing crosses from one account to the next', () {
    test('after another person signs in, the open complaint and the lists are fetched again, never served from the first account', () async {
      final api = _api();
      final c = containerFor(api, overrides: [sessionProvider.overrideWith(() => _Switchable(_student(_own)))]);
      addTearDown(c.dispose);
      final subs = [c.listen(complaintDetailProvider(complaintId), (_, _) {}), c.listen(complaintsMineProvider(ComplaintTab.active), (_, _) {}), c.listen(complaintConfigProvider, (_, _) {})];
      await pumpEventQueue(times: 30);
      expect(api.count('GET', '/complaints/$complaintId'), 1);
      expect(api.count('GET', '/complaints/config'), 1);
      expect(c.read(complaintDetailProvider(complaintId)).value, isNotNull);

      final other = _with(Me.fromJson({...(jsonDecode(File('test/fixtures/me_student.json').readAsStringSync()) as Map).cast<String, dynamic>(), 'id': 'another-user'}), _own);
      (c.read(sessionProvider.notifier) as _Switchable).become(other);
      await pumpEventQueue(times: 30);
      expect(api.count('GET', '/complaints/$complaintId'), 2, reason: 'a new account refetches');
      expect(api.count('GET', '/complaints'), 2);
      expect(api.count('GET', '/complaints/config'), 2);
      for (final s in subs) {
        s.close();
      }
    });

    test('the same account being updated (a profile refresh) does not refetch', () async {
      final api = _api();
      final me = _student(_own);
      final c = containerFor(api, overrides: [sessionProvider.overrideWith(() => _Switchable(me))]);
      addTearDown(c.dispose);
      final sub = c.listen(complaintDetailProvider(complaintId), (_, _) {});
      await pumpEventQueue(times: 30);
      (c.read(sessionProvider.notifier) as _Switchable).become(me.copyWith());
      await pumpEventQueue(times: 30);
      expect(api.count('GET', '/complaints/$complaintId'), 1);
      sub.close();
    });
  });

  group('the entries in the More lists follow the permissions', () {
    testWidgets('student More: "Help and complaints" only with the permission, and it opens the list', (tester) async {
      _tall(tester);
      late GoRouter router;
      await tester.pumpWidget(await routedApp(_api(), _student(_own), routes: [GoRoute(path: '/screen', builder: (_, _) => const Scaffold(body: LearnerMoreScreen())), stubRoute('/complaints')], onRouter: (r) => router = r));
      unawaited(router.push<void>('/screen'));
      await _settle(tester);
      expect(find.text('Help and complaints'), findsOneWidget);
      await tester.tap(find.text('Help and complaints'));
      await _settle(tester);
      expect(find.text('at /complaints'), findsOneWidget);
      await _leave(tester);

      await tester.pumpWidget(await appAround(_api(), _student(const {}), const LearnerMoreScreen()));
      await _settle(tester);
      expect(find.text('Help and complaints'), findsNothing);
      await _leave(tester);
    });

    testWidgets('teacher More: "Contact management" only with the permission', (tester) async {
      ws.phoneSize(tester);
      final server = staff.FakeServer()..on('GET /meetings', staff.fixture('meetings'));
      final base = ws.meOf('teacher');
      await tester.pumpWidget(ws.workspaceHarness(server, const TeacherMoreScreen(), me: _with(base, _own)));
      await tester.pumpAndSettle();
      expect(find.text('Contact management'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      await tester.pumpWidget(ws.workspaceHarness(server, const TeacherMoreScreen(), me: _with(base, const {})));
      await tester.pumpAndSettle();
      expect(find.text('Contact management'), findsNothing);
    });

    testWidgets('management More: the "Complaints" queue only for school-scope handlers; "Contact management" for anyone who may raise one', (tester) async {
      final server = staff.FakeServer()
        ..on('GET /complaints/overview', complaintOverview())
        ..on('GET /complaints/config', complaintConfig(canHandle: true));
      final base = mgmt.meFixture('principal');
      final overrides = [managementDashboardProvider.overrideWith((ref) async => throw StateError('not loaded'))];
      await mgmt.pumpScreen(tester, const ManagementMoreScreen(), me: 'principal', meValue: _with(base, _manage), server: server, size: const Size(390, 1400), overrides: overrides);
      await tester.pumpAndSettle();
      expect(find.text('Complaints'), findsOneWidget);
      expect(find.text('2 overdue, 6 open'), findsOneWidget);
      expect(find.text('Contact management'), findsOneWidget);
      expect(server.requests.where((r) => r.path == '/complaints/overview'), isNotEmpty);
      await tester.pumpWidget(const SizedBox.shrink());

      final quiet = staff.FakeServer();
      await mgmt.pumpScreen(tester, const ManagementMoreScreen(), me: 'principal', meValue: _with(base, _own), server: quiet, size: const Size(390, 1400), overrides: overrides);
      await tester.pumpAndSettle();
      expect(find.text('Complaints'), findsNothing);
      expect(find.text('Contact management'), findsOneWidget);
      expect(quiet.requests.where((r) => r.path.startsWith('/complaints')), isEmpty, reason: 'no counts are fetched for a row that is hidden');
      await tester.pumpWidget(const SizedBox.shrink());

      await mgmt.pumpScreen(tester, const ManagementMoreScreen(), me: 'principal', meValue: _with(base, const {}), server: quiet, size: const Size(390, 1400), overrides: overrides);
      await tester.pumpAndSettle();
      expect(find.text('Complaints'), findsNothing);
      expect(find.text('Contact management'), findsNothing);
    });
  });

  group('fit: large text and the dark theme', () {
    for (final (scale, brightness) in [(2.0, Brightness.light), (1.0, Brightness.dark)]) {
      testWidgets('the list, the form, a complaint and the queue draw without overflow (text $scale, $brightness)', (tester) async {
        tester.view.physicalSize = const Size(1170, 2532);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final screens = <(Widget, Me)>[
          (const ComplaintsScreen(), _student(_own)),
          (const ComplaintFormScreen(), _student(_own)),
          (const ComplaintDetailScreen(id: complaintId), _student(_own)),
          (const ComplaintQueueScreen(), _with(mgmt.meFixture('principal'), _manage)),
        ];
        for (final (screen, me) in screens) {
          late GoRouter router;
          await tester.pumpWidget(await routedApp(_api(), me, textScale: scale, brightness: brightness, routes: [GoRoute(path: '/screen', builder: (_, _) => screen)], onRouter: (r) => router = r));
          unawaited(router.push<void>('/screen'));
          await _settle(tester);
          expect(tester.takeException(), isNull, reason: screen.runtimeType.toString());
          await _leave(tester);
        }
      });
    }
  });
}
