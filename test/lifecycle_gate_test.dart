import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/security/platform_bridge.dart';
import 'package:schoolsync/core/storage/prefs.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/security/lifecycle_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FixedSession extends SessionController {
  _FixedSession(this.value);
  final AppSession value;
  @override
  AppSession build() => value;
}

const _info = SiteInfo(code: 'demo', name: 'Demo School', primaryColor: '#0E5A63');
final _me = Me.fromJson((jsonDecode(File('test/fixtures/me_management.json').readAsStringSync()) as Map).cast<String, dynamic>());

Future<void> _pump(WidgetTester tester, {required bool signedIn}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = AppPrefs(await SharedPreferences.getInstance());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        sessionProvider.overrideWith(() => _FixedSession(AppSession(auth: signedIn ? AuthStatus.signedIn : AuthStatus.signedOut, me: signedIn ? _me : null, siteInfo: _info))),
      ],
      child: MaterialApp(
        theme: buildTheme(const Color(0xFF0E5A63), Brightness.light),
        home: const LifecycleGate(child: Scaffold(body: Text('the form'))),
      ),
    ),
  );
}

/// The privacy cover shows the school's name over everything.
final _cover = find.text('Demo School');

/// Runs [body] as if the app ran on [platform] (and puts the real one back before the test ends).
Future<void> _on(TargetPlatform platform, Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

void main() {
  tearDown(() => ScreenPrivacy.debugSetHolders(0));

  group('privacy cover', () {
    testWidgets('covers the app when it loses the foreground, and uncovers it when it is back', (tester) async {
      await _on(TargetPlatform.android, () async {
        await _pump(tester, signedIn: true);
        expect(_cover, findsNothing);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(_cover, findsOneWidget);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(_cover, findsNothing);
      });
    });

    testWidgets('does not cover for a brief loss of focus on Android while the window is FLAG_SECURE (the autofill pop-up)', (tester) async {
      await _on(TargetPlatform.android, () async {
        ScreenPrivacy.debugSetHolders(1);
        await _pump(tester, signedIn: true);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(_cover, findsNothing); // the new-password form stays visible while the suggestion sheet is open
        expect(find.text('the form'), findsOneWidget);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(_cover, findsNothing);
        expect(find.text('the form'), findsOneWidget);
      });
    });

    testWidgets('still covers on iOS, where the app switcher takes its picture while the app is inactive', (tester) async {
      await _on(TargetPlatform.iOS, () async {
        ScreenPrivacy.debugSetHolders(1);
        await _pump(tester, signedIn: true);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(_cover, findsOneWidget);
      });
    });

    testWidgets('still covers on Android when no screen is protected by FLAG_SECURE', (tester) async {
      await _on(TargetPlatform.android, () async {
        await _pump(tester, signedIn: true);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(_cover, findsOneWidget);
      });
    });

    testWidgets('never covers a signed-out screen', (tester) async {
      await _on(TargetPlatform.android, () async {
        await _pump(tester, signedIn: false);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(_cover, findsNothing);
      });
    });
  });
}
