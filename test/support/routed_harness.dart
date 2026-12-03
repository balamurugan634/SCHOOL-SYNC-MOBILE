import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/storage/prefs.dart';
import 'package:schoolsync/core/storage/secure_store.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_api.dart';
import 'learner_harness.dart';

/// Like `appAround`, but the app has a router with [routes], so a screen can `context.push` to other screens (stubs that
/// print where they are). The screen under test is at `/screen`; the test calls `router.push('/screen')` to open it.
Future<Widget> routedApp(
  FakeApi api,
  Me me, {
  required List<RouteBase> routes,
  void Function(GoRouter router)? onRouter,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = AppPrefs(await SharedPreferences.getInstance());
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Center(child: Text('launcher'))),
      ),
      ...routes,
    ],
  );
  onRouter?.call(router);
  return ProviderScope(
    retry: (_, _) => null,
    overrides: [
      apiClientProvider.overrideWithValue(clientFor(api)),
      secureStoreProvider.overrideWithValue(SecureStore(MemorySecureKv())),
      prefsProvider.overrideWithValue(prefs),
      sessionProvider.overrideWith(() => FixedSession(me)),
      ...overrides,
    ],
    child: MaterialApp.router(
      theme: buildTheme(kDefaultBrand, brightness),
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ),
  );
}

/// A stub destination that shows its own location.
GoRoute stubRoute(String path) => GoRoute(
  path: path,
  builder: (_, s) => Scaffold(
    appBar: AppBar(),
    body: Center(child: Text('at ${s.uri}')),
  ),
);
