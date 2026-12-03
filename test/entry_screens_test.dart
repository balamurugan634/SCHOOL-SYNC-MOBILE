import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/config/dev_options.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/push/push_service.dart';
import 'package:schoolsync/core/security/biometric_service.dart';
import 'package:schoolsync/core/storage/prefs.dart';
import 'package:schoolsync/core/storage/secure_store.dart';
import 'package:schoolsync/core/util/format.dart';
import 'package:schoolsync/core/util/site_address.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/notifications.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/auth/change_password_screen.dart';
import 'package:schoolsync/features/auth/forgot_password_screen.dart';
import 'package:schoolsync/features/auth/login_screen.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/more/more_screen.dart';
import 'package:schoolsync/features/notifications/notification_settings_screen.dart';
import 'package:schoolsync/features/notifications/notifications_screen.dart';
import 'package:schoolsync/features/onboarding/connect_school_screen.dart';
import 'package:schoolsync/features/onboarding/entry_widgets.dart';
import 'package:schoolsync/features/onboarding/intro_screen.dart';
import 'package:schoolsync/features/profile/account_widgets.dart';
import 'package:schoolsync/features/profile/settings_screen.dart';
import 'package:schoolsync/features/security/app_lock.dart';
import 'package:schoolsync/features/splash/splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api.dart';
import 'support/fonts.dart';

/// The entry and account screens after the visual refresh: behaviour is unchanged, so these tests pin what the new motion and
/// layout add (page dots, loading states, unread dots, day groups, confirm sheets) and that every screen survives 200 % text.

class _Session extends SessionController {
  _Session(this.value);
  final AppSession value;
  bool introCompleted = false;

  @override
  AppSession build() => value;

  @override
  Future<void> completeIntro() async => introCompleted = true;
}

class _Bio extends BiometricService {
  @override
  Future<BiometricKind> kind() async => BiometricKind.fingerprint;
  @override
  Future<bool> isSupported() async => true;
}

class _QuietPush extends PushService {
  _QuietPush(super.ref);
  @override
  Future<bool> isPermissionGranted() async => true;
  @override
  Future<void> start() async {}
}

/// Never answers: the screen under test stays in its loading state.
class _HangApi extends FakeApi {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) => Completer<ResponseBody>().future;
}

const _siteJson = <String, dynamic>{
  'code': 'demo',
  'name': 'Green Valley International School',
  'primaryColor': '#0E5A63',
  'features': {'fees': true, 'transport': true, 'library': true, 'onlinePayments': false, 'studentLogin': true},
  'readOnly': false,
  'api': {'version': '1.0.0', 'minAppVersion': '1.0.0'},
};

SiteInfo _site() => SiteInfo.fromJson(_siteJson);
Me _me(String role) => Me.fromJson((jsonDecode(File('test/fixtures/me_$role.json').readAsStringSync()) as Map).cast<String, dynamic>());
const _none = AppSession(ready: true, introSeen: false);
AppSession _withSite() => AppSession(
  ready: true,
  introSeen: true,
  site: const SiteAddress(baseUrl: 'https://greenvalley.schoolsync.app', input: 'greenvalley', tenantCode: 'demo'),
  siteInfo: _site(),
);
AppSession _signedIn(String role) => AppSession(ready: true, auth: AuthStatus.signedIn, me: _me(role), siteInfo: _site(), tourSeen: true);

Future<(Widget, _Session)> _host(
  Widget screen, {
  AppSession session = _none,
  FakeApi? api,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool still = false,
  GlobalKey? boundary,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = AppPrefs(await SharedPreferences.getInstance());
  final controller = _Session(session);
  final app = ProviderScope(
    retry: (_, _) => null,
    overrides: [
      apiClientProvider.overrideWithValue(clientFor(api ?? FakeApi())),
      secureStoreProvider.overrideWithValue(SecureStore(MemorySecureKv())),
      prefsProvider.overrideWithValue(prefs),
      sessionProvider.overrideWith(() => controller),
      developerOptionsEnabledProvider.overrideWithValue(false),
      biometricServiceProvider.overrideWithValue(_Bio()),
      pushServiceProvider.overrideWith(_QuietPush.new),
      ...overrides,
    ],
    child: RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        theme: buildTheme(kDefaultBrand, brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: still),
          child: child!,
        ),
        home: screen,
      ),
    ),
  );
  return (app, controller);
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

Map<String, dynamic> _n(String id, {required bool read, required DateTime at, String category = 'homework'}) => {
  'id': id,
  'type': 'homework.assigned',
  'category': category,
  'title': 'Notice $id',
  'body': 'Something happened',
  'read': read,
  'data': {'route': '/homework/$id'},
  'createdAt': at.toUtc().toIso8601String(),
};

/// The colour of one pixel of what [key] paints (logical pixels, the view is 390 x 844).
Future<Color> _pixel(WidgetTester tester, GlobalKey key, int x, int y) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final color = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    image.dispose();
    final i = (y * image.width + x) * 4;
    return Color.fromARGB(data.getUint8(i + 3), data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
  });
  return color!;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
  });
  setUp(PlayOnce.reset);

  group('splash', () {
    testWidgets('shows the name and settles (no endless animation)', (tester) async {
      _phone(tester);
      final (app, _) = await _host(const SplashScreen());
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      expect(find.text('SchoolSync'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with reduce motion it is complete after a short fade', (tester) async {
      _phone(tester);
      final (app, _) = await _host(const SplashScreen(), still: true);
      await tester.pumpWidget(app);
      await tester.pump(Motion.reduced + const Duration(milliseconds: 20));
      final fade = tester.widget<Opacity>(find.ancestor(of: find.text('SchoolSync'), matching: find.byType(Opacity)).first);
      expect(fade.opacity, 1);
    });
  });

  group('welcome pages', () {
    testWidgets('the dots follow the page, Next moves on, the last page says Get started and hides Skip', (tester) async {
      _phone(tester);
      final (app, session) = await _host(const IntroScreen());
      await tester.pumpWidget(app);
      await _settle(tester);
      expect(find.byType(AnimatedDots), findsOneWidget);
      expect(tester.widget<AnimatedDots>(find.byType(AnimatedDots)).index, 0);
      expect(find.text('Next'), findsOneWidget);
      expect(find.text('Skip').hitTestable(), findsOneWidget);

      for (var i = 1; i <= 3; i++) {
        await tester.tap(find.text('Next'));
        await _settle(tester, rounds: 6);
        expect(tester.widget<AnimatedDots>(find.byType(AnimatedDots)).index, i);
      }
      expect(find.text('Get started'), findsOneWidget);
      expect(find.text('Next'), findsNothing);
      expect(find.text('Skip').hitTestable(), findsNothing);

      await tester.tap(find.text('Get started'));
      await _settle(tester, rounds: 2);
      expect(session.introCompleted, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the active dot is the long one', (tester) async {
      _phone(tester);
      final (app, _) = await _host(const Scaffold(body: Center(child: AnimatedDots(count: 3, index: 1))));
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      final widths = [for (final c in tester.widgetList<AnimatedContainer>(find.byType(AnimatedContainer))) c.constraints?.maxWidth];
      expect(widths, [8, 24, 8]);
    });

    testWidgets('Skip finishes the intro', (tester) async {
      _phone(tester);
      final (app, session) = await _host(const IntroScreen());
      await tester.pumpWidget(app);
      await _settle(tester);
      await tester.tap(find.text('Skip'));
      await _settle(tester, rounds: 2);
      expect(session.introCompleted, isTrue);
    });
  });

  group('find your school', () {
    testWidgets('while the school is being verified the field is locked, a placeholder card shows and the button spins', (tester) async {
      _phone(tester);
      final (app, _) = await _host(const ConnectSchoolScreen(), api: _HangApi());
      await tester.pumpWidget(app);
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'greenvalley');
      await tester.pump();
      await tester.tap(find.text('Find my school'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Looking for your school...'), findsOneWidget);
      expect(find.byType(SkeletonCard), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    });

    testWidgets('a school that is not found shows a friendly banner, and typing clears it', (tester) async {
      _phone(tester);
      final api = FakeApi()..fallback = (r) => (404, {'title': 'Not found', 'code': 'SITE_NOT_FOUND', 'status': 404});
      final (app, _) = await _host(const ConnectSchoolScreen(), api: api);
      await tester.pumpWidget(app);
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'greenvally');
      await tester.pump();
      await tester.tap(find.text('Find my school'));
      await _settle(tester, rounds: 6);
      expect(find.text('School not found'), findsOneWidget);
      expect(find.text('Looking for your school...'), findsNothing);
      await tester.enterText(find.byType(TextField), 'greenvalley');
      await _settle(tester, rounds: 4);
      expect(find.text('School not found'), findsNothing);
    });

    testWidgets('a found school is shown as a card to confirm', (tester) async {
      _phone(tester);
      final api = FakeApi()..fallback = (r) => (200, _siteJson);
      final (app, _) = await _host(const ConnectSchoolScreen(), api: api);
      await tester.pumpWidget(app);
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'greenvalley');
      await tester.pump();
      await tester.tap(find.text('Find my school'));
      await _settle(tester, rounds: 8);
      expect(find.text('Is this your school?'), findsOneWidget);
      expect(find.text('Green Valley International School'), findsOneWidget);
      expect(find.text('Continue to ${_site().displayName}'), findsOneWidget);
      expect(find.text('Not my school'), findsOneWidget);
    });
  });

  group('sign in', () {
    Future<void> fill(WidgetTester tester) async {
      await tester.enterText(find.byType(TextFormField).at(0), 'gv20260001');
      await tester.enterText(find.byType(TextFormField).at(1), 'wrong-password');
      await tester.pump();
    }

    testWidgets('shows the school name, and the password can be shown and hidden', (tester) async {
      _phone(tester);
      final (app, _) = await _host(const LoginScreen(), session: _withSite());
      await tester.pumpWidget(app);
      await _settle(tester);
      expect(find.text('Green Valley International School'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField).at(1)).obscureText, isTrue);
      await tester.tap(find.byTooltip('Show password'));
      await _settle(tester, rounds: 3);
      expect(tester.widget<TextField>(find.byType(TextField).at(1)).obscureText, isFalse);
      expect(find.byTooltip('Hide password'), findsOneWidget);
    });

    testWidgets('while signing in the fields lock and the button shows a spinner of the same width', (tester) async {
      _phone(tester);
      final (app, _) = await _host(const LoginScreen(), session: _withSite(), api: _HangApi());
      await tester.pumpWidget(app);
      await _settle(tester);
      final before = tester.getSize(find.byType(PrimaryButton)).width;
      await fill(tester);
      await tester.tap(find.text('Sign in'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField).at(0)).enabled, isFalse);
      expect(tester.getSize(find.byType(PrimaryButton)).width, before);
    });

    testWidgets('wrong credentials animate an error banner in, clear the password and unlock the form', (tester) async {
      _phone(tester);
      final api = FakeApi()..fallback = (r) => (401, {'title': 'Unauthorized', 'code': 'INVALID_CREDENTIALS', 'status': 401});
      final (app, _) = await _host(const LoginScreen(), session: _withSite(), api: api);
      await tester.pumpWidget(app);
      await _settle(tester);
      expect(find.text('Could not sign in'), findsNothing);
      await fill(tester);
      await tester.tap(find.text('Sign in'));
      await _settle(tester, rounds: 8);
      expect(find.text('Could not sign in'), findsOneWidget);
      expect(find.textContaining('Incorrect username or password'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text, isEmpty);
      expect(tester.widget<TextField>(find.byType(TextField).at(0)).enabled, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty fields show inline validation and send nothing', (tester) async {
      _phone(tester);
      final api = FakeApi();
      final (app, _) = await _host(const LoginScreen(), session: _withSite(), api: api);
      await tester.pumpWidget(app);
      await _settle(tester);
      await tester.tap(find.text('Sign in'));
      await _settle(tester, rounds: 3);
      expect(find.text('Enter your username, email or phone'), findsOneWidget);
      expect(find.text('Enter your password'), findsOneWidget);
      expect(api.requests, isEmpty);
    });

    testWidgets('the shake only runs after a failure', (tester) async {
      _phone(tester);
      await tester.pumpWidget(const MaterialApp(home: Shake(trigger: 0, child: Text('x'))));
      expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
      await tester.pumpWidget(const MaterialApp(home: Shake(trigger: 1, child: Text('x'))));
      expect(find.byType(TweenAnimationBuilder<double>), findsOneWidget);
      await tester.pumpAndSettle();
    });
  });

  group('reset password', () {
    testWidgets('sends the request and cross-fades to the confirmation', (tester) async {
      _phone(tester);
      final api = FakeApi()..fallback = (r) => (200, {'ok': true});
      final (app, _) = await _host(const ForgotPasswordScreen(), session: _withSite(), api: api);
      await tester.pumpWidget(app);
      await _settle(tester);
      await tester.enterText(find.byType(TextFormField), 'ishaan');
      await tester.pump();
      await tester.tap(find.text('Send reset link'));
      await _settle(tester, rounds: 8);
      expect(find.text('Check your email'), findsOneWidget);
      expect(find.text('Send reset link'), findsNothing);
      expect(api.requests.where((r) => r.path.contains('forgot')), isNotEmpty);
    });
  });

  group('confirm sheet', () {
    Future<void> open(WidgetTester tester, void Function(bool?) onResult, {bool destructive = false}) async {
      _phone(tester);
      final (app, _) = await _host(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () async => onResult(
                  await showConfirmSheet(context, icon: Icons.logout_rounded, title: 'Sign out?', message: 'You will need your password.', confirmLabel: 'Sign out', destructive: destructive),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app);
      await tester.tap(find.text('open'));
      await _settle(tester, rounds: 6);
    }

    testWidgets('Cancel resolves to false and closes the sheet', (tester) async {
      bool? result;
      await open(tester, (r) => result = r);
      expect(find.text('Sign out?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await _settle(tester, rounds: 6);
      expect(result, isFalse);
      expect(find.text('Sign out?'), findsNothing);
    });

    testWidgets('the action resolves to true', (tester) async {
      bool? result;
      await open(tester, (r) => result = r, destructive: true);
      await tester.tap(find.text('Sign out'));
      await _settle(tester, rounds: 6);
      expect(result, isTrue);
    });
  });

  group('profile and more', () {
    testWidgets('the Profile tab groups security, notifications, appearance and school, and signing out asks first', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 2200 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final (app, _) = await _host(const Scaffold(body: SettingsScreen(embedded: true)), session: _signedIn('student'));
      await tester.pumpWidget(app);
      await _settle(tester);
      for (final t in ['Profile', 'Security', 'Change password', 'Signed-in devices', 'Notifications', 'Appearance', 'School', 'Change school', 'Sign out']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      expect(find.text('Ishaan Bose'), findsNWidgets(2), reason: 'the profile card and, for a student login, the child signed in under "Your children"');
      expect(find.text('Your children'), findsOneWidget);
      await tester.tap(find.text('Sign out'));
      await _settle(tester, rounds: 6);
      expect(find.text('Sign out?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await _settle(tester, rounds: 6);
      expect(find.text('Sign out?'), findsNothing);
    });

    testWidgets('the app lock row is a switch that reads as one control', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 2200 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final (app, _) = await _host(const Scaffold(body: SettingsScreen(embedded: true)), session: _signedIn('student'));
      await tester.pumpWidget(app);
      await _settle(tester);
      expect(find.byType(SwitchTile), findsNWidgets(2), reason: 'app lock and push');
      expect(find.textContaining('App lock'), findsOneWidget);
      final container = ProviderScope.containerOf(tester.element(find.byType(SettingsScreen)));
      expect(container.read(appLockProvider).supported, isTrue);
    });

    testWidgets('More shows the account card and grouped rows', (tester) async {
      _phone(tester);
      final (app, _) = await _host(const Scaffold(body: MoreScreen()), session: _signedIn('parent'));
      await tester.pumpWidget(app);
      await _settle(tester);
      expect(find.byType(AccountSummaryCard), findsOneWidget);
      expect(find.text('Settings and security'), findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Explore'), findsOneWidget);
    });
  });

  group('notifications inbox', () {
    final now = DateTime(2026, 10, 22, 11);
    setUp(() => appNow = () => now);
    tearDown(() => appNow = DateTime.now);

    test('groups consecutive items by day', () {
      AppNotification at(String id, DateTime d) => AppNotification.fromJson(_n(id, read: false, at: d));
      final groups = NotificationsScreen.groupByDay([
        at('1', now.subtract(const Duration(hours: 1))),
        at('2', now.subtract(const Duration(hours: 3))),
        at('3', now.subtract(const Duration(days: 1))),
        at('4', now.subtract(const Duration(days: 4))),
      ]);
      expect([for (final g in groups) g.$1], ['Today', 'Yesterday', fmtDay(now.subtract(const Duration(days: 4)))]);
      expect([for (final g in groups) g.$2.length], [2, 1, 1]);
      expect(NotificationsScreen.groupByDay(const []), isEmpty);
    });

    testWidgets('shows day headings, tinted type icons and an unread dot only on unread items', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /notifications', {
          'data': [
            _n('1', read: false, at: now.subtract(const Duration(hours: 1)), category: 'attendance'),
            _n('2', read: true, at: now.subtract(const Duration(hours: 2)), category: 'fees'),
            _n('3', read: false, at: now.subtract(const Duration(days: 1)), category: 'announcement'),
          ],
          'nextCursor': null,
        })
        ..on('GET /notifications/unread-count', {'unread': 2});
      final (app, _) = await _host(const NotificationsScreen(), session: _signedIn('parent'), api: api);
      await tester.pumpWidget(app);
      await _settle(tester);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('Notice 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('unread')), findsNWidgets(2));
      expect(find.byType(IconTile), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('while loading it shows a skeleton shaped like the inbox, then an empty state when there is nothing', (tester) async {
      _phone(tester);
      final (hang, _) = await _host(const NotificationsScreen(), session: _signedIn('parent'), api: _HangApi());
      await tester.pumpWidget(hang);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SkeletonBox), findsWidgets);
      expect(find.byType(EmptyState), findsNothing);

      final api = FakeApi()..fallback = (r) => (200, {'data': <Object>[], 'nextCursor': null});
      final (empty, _) = await _host(const NotificationsScreen(), session: _signedIn('parent'), api: api);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(empty);
      await _settle(tester);
      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.text('No notifications yet'), findsOneWidget);
    });

    testWidgets('the settings page shows one card per category with Push and Email switches', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /notifications/preferences', {
          'categories': [
            {'category': 'attendance', 'label': 'Attendance', 'push': true, 'email': false},
            {'category': 'fees', 'label': 'Fees', 'push': false, 'email': true},
          ],
        });
      final (app, _) = await _host(const NotificationSettingsScreen(), session: _signedIn('parent'), api: api);
      await tester.pumpWidget(app);
      await _settle(tester);
      expect(find.text('Attendance'), findsOneWidget);
      expect(find.text('Fees'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(4));
      expect(find.text('Push'), findsNWidgets(2));
    });

    group('WhatsApp switch', () {
      const helper = 'Messages go to the phone number the school has saved for you.';
      Map<String, dynamic> prefs({Object? whatsapp, bool omit = false}) => {
        'categories': [
          {'category': 'attendance', 'label': 'Attendance', 'push': true, 'email': false},
          {'category': 'fees', 'label': 'Fees', 'push': false, 'email': true, 'whatsapp': false},
        ],
        if (!omit) 'whatsapp': whatsapp,
      };

      Future<FakeApi> open(WidgetTester tester, Map<String, dynamic> body, {double width = 390, double textScale = 1}) async {
        tester.view.physicalSize = Size(width * 2, 900 * 2);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final api = FakeApi()
          ..on('GET /notifications/preferences', body)
          ..on('PUT /notifications/preferences', {'ok': true});
        final (app, _) = await _host(const NotificationSettingsScreen(), session: _signedIn('parent'), api: api, textScale: textScale);
        await tester.pumpWidget(app);
        await _settle(tester);
        return api;
      }

      testWidgets('is offered only for the categories the school sends on WhatsApp', (tester) async {
        await open(
          tester,
          prefs(
            whatsapp: {
              'enabled': true,
              'categories': ['attendance'],
            },
          ),
        );
        expect(find.text('WhatsApp'), findsOneWidget);
        expect(find.text(helper), findsOneWidget);
        expect(find.byType(Switch), findsNWidgets(5));
        // It sits inside the Attendance card, not the Fees one.
        final card = find.ancestor(of: find.text('WhatsApp'), matching: find.byType(AppCard));
        expect(find.descendant(of: card, matching: find.text('Attendance')), findsOneWidget);
        expect(find.descendant(of: card, matching: find.text('Fees')), findsNothing);
      });

      for (final (name, body) in <(String, Map<String, dynamic>)>[
        ('the school does not message this person on WhatsApp', prefs(whatsapp: {'enabled': false, 'categories': <String>[]})),
        ('WhatsApp is enabled but lists no category', prefs(whatsapp: {'enabled': true, 'categories': <String>[]})),
        (
          'categories are listed but WhatsApp is switched off',
          prefs(
            whatsapp: {
              'enabled': false,
              'categories': ['attendance', 'fees'],
            },
          ),
        ),
        ('an older server sends no WhatsApp block', prefs(omit: true)),
      ]) {
        testWidgets('is hidden when $name', (tester) async {
          await open(tester, body);
          expect(find.text('Attendance'), findsOneWidget);
          expect(find.text('WhatsApp'), findsNothing);
          expect(find.text(helper), findsNothing);
          expect(find.byType(Switch), findsNWidgets(4));
        });
      }

      testWidgets('turning it off and on saves whatsapp and leaves push and email alone', (tester) async {
        final api = await open(
          tester,
          prefs(
            whatsapp: {
              'enabled': true,
              'categories': ['attendance', 'fees'],
            },
          ),
        );
        bool on(String category) => tester.widget<Switch>(find.descendant(of: find.widgetWithText(InkWell, 'WhatsApp').at(category == 'attendance' ? 0 : 1), matching: find.byType(Switch))).value;
        // Attendance has no `whatsapp` in the response (on by default); Fees says false.
        expect(on('attendance'), isTrue);
        expect(on('fees'), isFalse);

        await tester.tap(find.text('WhatsApp').first);
        await _settle(tester);
        expect(on('attendance'), isFalse);
        expect(api.find('PUT', '/notifications/preferences')!.body, {
          'preferences': [
            {'category': 'attendance', 'push': true, 'email': false, 'whatsapp': false},
          ],
        });

        await tester.tap(find.text('WhatsApp').last);
        await _settle(tester);
        expect(on('fees'), isTrue);
        expect(api.find('PUT', '/notifications/preferences')!.body, {
          'preferences': [
            {'category': 'fees', 'push': false, 'email': true, 'whatsapp': true},
          ],
        });
      });

      testWidgets('push and email changes also carry the current whatsapp value', (tester) async {
        final api = await open(
          tester,
          prefs(
            whatsapp: {
              'enabled': true,
              'categories': ['attendance'],
            },
          ),
        );
        await tester.tap(find.text('Email').first);
        await _settle(tester);
        expect(api.find('PUT', '/notifications/preferences')!.body, {
          'preferences': [
            {'category': 'attendance', 'push': true, 'email': true, 'whatsapp': true},
          ],
        });
      });

      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('fits a 360 dp phone at text size $scale', (tester) async {
          await open(
            tester,
            prefs(
              whatsapp: {
                'enabled': true,
                'categories': ['attendance', 'fees'],
              },
            ),
            width: 360,
            textScale: scale,
          );
          expect(find.text('WhatsApp'), findsNWidgets(2));
          expect(find.text(helper), findsNWidgets(2));
          expect(tester.takeException(), isNull, reason: 'no overflow');
          // Every WhatsApp row and its helper text stay inside the 360 dp wide screen.
          for (final f in [find.text('WhatsApp'), find.text(helper)]) {
            for (final e in f.evaluate()) {
              final box = tester.renderObject<RenderBox>(find.byWidget(e.widget).first);
              expect(box.localToGlobal(Offset.zero).dx, greaterThanOrEqualTo(0));
              expect(box.localToGlobal(Offset(box.size.width, 0)).dx, lessThanOrEqualTo(360));
            }
          }
        });
      }
    });
  });

  group('focusing a field', () {
    /// Taps the first text field of [screen] and checks that nothing but the field itself changes: the page and its wash keep their
    /// colours (a blurred glow once greyed the whole window on an emulator), and the focus ring has no shadow.
    Future<void> check(WidgetTester tester, Widget screen, AppSession session) async {
      _phone(tester);
      final key = GlobalKey();
      final (app, _) = await _host(screen, session: session, boundary: key);
      await tester.pumpWidget(app);
      await _settle(tester);
      // Far from the field: the top wash, the status-bar area and the bottom of the page.
      final spots = [(6, 6), (383, 40), (6, 500), (200, 835)];
      final before = [for (final (x, y) in spots) await _pixel(tester, key, x, y)];
      expect(tester.widget<EditableText>(find.byType(EditableText).first).focusNode.hasFocus, isFalse);

      await tester.tap(find.byType(TextField).first);
      await _settle(tester, rounds: 4);
      expect(tester.widget<EditableText>(find.byType(EditableText).first).focusNode.hasFocus, isTrue);
      expect(find.byType(FocusGlow), findsWidgets);
      final after = [for (final (x, y) in spots) await _pixel(tester, key, x, y)];
      expect(after, before, reason: 'the page colours must not change when a field is focused');

      for (final box in tester.widgetList<DecoratedBox>(find.descendant(of: find.byType(FocusGlow), matching: find.byType(DecoratedBox)))) {
        final d = box.decoration;
        expect(d is BoxDecoration ? (d.boxShadow ?? const []) : const [], isEmpty, reason: 'the focus ring must not use a blurred shadow');
      }
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ColorFiltered), findsNothing);
      expect(tester.takeException(), isNull);
    }

    testWidgets('find your school: the page background does not change', (tester) => check(tester, const ConnectSchoolScreen(), _none));
    testWidgets('sign in: the page background does not change', (tester) => check(tester, const LoginScreen(), _withSite()));
    testWidgets('reset password: the page background does not change', (tester) => check(tester, const ForgotPasswordScreen(), _withSite()));
    testWidgets('change password: the page background does not change', (tester) => check(tester, const ChangePasswordScreen(forced: true), _signedIn('student')));

    testWidgets('the ring appears on focus and leaves again on blur, without moving the field', (tester) async {
      _phone(tester);
      final (app, _) = await _host(const ConnectSchoolScreen());
      await tester.pumpWidget(app);
      await _settle(tester);
      final rect = tester.getRect(find.byType(TextField).first);
      Color ringColor() {
        final box = tester.widgetList<AnimatedContainer>(find.descendant(of: find.byType(FocusGlow), matching: find.byType(AnimatedContainer))).first;
        return ((box.decoration! as BoxDecoration).border! as Border).top.color;
      }

      expect(ringColor().a, 0);
      await tester.tap(find.byType(TextField).first);
      await _settle(tester, rounds: 3);
      expect(ringColor().a, greaterThan(0));
      expect(tester.getRect(find.byType(TextField).first), rect);
      FocusManager.instance.primaryFocus?.unfocus();
      await _settle(tester, rounds: 3);
      expect(ringColor().a, 0);
    });
  });

  group('200 % text and dark', () {
    final screens = <String, (Widget, AppSession)>{
      'intro': (const IntroScreen(), _none),
      'connect': (const ConnectSchoolScreen(), _none),
      'login': (const LoginScreen(), _withSite()),
      'forgot': (const ForgotPasswordScreen(), _withSite()),
    };
    for (final e in screens.entries) {
      for (final (label, scale, brightness) in [('200 %', 2.0, Brightness.light), ('dark', 1.0, Brightness.dark)]) {
        testWidgets('${e.key} at $label has no overflow', (tester) async {
          _phone(tester);
          final (app, _) = await _host(e.value.$1, session: e.value.$2, textScale: scale, brightness: brightness);
          await tester.pumpWidget(app);
          await _settle(tester);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('Profile tab and More at 200 % text', (tester) async {
      _phone(tester);
      final (app, _) = await _host(const Scaffold(body: SettingsScreen(embedded: true)), session: _signedIn('student'), textScale: 2);
      await tester.pumpWidget(app);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      final (more, _) = await _host(const Scaffold(body: MoreScreen()), session: _signedIn('parent'), textScale: 2);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(more);
      await _settle(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
