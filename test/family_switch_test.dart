import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/app_root.dart';
import 'package:schoolsync/core/app_reset.dart';
import 'package:schoolsync/core/network/api_client.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/core/network/device_meta.dart';
import 'package:schoolsync/core/network/token_manager.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/push/local_notifications.dart';
import 'package:schoolsync/core/push/push_service.dart';
import 'package:schoolsync/core/storage/prefs.dart';
import 'package:schoolsync/core/storage/secure_store.dart';
import 'package:schoolsync/core/util/site_address.dart';
import 'package:schoolsync/data/models/auth_models.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/router/app_router.dart';
import 'package:schoolsync/router/guard.dart';
import 'package:schoolsync/router/routes.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api.dart';
import 'support/learner_harness.dart';

const _siteAddress = SiteAddress(baseUrl: 'https://demo.example.test', input: 'demo', tenantCode: 'demo');
const _info = SiteInfo(code: 'demo', name: 'Demo School', primaryColor: '#0E5A63', parentLogin: false);
const _sibling = 'b2222222-2222-4222-8222-222222222222';

/// A push service that never touches a plugin (the unit tests have none).
class _QuietPush extends PushService {
  _QuietPush(super.ref);
  @override
  Future<void> start() async {}
  @override
  Future<bool> isPermissionGranted() async => false;
}

/// A signed-in student at home, with the real `switchChild`.
class _HomeSession extends SessionController {
  _HomeSession(this.me);
  final Me me;
  @override
  AppSession build() => AppSession(ready: true, introSeen: true, site: _siteAddress, siteInfo: _info, auth: AuthStatus.signedIn, me: me, primerStage: primerStageDone, tourSeen: true);
}

Map<String, dynamic> _switchAnswer({String userId = _sibling}) => {
  'accessToken': 'new-access',
  'refreshToken': 'new-refresh',
  'tokenType': 'Bearer',
  'expiresIn': 900,
  'sessionId': 'sess-2',
  'user': (loadMe('student_family').raw!)
    ..['id'] = userId
    ..['displayName'] = 'Lakshmi Nair',
};

/// A container around the real session controller, with an API whose calls are logged in order together with the app resets.
class _Rig {
  _Rig._(this.api, this.kv, this.store, this.tokens, this.prefs, this.log, this.container);
  final FakeApi api;
  final MemorySecureKv kv;
  final SecureStore store;
  final TokenManager tokens;
  final AppPrefs prefs;

  /// In order: `logout <Authorization header>`, `reset:<route or ->`.
  final List<String> log;
  final ProviderContainer container;

  SessionController get session => container.read(sessionProvider.notifier);

  static Future<_Rig> create({Map<String, Object> prefsValues = const {}, bool locked = false, List<Override> overrides = const []}) async {
    final log = <String>[];
    final api = FakeApi()
      ..onFn('POST /auth/logout', (r) {
        log.add('logout ${r.headers['Authorization']} ${r.body}');
        return (200, {'ok': true});
      });
    SharedPreferences.setMockInitialValues(prefsValues);
    final prefs = AppPrefs(await SharedPreferences.getInstance());
    final kv = MemorySecureKv();
    final store = SecureStore(kv);
    final ctx = ClientContext()..site = _siteAddress;
    final tokens = TokenManager(store: store, bareDio: buildBaseDio(adapter: api), siteGetter: () => ctx.site, deviceGetter: () => DeviceMeta.fallback);
    await tokens.save(AuthTokens(accessToken: 'old-access', refreshToken: 'old-refresh', expiresAt: DateTime.now().add(const Duration(minutes: 10)), sessionId: 'sess-1'));
    final me = loadMe('student_family');
    await store.writeMeJson(me.raw!);
    final c = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(clientFor(api)),
        secureStoreProvider.overrideWithValue(store),
        tokenManagerProvider.overrideWithValue(tokens),
        prefsProvider.overrideWithValue(prefs),
        pushServiceProvider.overrideWith((ref) => _QuietPush(ref)),
        sessionProvider.overrideWith(() => locked ? _LockedSession(me) : _HomeSession(me)),
        appResetProvider.overrideWithValue(({String? openRoute}) => log.add('reset:${openRoute ?? '-'}')),
        ...overrides,
      ],
    );
    addTearDown(c.dispose);
    return _Rig._(api, kv, store, tokens, prefs, log, c);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('switching to another child', () {
    test('saves the new session, ends the old one with its own token, and only then starts the app again', () async {
      final rig = await _Rig.create(prefsValues: {'primers_done.${loadMe('student_family').id}': true, 'tour_seen.${loadMe('student_family').id}': true});
      rig.api.on('POST /auth/family/switch', _switchAnswer());

      await rig.session.switchChild(_sibling);

      expect(rig.api.find('POST', '/auth/family/switch')!.body, {'userId': _sibling});
      // the new child's tokens and profile are what the restarted app reads
      expect(rig.tokens.current!.accessToken, 'new-access');
      expect((await rig.store.readTokens())!.refreshToken, 'new-refresh');
      expect((await rig.store.readMe())!.id, _sibling);
      // the child we leave is signed out on the server: with ITS token and no push token in the body
      expect(rig.log, ['logout Bearer old-access {}', 'reset:-'], reason: 'the old session ends first, then everything is thrown away');
      // the phone answered the welcome questions already
      expect(rig.prefs.primersDone(_sibling), isTrue);
      expect(rig.prefs.tourSeen(_sibling), isTrue);
    });

    test('a sibling is not asked the welcome questions again unless the first child never was', () async {
      final rig = await _Rig.create();
      rig.api.on('POST /auth/family/switch', _switchAnswer());
      await rig.session.switchChild(_sibling);
      expect(rig.prefs.primersDone(_sibling), isFalse);
      expect(rig.prefs.tourSeen(_sibling), isFalse);
    });

    test('a screen to open rides along (a tapped notification)', () async {
      final rig = await _Rig.create();
      rig.api.on('POST /auth/family/switch', _switchAnswer());
      await rig.session.switchChild(_sibling, thenOpen: '/homework/abc');
      expect(rig.log.last, 'reset:/homework/abc');
    });

    test('a refused switch changes nothing: same tokens, same profile, no logout, no restart', () async {
      final rig = await _Rig.create();
      rig.api.on('POST /auth/family/switch', {'type': 'about:blank', 'title': 'x', 'status': 403, 'code': 'NOT_IN_FAMILY'}, status: 403);
      await expectLater(rig.session.switchChild(_sibling), throwsA(isA<AppException>().having((e) => e.code, 'code', 'NOT_IN_FAMILY')));
      expect(rig.tokens.current!.accessToken, 'old-access');
      expect((await rig.store.readMe())!.id, loadMe('student_family').id);
      expect(rig.log, isEmpty);
      // and it can be tried again (the guard against a second switch is released)
      rig.api.on('POST /auth/family/switch', _switchAnswer());
      await rig.session.switchChild(_sibling);
      expect(rig.log.last, 'reset:-');
    });

    test('switching to the child that is already signed in does nothing', () async {
      final rig = await _Rig.create();
      await rig.session.switchChild(loadMe('student_family').id);
      expect(rig.api.requests, isEmpty);
      expect(rig.log, isEmpty);
    });

    test('a failing logout of the old session never stops the switch', () async {
      final rig = await _Rig.create();
      rig.api
        ..on('POST /auth/family/switch', _switchAnswer())
        ..on('POST /auth/logout', {'type': 'about:blank', 'title': 'x', 'status': 401, 'code': 'TOKEN_EXPIRED'}, status: 401);
      await rig.session.switchChild(_sibling);
      expect(rig.log, ['reset:-']);
      expect(rig.tokens.current!.accessToken, 'new-access');
    });
  });

  group('the app that starts again after a switch', () {
    test('restores the child from what was saved: no network wait, no splash delay, no app lock', () async {
      final api = FakeApi()
        ..on('GET /auth/me', _switchAnswer()['user'])
        ..on('GET /site/info', {'code': 'demo', 'name': 'Demo School', 'primaryColor': '#0E5A63', 'parentLogin': false});
      SharedPreferences.setMockInitialValues({'lock_enabled': true, 'intro_seen': true});
      final prefs = AppPrefs(await SharedPreferences.getInstance());
      final kv = MemorySecureKv();
      final store = SecureStore(kv);
      await store.writeSite(_siteAddress);
      await store.writeSiteInfo(_info);
      final saved = _switchAnswer()['user'] as Map<String, dynamic>;
      await store.writeMeJson(saved);
      await store.writeTokens(AuthTokens(accessToken: 'new-access', refreshToken: 'new-refresh', expiresAt: DateTime.now().add(const Duration(minutes: 10)), sessionId: 'sess-2'));
      await prefs.setPrimersDone(_sibling, true);
      final c = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(clientFor(api)),
          secureStoreProvider.overrideWithValue(store),
          prefsProvider.overrideWithValue(prefs),
          pushServiceProvider.overrideWith((ref) => _QuietPush(ref)),
          restartedProvider.overrideWithValue(true),
          splashMinDurationProvider.overrideWithValue(const Duration(hours: 1)),
        ],
      );
      addTearDown(c.dispose);
      c.listen(sessionProvider, (_, _) {});
      for (var i = 0; i < 50 && !c.read(sessionProvider).ready; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final s = c.read(sessionProvider);
      expect(s.ready, isTrue, reason: 'a restart must not wait for the one-hour splash');
      expect(s.signedIn, isTrue);
      expect(s.me!.id, _sibling);
      expect(s.locked, isFalse, reason: 'the person is already inside; the lock is for coming back to the app');
      expect(s.primerStage, primerStageDone);
      expect(targetRouteFor(s), Routes.home);
      expect(c.read(tokenManagerProvider).current!.accessToken, 'new-access');
    });
  });

  group('AppRoot', () {
    testWidgets('a reset throws every provider away, keeps the overrides, and passes the route to open', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = AppPrefs(await SharedPreferences.getInstance());
      final counter = NotifierProvider<_Counter, int>(_Counter.new);
      var builds = 0;
      await tester.pumpWidget(
        AppRoot(
          overrides: [prefsProvider.overrideWithValue(prefs)],
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Consumer(
              builder: (context, ref, _) {
                builds++;
                return Column(
                  children: [
                    Text('count ${ref.watch(counter)} restarted ${ref.watch(restartedProvider)} route ${ref.watch(bootRouteProvider)} prefs ${identical(ref.watch(prefsProvider), prefs)}'),
                    GestureDetector(onTap: () => ref.read(counter.notifier).state++, child: const Text('add')),
                    GestureDetector(onTap: () => ref.read(appResetProvider)(openRoute: '/homework/1'), child: const Text('reset')),
                  ],
                );
              },
            ),
          ),
        ),
      );
      expect(find.text('count 0 restarted false route null prefs true'), findsOneWidget);
      await tester.tap(find.text('add'));
      await tester.tap(find.text('add'));
      await tester.pump();
      expect(find.text('count 2 restarted false route null prefs true'), findsOneWidget);

      await tester.tap(find.text('reset'));
      await tester.pump();
      expect(find.text('count 0 restarted true route /homework/1 prefs true'), findsOneWidget, reason: 'state is gone, the overrides are not');
      expect(builds, greaterThan(2));
    });
  });

  group('a notification for another child', () {
    Future<(GoRouter, _Rig)> start(WidgetTester tester, {required String? recipient, String? route = '/homework/h1', bool switchFails = false}) async {
      final rig = await _Rig.create();
      if (switchFails) {
        rig.api.on('POST /auth/family/switch', {'type': 'about:blank', 'title': 'x', 'status': 403, 'code': 'NOT_IN_FAMILY'}, status: 403);
      } else {
        rig.api.on('POST /auth/family/switch', _switchAnswer());
      }
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('start page'))),
          GoRoute(path: Routes.home, builder: (_, _) => const Scaffold(body: Text('home page'))),
          GoRoute(path: '/homework/:id', builder: (_, s) => Scaffold(body: Text('homework ${s.pathParameters['id']}'))),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(container: rig.container, child: MaterialApp.router(routerConfig: router)));
      await tester.pump();
      return (router, rig);
    }

    final refProvider = Provider<Ref>((ref) => ref);

    testWidgets('for the child who is signed in it just opens the screen', (tester) async {
      final (router, rig) = await start(tester, recipient: null);
      final c = rig.container;
      c.read(pendingRouteProvider.notifier).set('/homework/h1');
      c.read(pendingRecipientProvider.notifier).set(loadMe('student_family').id);
      consumePendingNotification(c.read(refProvider), router);
      await tester.pumpAndSettle();
      expect(find.text('homework h1'), findsOneWidget);
      expect(rig.api.count('POST', '/auth/family/switch'), 0);
      expect(c.read(pendingRouteProvider), isNull);
      expect(c.read(pendingRecipientProvider), isNull);
    });

    testWidgets('for another child it switches to that child first and hands the screen to the new app', (tester) async {
      final (router, rig) = await start(tester, recipient: _sibling);
      final c = rig.container;
      c.read(pendingRecipientProvider.notifier).set(_sibling);
      c.read(pendingRouteProvider.notifier).set('/homework/h1');
      consumePendingNotification(c.read(refProvider), router);
      await tester.pumpAndSettle();
      expect(rig.api.find('POST', '/auth/family/switch')!.body, {'userId': _sibling});
      expect(rig.log.last, 'reset:/homework/h1', reason: 'the new app opens the screen once it is up');
      expect(find.text('homework h1'), findsNothing, reason: 'not on the previous child\'s account');
    });

    testWidgets('when the switch fails the person lands on the home screen and carries on', (tester) async {
      final (router, rig) = await start(tester, recipient: _sibling, switchFails: true);
      final c = rig.container;
      c.read(pendingRecipientProvider.notifier).set(_sibling);
      c.read(pendingRouteProvider.notifier).set('/homework/h1');
      consumePendingNotification(c.read(refProvider), router);
      await tester.pumpAndSettle();
      expect(find.text('home page'), findsOneWidget);
      expect(find.text('homework h1'), findsNothing);
      expect(rig.log, isEmpty, reason: 'no restart');
      expect(rig.tokens.current!.accessToken, 'old-access');
    });

    testWidgets('it waits until the person is in the app (locked or still signing in)', (tester) async {
      final rig = await _Rig.create(locked: true);
      final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('start page')))]);
      addTearDown(router.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(container: rig.container, child: MaterialApp.router(routerConfig: router)));
      rig.container.read(pendingRecipientProvider.notifier).set(_sibling);
      rig.container.read(pendingRouteProvider.notifier).set('/homework/h1');
      consumePendingNotification(rig.container.read(Provider<Ref>((ref) => ref)), router);
      await tester.pump();
      expect(rig.api.requests, isEmpty);
      expect(rig.container.read(pendingRouteProvider), '/homework/h1', reason: 'kept for later');
      expect(rig.container.read(pendingRecipientProvider), _sibling);
    });

    test('the push payload carries the child the notification is for, and only a sane id is accepted', () {
      final d = PushData.fromMap({'notificationId': 'n1', 'type': 'homework.assigned', 'route': '/homework/h1', 'recipientUserId': _sibling});
      expect(d.recipientUserId, _sibling);
      expect(PushData.fromPayload(d.toPayload())!.recipientUserId, _sibling, reason: 'a foreground notification keeps it through the local notification');
      expect(PushData.fromMap({'type': 'x'}).recipientUserId, isNull);
      expect(isSafeUserId(_sibling), isTrue);
      expect(isSafeUserId('../../etc'), isFalse);
      expect(isSafeUserId('a b'), isFalse);
      expect(isSafeUserId(null), isFalse);
    });
  });
}

class _Counter extends Notifier<int> {
  @override
  int build() => 0;
  @override
  set state(int v) => super.state = v;
  @override
  int get state => super.state;
}

class _LockedSession extends _HomeSession {
  _LockedSession(super.me);
  @override
  AppSession build() => super.build().copyWith(locked: true);
}
