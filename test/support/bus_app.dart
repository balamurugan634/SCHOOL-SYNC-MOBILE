import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/connectivity.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/push/push_service.dart';
import 'package:schoolsync/core/storage/prefs.dart';
import 'package:schoolsync/core/storage/secure_store.dart';
import 'package:schoolsync/core/util/site_address.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/bus/live_map.dart';
import 'package:schoolsync/features/bus/live_providers.dart';
import 'package:schoolsync/features/driver/driver_providers.dart';
import 'package:schoolsync/features/driver/running_trip_screen.dart';
import 'package:schoolsync/router/app_router.dart';
import 'package:schoolsync/router/routes_driver.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bus_support.dart';
import 'fake_api.dart';
import 'learner_harness.dart';

/// A signed-in session that is past every onboarding step, so the real router lands on the role's home.
class HomeSession extends SessionController {
  HomeSession(this.me, {this.transportOn = true});
  final Me me;
  final bool transportOn;

  @override
  AppSession build() => AppSession(
    ready: true,
    introSeen: true,
    site: const SiteAddress(baseUrl: 'https://demo.example.test', input: 'demo', tenantCode: 'demo'),
    siteInfo: SiteInfo(
      code: 'demo',
      name: 'Green Valley Public School',
      primaryColor: '#0E5A63',
      features: SiteFeatures(transport: transportOn),
    ),
    auth: AuthStatus.signedIn,
    me: me,
    primerStage: primerStageDone,
    tourSeen: true,
  );

  /// Sign out the way the session does (the user is gone, the router sends the person to login).
  void signOut() => state = state.copyWith(auth: AuthStatus.signedOut, me: null);
}

/// The whole real router (shell, tabs, pushed routes) around fakes: no plugin is touched.
Future<ProviderContainer> pumpRealApp(
  WidgetTester tester, {
  required BusFakeApi api,
  required Me me,
  FakeGateway? gateway,
  MemoryPointStore? store,
  ManualClock? clock,
  double textScale = 1,
  bool fit = false,
  Brightness brightness = Brightness.light,
  bool transportOn = true,
  Size size = const Size(1080, 5400),
  List<Override> overrides = const [],
}) async {
  // Tall on purpose: lists are lazy, and these tests are about what is on a screen, not about scrolling.
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = AppPrefs(await SharedPreferences.getInstance());
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        apiClientProvider.overrideWithValue(clientFor(api)),
        secureStoreProvider.overrideWithValue(SecureStore(MemorySecureKv())),
        prefsProvider.overrideWithValue(prefs),
        sessionProvider.overrideWith(() => HomeSession(me, transportOn: transportOn)),
        onlineProvider.overrideWith(TestOnline.new),
        pushServiceProvider.overrideWith(QuietPush.new),
        locationGatewayProvider.overrideWithValue(gateway ?? FakeGateway()),
        pointStoreProvider.overrideWithValue(store ?? MemoryPointStore()),
        busMapBuilderProvider.overrideWithValue(fakeBusMap),
        if (clock != null) ...[busClockProvider.overrideWithValue(clock.read), busScheduleProvider.overrideWithValue(clock.schedule)],
        ...overrides,
      ],
      child: Consumer(
        builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          return MaterialApp.router(
            debugShowCheckedModeBanner: false,
            routerConfig: ref.watch(routerProvider),
            theme: buildTheme(kDefaultBrand, brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: fit ? ViewportFit(child: child!) : child!,
            ),
          );
        },
      ),
    ),
  );
  await tester.pump();
  return container;
}

/// Pump enough frames for futures and short animations without waiting on endless ones.
Future<void> settle(WidgetTester tester, [int steps = 10]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> leaveApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

/// Opens the running-trip screen directly (not through the router).
Widget runningTripFor(String tripId) => RunningTripScreen(tripId: tripId);

String tripPath(String id) => DriverRoutes.trip(id);

GoRouter routerOf(ProviderContainer c) => c.read(routerProvider);

/// Push without the notification plugin (the Account tab asks it whether notifications are allowed).
class QuietPush extends PushService {
  QuietPush(super.ref);
  @override
  Future<bool> isPermissionGranted() async => true;
  @override
  Future<void> start() async {}
}
