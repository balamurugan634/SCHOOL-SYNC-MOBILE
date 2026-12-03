// The whole app (real router, shell and navigation) on tablet screens. It runs in the normal test run and fails on any layout error
// (an overflow stripe, an unbounded box). With TABLET_GALLERY=<folder> it also writes a picture of every screen:
//
//   TABLET_GALLERY=/home/bala/SCHOOL-SYNC/local-screens/2026-11-tablet \
//     /home/bala/SCHOOL-SYNC/scripts/dev/heavy.sh -m 3G -- flutter test --concurrency=1 test/tablet_layout_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/connectivity.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/push/push_service.dart';
import 'package:schoolsync/core/security/biometric_service.dart';
import 'package:schoolsync/core/storage/prefs.dart';
import 'package:schoolsync/core/storage/secure_store.dart';
import 'package:schoolsync/core/util/site_address.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/security/app_lock.dart';
import 'package:schoolsync/router/app_router.dart';
import 'package:schoolsync/router/routes.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bus_app.dart';
import 'support/bus_support.dart';
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

/// The fingerprint plugin does not exist in a widget test.
class _NoBiometrics extends BiometricService {
  @override
  Future<BiometricKind> kind() async => BiometricKind.fingerprint;
  @override
  Future<bool> isSupported() async => false;
  @override
  Future<bool> authenticate(String reason) async => false;
}

final String? _gallery = Platform.environment['TABLET_GALLERY'];

/// Logical sizes: a phone (must look as before), then Galaxy Tab A 8" and 10.5", upright and sideways.
const _sizes = <String, Size>{'phone': Size(390, 844), 'tab8-port': Size(601, 962), 'tab8-land': Size(962, 601), 'tab10-port': Size(800, 1280), 'tab10-land': Size(1280, 800)};

Object? _json(String path) => jsonDecode(File(path).readAsStringSync());

class _Role {
  const _Role(this.me, {this.fixtures = const {}, this.tabs = 5, this.routes = const []});
  final String me;

  /// `GET /path` answered from this file; everything else comes from the learner fixtures (or is "not found").
  final Map<String, String> fixtures;
  final int tabs;
  final List<String> routes;
}

const _roles = <String, _Role>{
  'student': _Role('student', routes: ['/attendance', '/homework', '/timetable', '/results', '/fees', '/exams', '/announcements', '/library', '/transport', '/leave/new']),
  'teacher': _Role('teacher', fixtures: {'/dashboard/teacher': 'test/fixtures/brochure/teacher_dashboard.json', '/homework': 'test/fixtures/brochure/homework_list.json'}, routes: ['/notifications']),
  'principal': _Role(
    'principal',
    fixtures: {
      '/dashboard/management': 'test/fixtures/staff/mgmt_dashboard_principal.json',
      '/finance/summary': 'test/fixtures/staff/finance_summary.json',
      '/fees/reports/outstanding': 'test/fixtures/brochure/outstanding.json',
    },
    routes: ['/management/approvals', '/management/attendance', '/management/announcements/new'],
  ),
  'driver': _Role('driver', tabs: 2),
};

Future<void> _check(WidgetTester tester, String roleName, _Role role, String sizeName, Size size) async {
  PlayOnce.reset();
  tester.view.padding = const FakeViewPadding(top: 24 * 3);
  tester.view.viewPadding = const FakeViewPadding(top: 24 * 3);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);

  final api = BusFakeApi()..fallback = serveFixtures;
  api.on('GET /notifications/unread-count', {'unread': 3});
  for (final f in role.fixtures.entries) {
    api.on('GET ${f.key}', _json(f.value));
  }
  if (roleName == 'driver') api.on('GET /transport/driver/today', driverTodayJson());
  final Me me = loadMe(role.me);
  final app = await pumpRealApp(tester, api: api, me: me, fit: true, size: size * 3, overrides: [biometricServiceProvider.overrideWithValue(_NoBiometrics())]);

  final problems = <String>[];
  Future<void> look(String screen) async {
    await settle(tester, 12);
    final error = tester.takeException();
    if (error != null) problems.add('$screen: ${error.toString().split('\n').take(3).join(' ')}');
    final out = _gallery;
    if (out == null) return;
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final bytes = await tester.runAsync(() async {
      final image = await layer.toImage(Offset.zero & (size * 3), pixelRatio: .4);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    });
    Directory(out).createSync(recursive: true);
    File('$out/$roleName-$screen-$sizeName.png').writeAsBytesSync(bytes!);
  }

  await look('home');
  for (var i = 1; i < role.tabs; i++) {
    routerOf(app).go(Routes.tab(i));
    await look('tab$i');
  }
  routerOf(app).go(Routes.tab(0));
  await settle(tester);
  for (final path in role.routes) {
    unawaited(routerOf(app).push(path));
    await look(path.substring(1).replaceAll('/', '-'));
    if (routerOf(app).canPop()) routerOf(app).pop();
    await settle(tester, 6);
  }
  await leaveApp(tester);
  expect(problems, isEmpty, reason: '$roleName on $sizeName:\n${problems.join('\n')}');
}

const _school = SiteAddress(baseUrl: 'https://demo.example.test', input: 'demo', tenantCode: 'demo');
const _info = SiteInfo(code: 'demo', name: 'Green Valley Public School', primaryColor: '#0E5A63');

final _gates = <String, AppSession>{
  'intro': const AppSession(ready: true),
  'connect': const AppSession(ready: true, introSeen: true),
  'login': const AppSession(ready: true, introSeen: true, site: _school, siteInfo: _info),
  'locked': AppSession(ready: true, introSeen: true, site: _school, siteInfo: _info, auth: AuthStatus.signedIn, me: loadMe('student'), primerStage: primerStageDone, tourSeen: true, locked: true),
};

class _At extends SessionController {
  _At(this.session);
  final AppSession session;

  @override
  AppSession build() => session;
}

Future<void> _checkGate(WidgetTester tester, String name, AppSession session, String sizeName, Size size) async {
  PlayOnce.reset();
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = AppPrefs(await SharedPreferences.getInstance());
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        apiClientProvider.overrideWithValue(clientFor(BusFakeApi()..fallback = serveFixtures)),
        secureStoreProvider.overrideWithValue(SecureStore(MemorySecureKv())),
        prefsProvider.overrideWithValue(prefs),
        sessionProvider.overrideWith(() => _At(session)),
        onlineProvider.overrideWith(TestOnline.new),
        pushServiceProvider.overrideWith(QuietPush.new),
        biometricServiceProvider.overrideWithValue(_NoBiometrics()),
      ],
      child: Consumer(
        builder: (context, ref, _) => MaterialApp.router(
          routerConfig: ref.watch(routerProvider),
          theme: buildTheme(kDefaultBrand, Brightness.light),
          builder: (context, child) => ViewportFit(child: child!),
        ),
      ),
    ),
  );
  await settle(tester, 15);
  final error = tester.takeException();
  final out = _gallery;
  if (out != null) {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final bytes = await tester.runAsync(() async {
      final image = await layer.toImage(Offset.zero & (size * 3), pixelRatio: .4);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    });
    File('$out/gate-$name-$sizeName.png').writeAsBytesSync(bytes!);
  }
  await leaveApp(tester);
  expect(error, isNull, reason: '$name on $sizeName');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  for (final role in _roles.entries) {
    for (final size in _sizes.entries) {
      testWidgets('${role.key} fits ${size.key}', (t) => _check(t, role.key, role.value, size.key, size.value));
    }
  }

  // the screens before sign-in, and the lock, on every size (they were never seen sideways before)
  for (final gate in _gates.entries) {
    for (final size in _sizes.entries) {
      testWidgets('${gate.key} fits ${size.key}', (t) => _checkGate(t, gate.key, gate.value, size.key, size.value));
    }
  }

  testWidgets('on a tablet a pushed screen stays in one centred column', (tester) async {
    final api = BusFakeApi()..fallback = serveFixtures;
    final app = await pumpRealApp(tester, api: api, me: loadMe('student'), size: const Size(1280, 800) * 3, overrides: [biometricServiceProvider.overrideWithValue(_NoBiometrics())]);
    await settle(tester);
    unawaited(routerOf(app).push('/attendance'));
    await settle(tester, 20);
    tester.takeException();
    expect(tester.getSize(find.byType(AppBar).last).width, kPageMaxWidth);
    expect(tester.getCenter(find.byType(AppBar).last).dx, 640);
    await leaveApp(tester);
  });

  testWidgets('a tablet held sideways has the navigation at the side, upright it has the bottom bar', (tester) async {
    for (final (size, side) in [(const Size(1280, 800), true), (const Size(800, 1280), false), (const Size(390, 844), false)]) {
      final api = BusFakeApi()..fallback = serveFixtures;
      await pumpRealApp(tester, api: api, me: loadMe('student'), size: size * 3, overrides: [biometricServiceProvider.overrideWithValue(_NoBiometrics())]);
      await settle(tester);
      expect(find.byType(AppSideNav), side ? findsOneWidget : findsNothing, reason: '$size');
      expect(find.byType(AppBottomNav), side ? findsNothing : findsOneWidget, reason: '$size');
      tester.takeException();
      await leaveApp(tester);
    }
  });
}
