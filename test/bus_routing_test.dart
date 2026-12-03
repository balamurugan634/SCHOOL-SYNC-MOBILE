import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/design/design.dart' show AppBottomNav;
import 'package:schoolsync/core/push/local_notifications.dart';
import 'package:schoolsync/core/push/notification_route.dart';
import 'package:schoolsync/core/push/push_service.dart';
import 'package:schoolsync/core/util/site_address.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/notifications.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/home/child_selector.dart';
import 'package:schoolsync/features/notifications/notifications_providers.dart';
import 'package:schoolsync/features/shell/tab_screen.dart';
import 'package:schoolsync/router/guard.dart';
import 'package:schoolsync/router/role_modules.dart';
import 'package:schoolsync/router/routes.dart';
import 'package:schoolsync/router/routes_driver.dart';

import 'support/bus_app.dart';
import 'support/bus_support.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

const _child1 = '01a15f30-0fbd-744b-ad80-6a39209c98d9';
const _child2 = '01a15f30-0fbd-744b-ad80-111111111111';

Map<String, dynamic> _json(String role) => (jsonDecode(File('test/fixtures/me_$role.json').readAsStringSync()) as Map).cast<String, dynamic>();

Me _with(String role, List<String> extra) {
  final j = _json(role);
  (j['permissions'] as Map<String, dynamic>).addAll(<String, dynamic>{for (final p in extra) p: 'school'});
  return Me.fromJson(j);
}

AppSession _session(Me me, {bool transport = true}) => AppSession(
  ready: true,
  introSeen: true,
  site: const SiteAddress(baseUrl: 'https://x.test', input: 'x', tenantCode: 'x'),
  siteInfo: SiteInfo(code: 'x', name: 'X', primaryColor: '#0E5A63', features: SiteFeatures(transport: transport)),
  auth: AuthStatus.signedIn,
  me: me,
  primerStage: primerStageDone,
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  group('notification route /transport/live', () {
    test('opens the bus for the child named in data.studentId', () {
      expect(mapServerRoute('/transport/live', studentId: _child2), '/transport/live?studentId=$_child2');
    });

    test('without a child (or with an odd-looking id) it still opens the bus, never an injected route', () {
      expect(mapServerRoute('/transport/live'), '/transport/live');
      for (final bad in ['', 'x', '../../settings', 'a b c d e f g h', 'abcd1234&role=admin', 'abcd1234?x=1', 'a' * 100, '/admin/secret1']) {
        expect(mapServerRoute('/transport/live', studentId: bad), '/transport/live', reason: bad);
      }
    });

    test('a query string on the server route is not trusted; only data.studentId counts', () {
      expect(mapServerRoute('/transport/live?studentId=evil-0000-0000', studentId: _child1), '/transport/live?studentId=$_child1');
    });

    test('other routes are unchanged, unknown and external ones are still refused', () {
      expect(mapServerRoute('/homework/abc', studentId: _child1), '/homework/abc');
      expect(mapServerRoute('/tasks', studentId: _child1), '/tab/1');
      expect(mapServerRoute('/transport'), '/transport');
      expect(mapServerRoute('https://evil.example/transport/live', studentId: _child1), isNull);
      expect(mapServerRoute('/admin/transport', studentId: _child1), isNull);
      expect(withStudentContext('/fees', _child1), '/fees');
      expect(withStudentContext(null, _child1), isNull);
    });

    test('a push tap gets the same route, and it passes the safety check', () {
      final data = PushData.fromMap({'notificationId': 'n1', 'type': 'system.bus_near', 'route': '/transport/live', 'studentId': _child2, 'tripId': 't', 'kind': 'near'});
      expect(data.studentId, _child2);
      final route = withStudentContext(data.route, data.studentId);
      expect(route, '/transport/live?studentId=$_child2');
      expect(isSafeRoute(route), isTrue);
      // survives the round trip through the local notification payload (app in the foreground)
      final back = PushData.fromPayload(data.toPayload())!;
      expect(back.studentId, _child2);
      expect(back.route, '/transport/live');
      // an older payload without a child still works
      expect(PushData.fromPayload('{"route":"/homework/1"}')!.studentId, isNull);
    });

    test('the inbox row carries the child too', () {
      final n = AppNotification.fromJson({
        'id': 'n1',
        'type': 'system.bus_arrived',
        'category': 'system',
        'title': 'Bus has arrived at Gandhipuram Bus Stand',
        'body': 'Route 1',
        'read': false,
        'data': {'route': '/transport/live', 'studentId': _child2, 'tripId': 't1', 'kind': 'arrived'},
      });
      expect(n.studentId, _child2);
      expect(mapServerRoute(n.route, studentId: n.studentId), '/transport/live?studentId=$_child2');
      expect(n.asRead().studentId, _child2);
    });
  });

  group('who sees the driver screen', () {
    test('a staff account whose only transport permission is transport:drive', () {
      final me = Me.fromJson(_json('driver'));
      expect(me.experience, Experience.driver);
      expect(me.isDriver, isTrue);
      expect(me.can('transport:drive'), isTrue);
      expect(me.can('transport:view'), isFalse);
      expect(me.roles, ['driver']);
      expect(me.raw!['experience'], 'management', reason: 'the server still calls it management; the app derives the driver');
    });

    test('nobody else becomes a driver', () {
      for (final r in ['student', 'parent', 'teacher', 'principal', 'management']) {
        expect(Me.fromJson(_json(r)).isDriver, isFalse, reason: r);
      }
      // the transport manager and the principal hold transport:view
      expect(_with('principal', ['transport:view', 'transport:drive']).experience, Experience.management);
      expect(_with('management', ['transport:view', 'transport:drive']).experience, Experience.management);
      // a teacher or a parent who also holds drive keeps their own screens
      expect(_with('teacher', ['transport:drive']).experience, Experience.teacher);
      expect(_with('parent', ['transport:drive']).experience, Experience.parent);
      expect(_with('student', ['transport:drive']).experience, Experience.student);
    });

    test('the driver has the Trips and Account tabs and nothing of the other roles', () {
      final me = Me.fromJson(_json('driver'));
      final tabs = tabsFor(me.experience);
      expect([for (final t in tabs) t.label], ['Trips', 'Account']);
      expect(tabs.every((t) => t.allowedFor(me)), isTrue);
      expect(tabs.first.siteFeature, 'transport');
      expect(moduleFor(Experience.driver).routes, isNotEmpty);
      expect(DriverRoutes.trip('abc'), '/driver/trip/abc');
      expect(Experience.driver.label, 'Driver');
    });

    test('the same onboarding order as everybody, then straight to the driver home', () {
      final me = Me.fromJson(_json('driver'));
      expect(targetRouteFor(_session(me)), Routes.home);
      expect(redirectFor(_session(me), Routes.login), Routes.home);
      expect(redirectFor(_session(me), '/driver/trip/abc'), isNull);
      expect(targetRouteFor(_session(me).copyWith(locked: true)), Routes.locked);
      expect(targetRouteFor(_session(Me.fromJson(_json('driver')).copyWith(mustChangePassword: true))), Routes.forcePassword);
    });

    test('a school that switched the transport module off shows "not turned on", not a broken screen', () {
      final me = Me.fromJson(_json('driver'));
      final blocked = TabScreen.blockedView(tabsFor(me.experience).first, _session(me, transport: false));
      expect(blocked, isNotNull);
      expect(TabScreen.blockedView(tabsFor(me.experience).first, _session(me)), isNull);
    });
  });

  group('the real app', () {
    testWidgets('a driver lands on Trips, with only Trips and Account, and never touches a student or teacher dashboard', (tester) async {
      final api = BusFakeApi()
        ..on('GET /transport/driver/today', driverTodayJson())
        ..on('GET /notifications/unread-count', {'unread': 0});
      await pumpRealApp(tester, api: api, me: Me.fromJson(_json('driver')));
      await settle(tester);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Start trip'), findsNWidgets(2));
      final nav = tester.widget<AppBottomNav>(find.byType(AppBottomNav));
      expect(nav.destinations.map((d) => d.label), ['Trips', 'Account']);
      expect(find.text('Home'), findsNothing);
      expect(api.requests.where((r) => r.path.startsWith('/dashboard')), isEmpty);
      expect(find.text('Location sharing is ON'), findsNothing);
      await leaveApp(tester);
    });

    testWidgets('a bus notification tapped by a parent opens the live bus for the right child', (tester) async {
      final j = _json('parent');
      ((j['profile'] as Map)['children'] as List).add({'studentId': _child2, 'name': 'Meera Bose', 'admissionNo': 'GV2', 'grade': 'Grade 3', 'section': 'B', 'sectionId': null, 'photoUrl': null});
      final api = BusFakeApi()..fallback = serveFixtures;
      api.onFn('GET /transport/live', (r) => (200, busLiveJson(studentId: r.query['studentId'] as String, studentName: r.query['studentId'] == _child2 ? 'Meera Bose' : 'Ishaan Bose')));
      final c = await pumpRealApp(tester, api: api, me: Me.fromJson(j));
      await settle(tester);
      expect(c.read(selectedChildIdProvider), _child1);
      expect(api.count('GET', '/transport/live'), 0, reason: 'nothing is polled until the bus screen is open');

      // exactly what PushService does with a tap
      final data = PushData.fromMap({'route': '/transport/live', 'studentId': _child2});
      c.read(pendingRouteProvider.notifier).set(withStudentContext(data.route, data.studentId));
      await settle(tester);
      expect(c.read(selectedChildIdProvider), _child2);
      expect(find.text('School bus'), findsOneWidget);
      expect(find.textContaining('About 6 min'), findsOneWidget);
      final asked = api.requests.where((r) => r.path == '/transport/live').map((r) => r.query['studentId']).toSet();
      expect(asked, {_child2});
      expect(GoRouter.of(tester.element(find.text('School bus'))).state.uri.path, '/transport/live');
      await leaveApp(tester);
    });

    testWidgets('tapping a bus alert in the inbox does the same', (tester) async {
      final j = _json('parent');
      ((j['profile'] as Map)['children'] as List).add({'studentId': _child2, 'name': 'Meera Bose', 'admissionNo': 'GV2', 'grade': 'Grade 3', 'section': 'B', 'sectionId': null, 'photoUrl': null});
      final api = BusFakeApi()..fallback = serveFixtures;
      api.on('GET /notifications', {
        'data': [
          {
            'id': 'n-bus',
            'type': 'system.bus_near',
            'category': 'system',
            'title': 'Your bus is about 5 minutes from Gandhipuram Bus Stand',
            'body': 'Route 1',
            'read': true,
            'data': {'route': '/transport/live', 'studentId': _child2, 'tripId': 't1', 'kind': 'near'},
            'createdAt': '2026-11-06T06:50:00.000Z',
          },
        ],
        'nextCursor': null,
      });
      api.onFn('GET /transport/live', (r) => (200, busLiveJson(studentId: r.query['studentId'] as String, studentName: 'Meera Bose')));
      final c = await pumpRealApp(tester, api: api, me: Me.fromJson(j));
      await settle(tester);
      c.read(pendingRouteProvider.notifier).set('/notifications');
      await settle(tester);
      await tester.tap(find.textContaining('Your bus is about 5 minutes'));
      await settle(tester);
      expect(c.read(selectedChildIdProvider), _child2);
      expect(find.textContaining('About 6 min'), findsOneWidget);
      await leaveApp(tester);
    });

    testWidgets('a student opens the same screen for themselves', (tester) async {
      final api = BusFakeApi()..fallback = serveFixtures;
      api.on('GET /transport/live', busLiveJson());
      final c = await pumpRealApp(tester, api: api, me: loadMe('student'));
      await settle(tester);
      c.read(pendingRouteProvider.notifier).set('/transport/live');
      await settle(tester);
      expect(find.text('School bus'), findsOneWidget);
      expect(api.requests.firstWhere((r) => r.path == '/transport/live').query, isEmpty);
      await leaveApp(tester);
    });
  });
}
