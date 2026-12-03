import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/app_reset.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/polling.dart';
import 'package:schoolsync/core/push/push_service.dart';
import 'package:schoolsync/core/realtime/realtime_providers.dart';
import 'package:schoolsync/data/models/family.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/dashboard/student_home_screen.dart';
import 'package:schoolsync/features/family/family_providers.dart';
import 'package:schoolsync/features/family/family_section.dart';
import 'package:schoolsync/features/learner/learner_hub_screens.dart';
import 'package:schoolsync/features/profile/settings_screen.dart';

import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

const _me = '01a15f30-0fbd-744b-ad80-6572b12e72d8'; // the id in the student fixture
const _sib = 'b2222222-2222-4222-8222-222222222222';
const _sib2 = 'c3333333-3333-4333-8333-333333333333';

Map<String, dynamic> _member(String id, String name, {String? cls = 'Grade 6 B', int unread = 0, bool active = true}) => {'userId': id, 'studentId': 's-$id', 'name': name, 'admissionNo': 'GV$unread', 'className': cls, 'active': active, 'unread': unread};

Map<String, dynamic> _family({int unread = 3, bool sibling = true}) => {
  'currentUserId': _me,
  'members': [
    _member(_me, 'Ishaan Bose', cls: 'Grade 6 A'),
    if (sibling) _member(_sib, 'Lakshmi Nair', unread: unread),
  ],
};

/// No plugins in a unit test: the Profile tab asks the push service whether notifications are allowed.
class _QuietPush extends PushService {
  _QuietPush(super.ref);
  @override
  Future<bool> isPermissionGranted() async => true;
  @override
  Future<void> start() async {}
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);
  setUp(PlayOnce.reset);

  Future<void> settle(WidgetTester tester, {int rounds = 12}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<(FakeApi, List<String>)> show(WidgetTester tester, {Me? me, Map<String, dynamic>? family, Widget screen = const SingleChildScrollView(child: FamilySection())}) async {
    phone(tester);
    final resets = <String>[];
    final api = FakeApi()
      ..on('GET /auth/family', family ?? _family())
      ..fallback = serveFixtures;
    await tester.pumpWidget(await appAround(api, me ?? loadMe('student_family'), screen, overrides: [appResetProvider.overrideWithValue(({String? openRoute}) => resets.add(openRoute ?? '-')), pushServiceProvider.overrideWith(_QuietPush.new)]));
    await settle(tester);
    return (api, resets);
  }

  group('"Your children"', () {
    testWidgets('lists the children with class, the one signed in ticked, an unread badge on the others, and Add another child', (tester) async {
      final (api, _) = await show(tester);
      expect(find.text('Your children'), findsOneWidget);
      expect(find.text('Ishaan Bose'), findsOneWidget);
      expect(find.text('Grade 6 A'), findsOneWidget);
      expect(find.text('Lakshmi Nair'), findsOneWidget);
      expect(find.text('Grade 6 B'), findsOneWidget);
      expect(find.text('3 new'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget, reason: 'one tick: the child signed in');
      expect(find.bySemanticsLabel(RegExp(r'Ishaan Bose, Grade 6 A, signed in')), findsOneWidget);
      expect(find.text('Add another child'), findsOneWidget);
      expect(api.count('GET', '/auth/family'), 1);
      await leave(tester);
    });

    testWidgets('a student who is on their own sees themselves and can add a sibling', (tester) async {
      await show(tester, family: _family(sibling: false));
      expect(find.text('Ishaan Bose'), findsOneWidget);
      expect(find.text('Add another child'), findsOneWidget);
      expect(find.textContaining('new'), findsNothing);
      await leave(tester);
    });

    testWidgets('before the list arrives the child signed in is shown on its own', (tester) async {
      phone(tester);
      final api = FakeApi()..on('GET /auth/family', _family());
      await tester.pumpWidget(await appAround(api, loadMe('student_family'), const SingleChildScrollView(child: FamilySection())));
      await tester.pump();
      expect(find.text('Ishaan Bose'), findsOneWidget);
      expect(find.text('Lakshmi Nair'), findsNothing);
      await settle(tester);
      expect(find.text('Lakshmi Nair'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('a disabled sibling is listed but cannot be switched to', (tester) async {
      final (api, resets) = await show(tester, family: {
        'currentUserId': _me,
        'members': [_member(_me, 'Ishaan Bose', cls: 'Grade 6 A'), _member(_sib, 'Lakshmi Nair', unread: 2, active: false)],
      });
      expect(find.text('Login disabled'), findsOneWidget);
      await tester.tap(find.text('Lakshmi Nair'));
      await settle(tester);
      expect(api.count('POST', '/auth/family/switch'), 0);
      expect(resets, isEmpty);
      await leave(tester);
    });

    testWidgets('it is part of the student Profile tab and of nobody else\'s', (tester) async {
      await show(tester, screen: const SettingsScreen(embedded: true, header: MySchoolLinks()));
      expect(find.text('Your children'), findsOneWidget);
      expect(find.text('My school'), findsOneWidget);
      await leave(tester);

      phone(tester);
      final api = FakeApi()..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const SettingsScreen(), overrides: [pushServiceProvider.overrideWith(_QuietPush.new)]));
      await settle(tester);
      expect(find.text('Your children'), findsNothing);
      expect(api.count('GET', '/auth/family'), 0, reason: 'a parent has no family to ask for');
      await leave(tester);
    });
  });

  group('switching', () {
    testWidgets('tapping another child switches to that child, and the app starts again as them', (tester) async {
      final (api, resets) = await show(tester);
      api.on('POST /auth/family/switch', {
        'accessToken': 'new-access',
        'refreshToken': 'new-refresh',
        'tokenType': 'Bearer',
        'expiresIn': 900,
        'sessionId': 'sess-2',
        'user': (loadMe('student_family').raw!)..['id'] = _sib,
      });
      await tester.tap(find.text('Lakshmi Nair'));
      await settle(tester);
      expect(api.find('POST', '/auth/family/switch')!.body, {'userId': _sib});
      expect(resets, ['-'], reason: 'every provider is thrown away and the new child\'s home opens');
      await leave(tester);
    });

    testWidgets('tapping the child who is signed in does nothing', (tester) async {
      final (api, resets) = await show(tester);
      await tester.tap(find.text('Ishaan Bose'));
      await settle(tester);
      expect(api.count('POST', '/auth/family/switch'), 0);
      expect(resets, isEmpty);
      await leave(tester);
    });

    testWidgets('a refused switch says so, keeps everything as it was, and refreshes the list', (tester) async {
      final (api, resets) = await show(tester);
      api.on('POST /auth/family/switch', {'type': 'about:blank', 'title': 'x', 'status': 403, 'code': 'NOT_IN_FAMILY'}, status: 403);
      await tester.tap(find.text('Lakshmi Nair'));
      await settle(tester);
      expect(find.textContaining('no longer part of your family'), findsOneWidget);
      expect(resets, isEmpty);
      expect(api.count('GET', '/auth/family'), 2, reason: 'the list is asked again');
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'the row is usable again');
      await leave(tester);
    });

    testWidgets('offline: a plain sentence, nothing changes', (tester) async {
      final (api, resets) = await show(tester);
      api.offline = true;
      await tester.tap(find.text('Lakshmi Nair'));
      await settle(tester);
      expect(find.textContaining('could not reach'), findsOneWidget);
      expect(resets, isEmpty);
      await leave(tester);
    });
  });

  group('Add another child', () {
    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.text('Add another child'));
      await settle(tester);
    }

    testWidgets('asks for the child\'s username and password, validates, and sends nothing when empty', (tester) async {
      final (api, _) = await show(tester);
      await open(tester);
      expect(find.text('Child\'s username'), findsOneWidget);
      expect(find.text('Child\'s password'), findsOneWidget);
      await tester.tap(find.text('Add child'));
      await settle(tester, rounds: 3);
      expect(find.text('Enter the child\'s username'), findsOneWidget);
      expect(find.text('Enter the child\'s password'), findsOneWidget);
      expect(api.count('POST', '/auth/family/link'), 0);
      await leave(tester);
    });

    testWidgets('wrong details: one plain message that does not say whether the username exists, and the password is cleared', (tester) async {
      final (api, _) = await show(tester, family: _family(sibling: false));
      api.on('POST /auth/family/link', {'type': 'about:blank', 'title': 'Unauthorized', 'status': 401, 'code': 'INVALID_CREDENTIALS'}, status: 401);
      await open(tester);
      await tester.enterText(find.byType(TextFormField).at(0), 'gv20260032');
      await tester.enterText(find.byType(TextFormField).at(1), 'wrong');
      await tester.tap(find.text('Add child'));
      await settle(tester);
      expect(find.text('Could not add this child'), findsOneWidget);
      expect(find.textContaining('Those details did not work'), findsOneWidget);
      expect(find.textContaining('exist'), findsNothing);
      expect(tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text, isEmpty);
      expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text, 'gv20260032', reason: 'the username stays so a typo can be fixed');
      expect(find.text('Lakshmi Nair'), findsNothing);
      await leave(tester);
    });

    testWidgets('the documented refusals each get their own sentence', (tester) async {
      for (final (status, code, text) in [
        (409, 'ALREADY_LINKED_ELSEWHERE', 'already belongs to another family'),
        (409, 'FAMILY_FULL', 'at most 10'),
        (422, 'FAMILY_SELF_LINK', 'login you are signed in with'),
        (422, 'FAMILY_STUDENTS_ONLY', 'Only a student login'),
        (403, 'ACCOUNT_DISABLED', 'has been disabled'),
        (423, 'ACCOUNT_LOCKED', 'paused'),
      ]) {
        final (api, _) = await show(tester, family: _family(sibling: false));
        api.on('POST /auth/family/link', {'type': 'about:blank', 'title': 'x', 'status': status, 'code': code}, status: status);
        await open(tester);
        await tester.enterText(find.byType(TextFormField).at(0), 'gv20260032');
        await tester.enterText(find.byType(TextFormField).at(1), 'secret');
        await tester.tap(find.text('Add child'));
        await settle(tester);
        expect(find.textContaining(text), findsOneWidget, reason: code);
        await leave(tester);
      }
    });

    testWidgets('adding a child closes the sheet, shows the child in the list and says so', (tester) async {
      final (api, _) = await show(tester, family: _family(sibling: false));
      api.on('POST /auth/family/link', _family());
      await open(tester);
      await tester.enterText(find.byType(TextFormField).at(0), ' gv20260032 ');
      await tester.enterText(find.byType(TextFormField).at(1), 'Demo@12345');
      await tester.tap(find.text('Add child'));
      await settle(tester);
      expect((api.find('POST', '/auth/family/link')!.body as Map)['username'], 'gv20260032');
      expect(find.text('Child\'s username'), findsNothing, reason: 'the sheet closed');
      expect(find.text('Lakshmi Nair'), findsOneWidget);
      expect(find.text('Lakshmi was added to your children.'), findsOneWidget);
      await leave(tester);
    });
  });

  group('removing a child', () {
    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byTooltip('More for Lakshmi'));
      await settle(tester, rounds: 4);
      await tester.tap(find.text('Remove from my children'));
      await settle(tester, rounds: 6);
    }

    testWidgets('asks first, and Cancel changes nothing', (tester) async {
      final (api, _) = await show(tester);
      await openMenu(tester);
      expect(find.text('Remove Lakshmi?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(api.count('DELETE', '/auth/family/$_sib'), 0);
      expect(find.text('Lakshmi Nair'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('on confirmation the child is removed and the list updates', (tester) async {
      final (api, _) = await show(tester);
      api.on('DELETE /auth/family/$_sib', _family(sibling: false));
      await openMenu(tester);
      await tester.tap(find.text('Remove'));
      await settle(tester);
      expect(api.count('DELETE', '/auth/family/$_sib'), 1);
      expect(find.text('Lakshmi Nair'), findsNothing);
      expect(find.text('Lakshmi was removed.'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('the child signed in has no Remove (the menu is for the others)', (tester) async {
      await show(tester);
      expect(find.byTooltip('More for Ishaan'), findsNothing);
      expect(find.byTooltip('More for Lakshmi'), findsOneWidget);
      await leave(tester);
    });
  });

  group('the dot', () {
    testWidgets('the home avatar carries a dot while another child has unread items, and not otherwise', (tester) async {
      phone(tester);
      final api = FakeApi()
        ..on('GET /auth/family', _family())
        ..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(api, loadMe('student_family'), const StudentHomeScreen()));
      await settle(tester);
      expect(find.byWidgetPredicate((w) => w is AnimatedBadge && w.dot && w.count > 0), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('another child has unread items')), findsOneWidget);
      await leave(tester);

      final quiet = FakeApi()
        ..on('GET /auth/family', _family(unread: 0))
        ..fallback = serveFixtures;
      await tester.pumpWidget(await appAround(quiet, loadMe('student_family'), const StudentHomeScreen()));
      await settle(tester);
      expect(find.byWidgetPredicate((w) => w is AnimatedBadge && w.dot && w.count > 0), findsNothing);
      await leave(tester);
    });

    testWidgets('the Profile tab shows a dot of its own, and gives way to a number when there is one', (tester) async {
      Widget nav(List<NavDestination> d) => MaterialApp(theme: buildTheme(kDefaultBrand, Brightness.light), home: Scaffold(bottomNavigationBar: AppBottomNav(index: 0, destinations: d, onSelected: (_) {})));
      const home = NavDestination(label: 'Home', icon: Icons.home_outlined, selectedIcon: Icons.home_rounded);
      await tester.pumpWidget(nav(const [home, NavDestination(label: 'Profile', icon: Icons.person_outline_rounded, selectedIcon: Icons.person_rounded, dotLabel: 'another child has unread items')]));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byWidgetPredicate((w) => w is AnimatedBadge && w.dot && w.count > 0), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Profile, another child has unread items, tab 2 of 2')), findsOneWidget);

      await tester.pumpWidget(nav(const [home, NavDestination(label: 'Profile', icon: Icons.person_outline_rounded, selectedIcon: Icons.person_rounded, badge: 4, dotLabel: 'another child has unread items')]));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byWidgetPredicate((w) => w is AnimatedBadge && !w.dot && w.count == 4), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is AnimatedBadge && w.dot), findsNothing);

      await tester.pumpWidget(nav(const [home, NavDestination(label: 'Profile', icon: Icons.person_outline_rounded, selectedIcon: Icons.person_rounded)]));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byWidgetPredicate((w) => w is AnimatedBadge && w.count > 0), findsNothing);
    });
  });

  group('when the list is refreshed', () {
    late FakeApi api;
    late ProviderContainer c;
    var unread = 0;

    setUp(() async {
      unread = 0;
      api = FakeApi()..onFn('GET /auth/family', (_) => (200, _family(unread: unread)));
      c = containerFor(api, overrides: [sessionProvider.overrideWith(() => FixedSession(loadMe('student_family')))]);
      addTearDown(c.dispose);
      c.listen(familyProvider, (_, _) {});
      await c.read(familyProvider.future);
    });

    Future<void> until(bool Function() test) async {
      final end = DateTime.now().add(const Duration(seconds: 3));
      while (!test()) {
        if (DateTime.now().isAfter(end)) fail('timed out');
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('it is fetched once at the start', () {
      expect(api.count('GET', '/auth/family'), 1);
      expect(c.read(otherChildUnreadProvider), isFalse);
    });

    test('and again when the app comes back to the foreground', () async {
      c.read(appResumedProvider);
      unread = 2;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await until(() => api.count('GET', '/auth/family') == 2);
      await until(() => c.read(otherChildUnreadProvider));
      expect(c.read(familyProvider).value!.othersUnreadCount, 2);
    });

    test('and when live sync says the notifications topic changed, but not for other topics', () async {
      unread = 5;
      c.read(realtimeChangesProvider.notifier).publish({'homework'}, everything: false);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(api.count('GET', '/auth/family'), 1, reason: 'homework is not about the family');
      c.read(realtimeChangesProvider.notifier).publish({'notifications'}, everything: false);
      await until(() => api.count('GET', '/auth/family') == 2);
      await until(() => c.read(otherChildUnreadProvider));
    });

    test('a failed refresh keeps the list that is on screen', () async {
      api.offline = true;
      await c.read(familyProvider.notifier).refresh();
      expect(c.read(familyProvider).value!.members, hasLength(2));
      expect(c.read(familyProvider).hasError, isFalse);
    });

    test('a parent or staff account has no family and asks for nothing', () async {
      final api2 = FakeApi();
      final c2 = containerFor(api2, overrides: [sessionProvider.overrideWith(() => FixedSession(loadMe('parent')))]);
      addTearDown(c2.dispose);
      final f = await c2.read(familyProvider.future);
      expect(f.members, isEmpty);
      expect(api2.requests, isEmpty);
      expect(c2.read(otherChildUnreadProvider), isFalse);
    });
  });

  test('Family helpers: the dot ignores the child signed in', () {
    final f = Family.fromJson({
      'currentUserId': _me,
      'members': [_member(_me, 'A B', unread: 9), _member(_sib, 'C D'), _member(_sib2, 'E F', unread: 1)],
    });
    expect(f.others.map((m) => m.name), ['C D', 'E F']);
    expect(f.othersUnread, isTrue);
    expect(f.othersUnreadCount, 1);
  });
}
