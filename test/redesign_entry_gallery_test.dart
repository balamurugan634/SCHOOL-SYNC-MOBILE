import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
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
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/auth/change_password_screen.dart';
import 'package:schoolsync/features/auth/forgot_password_screen.dart';
import 'package:schoolsync/features/auth/login_screen.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/auth/sessions_screen.dart';
import 'package:schoolsync/features/more/more_screen.dart';
import 'package:schoolsync/features/notifications/notification_settings_screen.dart';
import 'package:schoolsync/features/notifications/notifications_screen.dart';
import 'package:schoolsync/features/onboarding/connect_school_screen.dart';
import 'package:schoolsync/features/onboarding/intro_screen.dart';
import 'package:schoolsync/features/onboarding/primer_screens.dart';
import 'package:schoolsync/features/onboarding/update_required_screen.dart';
import 'package:schoolsync/features/profile/profile_details_screen.dart';
import 'package:schoolsync/features/profile/settings_screen.dart';
import 'package:schoolsync/features/security/app_lock.dart';
import 'package:schoolsync/features/security/lock_screen.dart';
import 'package:schoolsync/features/splash/splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api.dart';
import 'support/fonts.dart';

/// The pictures of the entry and account screens (splash, welcome pages, find school, sign in, reset password, app lock, primers,
/// More, Profile / Settings, notifications, signed-in devices, my details): real theme, real fonts, no emulator.
///
/// Not part of the normal test run. Render with:
///
///     REDESIGN_GALLERY=1 flutter test test/redesign_entry_gallery_test.dart
///     (optional) REDESIGN_GALLERY_OUT=/some/folder     default build/redesign-entry-gallery
///
/// Every screen is written three times at 390 px wide: `<name>-light.png`, `<name>-dark.png` and `<name>-text200.png` (light, 200 % text).
final String? _skip = Platform.environment['REDESIGN_GALLERY'] == '1' ? null : 'Set REDESIGN_GALLERY=1 to render the entry gallery.';
final String _out = Platform.environment['REDESIGN_GALLERY_OUT'] ?? 'build/redesign-entry-gallery';

final double _width = double.parse(Platform.environment['GALLERY_WIDTH'] ?? '390');
final bool _fit = Platform.environment['GALLERY_FIT'] == '1';
const double _ratio = 2;

class _Session extends SessionController {
  _Session(this.value);
  final AppSession value;
  @override
  AppSession build() => value;
}

class _Bio extends BiometricService {
  @override
  Future<BiometricKind> kind() async => BiometricKind.fingerprint;
  @override
  Future<bool> isSupported() async => true;
  @override
  Future<bool> authenticate(String reason) async => false;
}

class _QuietPush extends PushService {
  _QuietPush(super.ref);
  @override
  Future<bool> isPermissionGranted() async => true;
  @override
  Future<void> start() async {}
}

/// Never answers: the screen stays in its loading state.
class _HangApi extends FakeApi {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) => Completer<ResponseBody>().future;
}

const Map<String, dynamic> _siteJson = {
  'code': 'demo',
  'name': 'Green Valley International School',
  'shortName': 'Green Valley',
  'logoUrl': null,
  'primaryColor': '#0E5A63',
  'accentColor': null,
  'timezone': 'Asia/Kolkata',
  'locale': 'en',
  'currency': 'INR',
  'features': {'fees': true, 'transport': true, 'library': false, 'onlinePayments': false, 'studentLogin': true},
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
AppSession _signedIn(String role) => AppSession(
  ready: true,
  auth: AuthStatus.signedIn,
  me: _me(role),
  siteInfo: _site(),
  tourSeen: true,
  site: const SiteAddress(baseUrl: 'https://greenvalley.schoolsync.app', input: 'greenvalley', tenantCode: 'demo'),
);

Json _notifications() {
  final d = (jsonDecode(File('test/fixtures/api/notifications.json').readAsStringSync()) as Map).cast<String, dynamic>();
  final items = (d['data'] as List).cast<Map<String, dynamic>>();
  // The recorded notifications are moved to "today" and "yesterday" so the day groups show.
  final base = appNow();
  final stamps = [
    base.subtract(const Duration(minutes: 12)),
    base.subtract(const Duration(hours: 2)),
    base.subtract(const Duration(days: 1, hours: 1)),
    base.subtract(const Duration(days: 1, hours: 2)),
    base.subtract(const Duration(days: 2)),
  ];
  for (final (i, n) in items.indexed) {
    n['createdAt'] = stamps[i % stamps.length].toUtc().toIso8601String();
  }
  return d;
}

FakeApi _dataApi() {
  final api = FakeApi();
  api.fallback = (r) {
    switch (r.path) {
      case '/site/info':
        return (200, _siteJson);
      case '/notifications':
        return (200, _notifications());
      case '/notifications/unread-count':
        return (200, {'unread': 3});
      case '/notifications/preferences':
        return (200, jsonDecode(File('test/fixtures/api/notification_prefs.json').readAsStringSync()));
      case '/me/profile':
        final p = (jsonDecode(File('test/fixtures/api/profile_student.json').readAsStringSync()) as Map).cast<String, dynamic>();
        p['phone'] = '+91 98765 43210';
        p['email'] = 'ishaan.bose@example.com';
        return (200, p);
      case '/auth/sessions':
        final now = appNow();
        return (
          200,
          {
            'data': [
              {
                'id': 's1',
                'platform': 'android',
                'deviceName': 'Pixel 8',
                'appVersion': '1.4.0',
                'createdAt': now.toUtc().toIso8601String(),
                'lastUsedAt': now.toUtc().toIso8601String(),
                'current': true,
              },
              {
                'id': 's2',
                'platform': 'ios',
                'deviceName': 'iPhone 13',
                'appVersion': '1.3.2',
                'createdAt': now.toUtc().toIso8601String(),
                'lastUsedAt': now.subtract(const Duration(hours: 5)).toUtc().toIso8601String(),
                'current': false,
              },
              {
                'id': 's3',
                'platform': 'web',
                'deviceName': null,
                'appVersion': null,
                'createdAt': now.toUtc().toIso8601String(),
                'lastUsedAt': now.subtract(const Duration(days: 3)).toUtc().toIso8601String(),
                'current': false,
              },
            ],
          },
        );
      case '/auth/login':
        return (401, {'title': 'Unauthorized', 'code': 'INVALID_CREDENTIALS', 'status': 401});
    }
    return (404, {'title': 'No fixture for ${r.path}', 'code': 'NOT_FOUND', 'status': 404});
  };
  return api;
}

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 90)));
    await tester.pump(const Duration(milliseconds: 150));
  }
}

class _Shot {
  const _Shot(this.name, this.screen, {required this.session, this.height = 844, this.api, this.act, this.brand = const Color(0xFF0E5A63), this.hang = false, this.shell = false});
  final String name;
  final Widget Function() screen;
  final AppSession session;
  final double height;
  final FakeApi Function()? api;
  final Future<void> Function(WidgetTester tester)? act;
  final Color brand;
  final bool hang;

  /// Wrap in a Scaffold (tab bodies are not scaffolds themselves).
  final bool shell;
}

Future<void> _render(WidgetTester tester, _Shot shot, String suffix, Brightness brightness, double textScale) async {
  tester.view.physicalSize = Size(_width * _ratio, shot.height * _ratio);
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  PlayOnce.reset();
  // A picture left in flutter_svg's cache by the previous test was disposed with it: start every picture clean.
  svg.cache.clear();
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();

  SharedPreferences.setMockInitialValues({});
  final prefs = AppPrefs(await SharedPreferences.getInstance());
  final api = shot.hang ? _HangApi() : (shot.api?.call() ?? _dataApi());
  final key = GlobalKey();
  final overrides = <Override>[
    apiClientProvider.overrideWithValue(clientFor(api)),
    secureStoreProvider.overrideWithValue(SecureStore(MemorySecureKv())),
    prefsProvider.overrideWithValue(prefs),
    sessionProvider.overrideWith(() => _Session(shot.session)),
    developerOptionsEnabledProvider.overrideWithValue(false),
    biometricServiceProvider.overrideWithValue(_Bio()),
    pushServiceProvider.overrideWith(_QuietPush.new),
  ];
  Widget screen = shot.screen();
  if (shot.shell) screen = Scaffold(body: screen);

  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: overrides,
      child: RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(shot.brand, brightness),
          builder: (context, child) {
            const bar = EdgeInsets.only(top: 28, bottom: 12);
            final mq = MediaQuery.of(context);
            final inner = MediaQuery(
              data: mq.copyWith(padding: bar, viewPadding: bar, textScaler: TextScaler.linear(textScale)),
              child: child!,
            );
            return _fit ? Builder(builder: (c) => ViewportFit(child: inner)) : inner;
          },
          home: screen,
        ),
      ),
    ),
  );
  await _settle(tester);
  if (shot.act != null) {
    await shot.act!(tester);
    await _settle(tester);
  }
  expect(tester.takeException(), isNull, reason: '${shot.name} $suffix threw');

  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  Directory(_out).createSync(recursive: true);
  File('$_out/${shot.name}-$suffix.png').writeAsBytesSync(bytes!);
}

void _gallery(_Shot shot, {bool dark = true, bool big = true}) {
  testWidgets('${shot.name} light', (t) => _render(t, shot, 'light', Brightness.light, 1));
  if (dark) testWidgets('${shot.name} dark', (t) => _render(t, shot, 'dark', Brightness.dark, 1));
  if (big) testWidgets('${shot.name} text200', (t) => _render(t, shot, 'text200', Brightness.light, 2));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('entry and account gallery', () {
    final realNow = appNow;
    setUpAll(() async {
      await loadAppFonts();
      await loadIconFont();
      appNow = () => DateTime(2026, 10, 22, 11, 0);
    });
    tearDownAll(() => appNow = realNow);

    _gallery(_Shot('01-splash', () => const SplashScreen(), session: _none));
    _gallery(_Shot('02-intro-1', () => const IntroScreen(), session: _none));
    _gallery(
      _Shot(
        '03-intro-3',
        () => const IntroScreen(),
        session: _none,
        act: (t) async {
          await t.tap(find.text('Next'));
          await _settle(t, rounds: 8);
          await t.tap(find.text('Next'));
          await _settle(t, rounds: 8);
        },
      ),
    );
    _gallery(_Shot('04-connect-entry', () => const ConnectSchoolScreen(), session: _none));
    _gallery(
      _Shot(
        '05-connect-verifying',
        () => const ConnectSchoolScreen(),
        session: _none,
        hang: true,
        act: (t) async {
          await t.enterText(find.byType(TextField), 'greenvalley');
          await t.pump();
          await t.tap(find.text('Find my school'));
          await t.pump(const Duration(milliseconds: 400));
        },
      ),
    );
    _gallery(
      _Shot(
        '06-connect-error',
        () => const ConnectSchoolScreen(),
        session: _none,
        api: () => FakeApi()..fallback = (r) => (404, {'title': 'Not found', 'code': 'SITE_NOT_FOUND', 'status': 404}),
        act: (t) async {
          await t.enterText(find.byType(TextField), 'greenvally');
          await t.pump();
          await t.tap(find.text('Find my school'));
          await _settle(t, rounds: 6);
        },
      ),
    );
    _gallery(
      _Shot(
        '07-connect-confirm',
        () => const ConnectSchoolScreen(),
        session: _none,
        act: (t) async {
          await t.enterText(find.byType(TextField), 'greenvalley');
          await t.pump();
          await t.tap(find.text('Find my school'));
          await _settle(t, rounds: 8);
        },
      ),
    );
    _gallery(_Shot('08-login', () => const LoginScreen(), session: _withSite()));
    _gallery(
      _Shot(
        '09-login-error',
        () => const LoginScreen(),
        session: _withSite(),
        act: (t) async {
          await t.enterText(find.byType(TextFormField).at(0), 'gv20260001');
          await t.enterText(find.byType(TextFormField).at(1), 'wrong-password');
          FocusManager.instance.primaryFocus?.unfocus();
          await t.pump();
          await t.tap(find.text('Sign in'));
          await _settle(t, rounds: 10);
        },
      ),
      dark: false,
    );
    _gallery(_Shot('09b-login-green', () => const LoginScreen(), session: _withSite(), brand: const Color(0xFF1B6B4F)), dark: false, big: false);
    _gallery(_Shot('10-forgot', () => const ForgotPasswordScreen(), session: _withSite()));
    _gallery(
      _Shot(
        '11-forgot-sent',
        () => const ForgotPasswordScreen(),
        session: _withSite(),
        api: () => FakeApi()..fallback = (r) => (200, {'ok': true}),
        act: (t) async {
          await t.enterText(find.byType(TextFormField), 'ishaan');
          await t.pump();
          await t.tap(find.text('Send reset link'));
          await _settle(t, rounds: 8);
        },
      ),
      dark: false,
    );
    _gallery(
      _Shot(
        '12-change-password',
        () => const ChangePasswordScreen(forced: true),
        session: _signedIn('student'),
        height: 900,
        act: (t) async {
          await t.enterText(find.byType(TextFormField).at(1), 'Sunflower');
          await t.pump();
        },
      ),
    );
    _gallery(_Shot('13-lock', () => const LockScreen(), session: _signedIn('student')));
    _gallery(_Shot('14-primer-notifications', () => const NotificationsPrimerScreen(), session: _signedIn('student')));
    _gallery(_Shot('15-primer-biometric', () => const BiometricPrimerScreen(), session: _signedIn('student')), dark: false);
    _gallery(_Shot('16-update-required', () => const UpdateRequiredScreen(), session: _withSite()), dark: false, big: false);
    _gallery(_Shot('17-more-parent', () => const MoreScreen(), session: _signedIn('parent'), shell: true, height: 900));
    _gallery(_Shot('18-profile-tab', () => const SettingsScreen(embedded: true), session: _signedIn('student'), shell: true, height: 1900));
    _gallery(
      _Shot(
        '19-sign-out-sheet',
        () => const SettingsScreen(embedded: true),
        session: _signedIn('student'),
        shell: true,
        height: 1900,
        act: (t) async {
          await t.scrollUntilVisible(find.text('Sign out'), 300, scrollable: find.byType(Scrollable).first);
          await t.tap(find.text('Sign out'));
          await _settle(t, rounds: 8);
        },
      ),
      dark: false,
    );
    _gallery(_Shot('20-notifications', () => const NotificationsScreen(), session: _signedIn('parent'), height: 900));
    _gallery(
      _Shot('21-notifications-empty', () => const NotificationsScreen(), session: _signedIn('parent'), api: () => FakeApi()..fallback = (r) => (200, {'data': <Object>[], 'nextCursor': null})),
      dark: false,
      big: false,
    );
    _gallery(_Shot('22-notifications-loading', () => const NotificationsScreen(), session: _signedIn('parent'), hang: true), dark: false, big: false);
    _gallery(_Shot('23-notification-settings', () => const NotificationSettingsScreen(), session: _signedIn('parent'), height: 900));
    _gallery(_Shot('24-sessions', () => const SessionsScreen(), session: _signedIn('student')));
    _gallery(_Shot('25-profile-details', () => const ProfileDetailsScreen(), session: _signedIn('student'), height: 900));
  }, skip: _skip);
}
