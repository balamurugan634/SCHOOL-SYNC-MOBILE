import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/learner/learner_hub_screens.dart';
import 'package:schoolsync/features/teacher/more/teacher_more_screen.dart';

import 'support/fake_api.dart';
import 'support/feature_fixtures.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';
import 'support/routed_harness.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3200);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// The fixture user with extra permissions, as `/auth/me` would list them after the server upgrade.
Me _with(String role, List<String> permissions) {
  final raw = jsonDecode(File('test/fixtures/me_$role.json').readAsStringSync()) as Map<String, dynamic>;
  final perms = Map<String, dynamic>.of((raw['permissions'] as Map).cast<String, dynamic>());
  for (final p in permissions) {
    perms[p] = 'linked';
  }
  return Me.fromJson({...raw, 'permissions': perms});
}

FakeApi _api({bool chat = true, String role = 'guardian', int unread = 4}) => FakeApi()
  ..on('GET /chat/config', chat ? chatConfig(role: role) : chatConfig(available: false, role: 'none', reason: 'disabled'))
  ..on('GET /chat/unread-count', {'unread': unread, 'threads': 2})
  ..on('GET /notifications/unread-count', {'unread': 0})
  ..on('GET /pending-requests', {'data': <Object>[]});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  testWidgets('parent More: Messages (with the unread count) and My documents, when the school has them on', (tester) async {
    _phone(tester);
    late GoRouter router;
    await tester.pumpWidget(await routedApp(_api(), _with('parent', ['documents:view']), routes: [GoRoute(path: '/screen', builder: (_, _) => const Scaffold(body: LearnerMoreScreen())), stubRoute('/chat'), stubRoute('/documents')], onRouter: (r) => router = r));
    unawaited(router.push<void>('/screen'));
    await _settle(tester);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('4 unread'), findsOneWidget);
    expect(find.text('4 new'), findsOneWidget);
    expect(find.text('My documents'), findsOneWidget);
    await tester.tap(find.text('Messages'));
    await _settle(tester);
    expect(find.text('at /chat'), findsOneWidget);
    router.pop();
    await _settle(tester);
    await tester.tap(find.text('My documents'));
    await _settle(tester);
    expect(find.text('at /documents'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('parent More at 200% text has no overflow', (tester) async {
    _phone(tester);
    await tester.pumpWidget(await appAround(_api(), _with('parent', ['documents:view']), const LearnerMoreScreen(), textScale: 2));
    await _settle(tester);
    expect(find.text('Messages'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('messaging switched off: no Messages row, and no documents row without the permission', (tester) async {
    _phone(tester);
    await tester.pumpWidget(await appAround(_api(chat: false), loadMe('parent'), const LearnerMoreScreen()));
    await _settle(tester);
    expect(find.text('Messages'), findsNothing);
    expect(find.text('My documents'), findsNothing);
    expect(find.text('Announcements'), findsOneWidget, reason: 'the rest of the screen is untouched');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('student Profile links: Messages only while the school allows students', (tester) async {
    _phone(tester);
    await tester.pumpWidget(await appAround(_api(role: 'student'), _with('student', ['documents:view']), const SingleChildScrollView(child: MySchoolLinks())));
    await _settle(tester);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('My documents'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));

    final off = FakeApi()
      ..on('GET /chat/config', chatConfig(available: false, role: 'student', reason: 'students_disabled'))
      ..on('GET /notifications/unread-count', {'unread': 0});
    await tester.pumpWidget(await appAround(off, loadMe('student'), const SingleChildScrollView(child: MySchoolLinks())));
    await _settle(tester);
    expect(find.text('Messages'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('teacher More has a Messages group', (tester) async {
    _phone(tester);
    await tester.pumpWidget(await appAround(_api(role: 'teacher'), loadMe('teacher'), const TeacherMoreScreen()));
    await _settle(tester);
    expect(find.text('Messages'), findsWidgets);
    expect(find.text('Parents of your students'), findsNothing, reason: 'the unread count replaces the hint');
    expect(find.text('4 unread'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
