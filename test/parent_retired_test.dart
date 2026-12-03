import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/network/api_client.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/core/network/device_meta.dart';
import 'package:schoolsync/core/network/token_manager.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/push/push_service.dart';
import 'package:schoolsync/core/storage/prefs.dart';
import 'package:schoolsync/core/storage/secure_store.dart';
import 'package:schoolsync/core/util/site_address.dart';
import 'package:schoolsync/data/models/auth_models.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/auth/auth_messages.dart';
import 'package:schoolsync/features/auth/login_screen.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/onboarding/intro_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

const _retired = 'Parents now sign in with their child\'s student login. Ask the school office for it.';
const _site = SiteAddress(baseUrl: 'https://demo.example.test', input: 'demo', tenantCode: 'demo');

Map<String, dynamic> _problem(int status, String code, String title) => {'type': 'about:blank', 'title': title, 'status': status, 'code': code};

AppSession _withSite({bool parentLogin = false}) => AppSession(
  ready: true,
  introSeen: true,
  site: _site,
  siteInfo: SiteInfo(code: 'demo', name: 'Green Valley International School', primaryColor: '#0E5A63', parentLogin: parentLogin),
);

class _Session extends SessionController {
  _Session(this.value);
  final AppSession value;
  @override
  AppSession build() => value;
}

class _QuietPush extends PushService {
  _QuietPush(super.ref);
  @override
  Future<bool> isPermissionGranted() async => true;
  @override
  Future<void> start() async {}
}

Future<Widget> _login(FakeApi api, AppSession session) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = AppPrefs(await SharedPreferences.getInstance());
  return ProviderScope(
    retry: (_, _) => null,
    overrides: [
      apiClientProvider.overrideWithValue(clientFor(api)),
      secureStoreProvider.overrideWithValue(SecureStore(MemorySecureKv())),
      prefsProvider.overrideWithValue(prefs),
      sessionProvider.overrideWith(() => _Session(session)),
      pushServiceProvider.overrideWith(_QuietPush.new),
    ],
    child: MaterialApp(theme: buildTheme(kDefaultBrand, Brightness.light), home: const LoginScreen()),
  );
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 2, 844 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester, {int rounds = 10}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
  });
  setUp(PlayOnce.reset);

  group('login error mapping', () {
    AppException ex(int status, String code, [String title = 'x']) => AppException.fromProblem(status, _problem(status, code, title));

    test('PARENT_LOGIN_RETIRED is the guidance sentence, not a generic error', () {
      final f = describeLoginFailure(ex(403, 'PARENT_LOGIN_RETIRED', 'Forbidden'));
      expect(f.message, _retired);
      expect(f.message, parentLoginRetiredMessage);
      expect(f.parentRetired, isTrue);
      expect(f.title, isNot('Could not sign in'));
      expect(f.lockedFor, isNull);
    });

    test('the other codes keep their texts', () {
      expect(describeLoginFailure(ex(401, 'INVALID_CREDENTIALS')).message, contains('Incorrect username or password'));
      expect(describeLoginFailure(ex(401, 'INVALID_CREDENTIALS')).parentRetired, isFalse);
      expect(describeLoginFailure(ex(403, 'ACCOUNT_DISABLED')).title, 'Account disabled');
      expect(describeLoginFailure(ex(403, 'SOMETHING_ELSE', 'Not allowed')).parentRetired, isFalse, reason: 'only that code means "use the student login"');
    });
  });

  group('the sign-in screen', () {
    Future<void> fill(WidgetTester tester) async {
      await tester.enterText(find.byType(TextFormField).at(0), '9000000001');
      await tester.enterText(find.byType(TextFormField).at(1), 'Demo@12345');
      await tester.pump();
    }

    testWidgets('a parent who signs in is told to use the student login, in the words of the server', (tester) async {
      _phone(tester);
      final api = FakeApi()..on('POST /auth/login', _problem(403, 'PARENT_LOGIN_RETIRED', 'Forbidden'), status: 403);
      await tester.pumpWidget(await _login(api, _withSite()));
      await _settle(tester);
      await fill(tester);
      await tester.tap(find.text('Sign in'));
      await _settle(tester, rounds: 8);
      expect(find.text(_retired), findsOneWidget);
      expect(find.text('Parents use the student login'), findsOneWidget);
      expect(find.text('Could not sign in'), findsNothing, reason: 'not the generic failure');
      expect(find.textContaining('Incorrect username or password'), findsNothing);
      expect(tester.widget<TextField>(find.byType(TextField).at(0)).enabled, isTrue, reason: 'the form is usable again, with the student login');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the hint under the form points parents to the student login when the school has no parent sign-ins', (tester) async {
      _phone(tester);
      await tester.pumpWidget(await _login(FakeApi(), _withSite()));
      await _settle(tester);
      expect(find.text('Parents: use your child\'s student login.'), findsOneWidget);
    });

    testWidgets('a school that keeps parent sign-ins does not say that (old behaviour)', (tester) async {
      _phone(tester);
      await tester.pumpWidget(await _login(FakeApi(), _withSite(parentLogin: true)));
      await _settle(tester);
      expect(find.text('Parents: use your child\'s student login.'), findsNothing);
    });

    testWidgets('a parent session that ended because of it shows the message when the sign-in screen opens', (tester) async {
      _phone(tester);
      await tester.pumpWidget(await _login(FakeApi(), _withSite().copyWith(notice: SessionNotice.parentRetired)));
      await _settle(tester);
      expect(find.text(_retired), findsOneWidget);
      expect(find.text('Parents use the student login'), findsOneWidget);
      expect(find.text('Please sign in again'), findsNothing);
    });

    testWidgets('there is no "I am a parent" way in: one form, the student login', (tester) async {
      _phone(tester);
      await tester.pumpWidget(await _login(FakeApi(), _withSite()));
      await _settle(tester);
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(find.byType(TabBar), findsNothing);
      expect(find.textContaining(RegExp(r'I.m a parent|Parent login|Parent sign', caseSensitive: false)), findsNothing);
    });
  });

  testWidgets('the welcome pages no longer offer a parent track', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sessionProvider.overrideWith(() => _Session(const AppSession(ready: true)))],
        child: MaterialApp(theme: buildTheme(kDefaultBrand, Brightness.light), home: const IntroScreen()),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    // page 2 of 4
    await tester.tap(find.text('Next'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(find.text('Families'), findsOneWidget);
    expect(find.text('One login for the whole family'), findsOneWidget);
    expect(find.text('Parents'), findsNothing);
    expect(find.textContaining('Follow each of your children'), findsNothing);
  });

  group('a parent session that can no longer be refreshed', () {
    TokenManager managerFor(FakeApi api, MemorySecureKv kv, List<SessionEndReason> ended) {
      final ctx = ClientContext()..site = _site;
      final tokens = TokenManager(store: SecureStore(kv), bareDio: buildBaseDio(adapter: api), siteGetter: () => ctx.site, deviceGetter: () => DeviceMeta.fallback);
      tokens.onSessionEnded = ended.add;
      return tokens;
    }

    test('403 PARENT_LOGIN_RETIRED on refresh ends the session for good and says why', () async {
      final api = FakeApi()..on('POST /auth/refresh', _problem(403, 'PARENT_LOGIN_RETIRED', 'Forbidden'), status: 403);
      final kv = MemorySecureKv();
      final ended = <SessionEndReason>[];
      final tokens = managerFor(api, kv, ended);
      await tokens.save(AuthTokens(accessToken: 'a', refreshToken: 'r', expiresAt: DateTime.now().subtract(const Duration(minutes: 1)), sessionId: 's'));

      await expectLater(tokens.refreshIfStale('a'), throwsA(isA<AppException>().having((e) => e.isParentLoginRetired, 'retired', isTrue)));

      expect(ended, [SessionEndReason.parentRetired]);
      expect(tokens.hasSession, isFalse);
      expect(await SecureStore(kv).readTokens(), isNull, reason: 'the saved tokens are gone, so the next start shows the sign-in screen');
      expect(api.count('POST', '/auth/refresh'), 1, reason: 'no retry');
    });

    test('other refusals of a refresh keep their old meaning (a plain 403 does not sign anyone out)', () async {
      final api = FakeApi()..on('POST /auth/refresh', _problem(403, 'FORBIDDEN', 'Forbidden'), status: 403);
      final ended = <SessionEndReason>[];
      final tokens = managerFor(api, MemorySecureKv(), ended);
      await tokens.save(AuthTokens(accessToken: 'a', refreshToken: 'r', expiresAt: DateTime.now().subtract(const Duration(minutes: 1)), sessionId: 's'));
      await expectLater(tokens.refreshIfStale('a'), throwsA(isA<AppException>()));
      expect(ended, isEmpty);
      expect(tokens.hasSession, isTrue);
    });

    Future<(ProviderContainer, FakeApi, MemorySecureKv)> start() async {
      final api = FakeApi()
        ..on('POST /auth/refresh', _problem(403, 'PARENT_LOGIN_RETIRED', 'Forbidden'), status: 403)
        ..on('GET /site/info', {'code': 'demo', 'name': 'Demo', 'primaryColor': '#0E5A63', 'parentLogin': false})
        ..on('POST /auth/logout', {'ok': true});
      SharedPreferences.setMockInitialValues({});
      final prefs = AppPrefs(await SharedPreferences.getInstance());
      final kv = MemorySecureKv();
      final store = SecureStore(kv);
      await store.writeSite(_site);
      await store.writeSiteInfo(const SiteInfo(code: 'demo', name: 'Demo', primaryColor: '#0E5A63', parentLogin: false));
      await store.writeMeJson(loadMe('parent').raw!);
      await store.writeTokens(AuthTokens(accessToken: 'a', refreshToken: 'r', expiresAt: DateTime.now().subtract(const Duration(minutes: 1)), sessionId: 's'));
      final ctx = ClientContext()..site = _site;
      final tokens = TokenManager(store: store, bareDio: buildBaseDio(adapter: api), siteGetter: () => ctx.site, deviceGetter: () => DeviceMeta.fallback);
      final dio = buildBaseDio(adapter: api);
      dio.interceptors.addAll([TenantInterceptor(context: ctx, deviceGetter: () => DeviceMeta.fallback), AuthInterceptor(tokens: tokens, dio: dio), ErrorMappingInterceptor()]);
      final c = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(ApiClient(dio: dio, tokens: tokens)),
          tokenManagerProvider.overrideWithValue(tokens),
          secureStoreProvider.overrideWithValue(store),
          prefsProvider.overrideWithValue(prefs),
          pushServiceProvider.overrideWith(_QuietPush.new),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
        ],
      );
      addTearDown(c.dispose);
      return (c, api, kv);
    }

    test('while the app starts: the parent lands on the sign-in screen with the message', () async {
      final (c, _, kv) = await start();
      c.listen(sessionProvider, (_, _) {});
      for (var i = 0; i < 100 && !c.read(sessionProvider).ready; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final s = c.read(sessionProvider);
      expect(s.ready, isTrue);
      expect(s.signedIn, isFalse);
      expect(s.notice, SessionNotice.parentRetired);
      expect(await SecureStore(kv).readTokens(), isNull);
      expect(await SecureStore(kv).readMe(), isNull);
    });

    test('while the app is in use: the session ends and the sign-in screen shows the message', () async {
      final (c, _, _) = await start();
      c.listen(sessionProvider, (_, _) {});
      // the app is open with a signed-in parent; the next refresh is refused
      for (var i = 0; i < 100 && !c.read(sessionProvider).ready; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      c.read(tokenManagerProvider).onSessionEnded!(SessionEndReason.parentRetired);
      expect(c.read(sessionProvider).signedIn, isFalse);
      expect(c.read(sessionProvider).notice, SessionNotice.parentRetired);
    });
  });

  test('the dev API answers what the app expects (guards the wire format)', () {
    // the server's problem document: `title` is the sentence, `code` the machine word
    final ex = AppException.fromProblem(403, jsonDecode(jsonEncode({'type': 'about:blank', 'title': _retired, 'status': 403, 'code': 'PARENT_LOGIN_RETIRED'})));
    expect(ex.isParentLoginRetired, isTrue);
    expect(ex.kind, ErrorKind.forbidden);
    expect(ex.displayMessage, _retired);
  });
}
