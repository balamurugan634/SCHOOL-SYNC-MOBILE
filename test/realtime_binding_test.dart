import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/connectivity.dart';
import 'package:schoolsync/core/network/api_client.dart' show ClientContext;
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/realtime/realtime_providers.dart';
import 'package:schoolsync/core/realtime/realtime_service.dart';
import 'package:schoolsync/core/util/site_address.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/dashboard/dashboard_providers.dart';
import 'package:schoolsync/features/homework/homework_providers.dart';

import 'support/fake_api.dart';
import 'support/fake_realtime.dart';
import 'support/learner_harness.dart';

/// A signed-in session the test can sign out of.
class _Session extends FixedSession {
  _Session(super.me);
  void signOut() => state = state.copyWith(auth: AuthStatus.signedOut, me: null);
  void signIn() => state = state.copyWith(auth: AuthStatus.signedIn, me: me);
}

/// Real timers, but short ones, so the whole wiring runs in well under a second.
const _fast = RealtimeConfig(
  coalesce: Duration(milliseconds: 20),
  jitter: Duration(milliseconds: 10),
  backoffMin: Duration(milliseconds: 20),
  backoffMax: Duration(milliseconds: 80),
  backgroundGrace: Duration(milliseconds: 150),
  foregroundFallback: Duration(milliseconds: 100),
  stableAfter: Duration(milliseconds: 60),
  defaultPing: Duration(seconds: 25),
);

const HomeworkQuery _query = (studentId: null, status: null);

Future<void> _until(bool Function() test, {String? why}) async {
  final end = DateTime.now().add(const Duration(seconds: 3));
  while (!test()) {
    if (DateTime.now().isAfter(end)) fail('timed out waiting for ${why ?? 'a condition'}');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

Future<void> _pause([int ms = 120]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  late FakeApi api;
  late FakeConnector connector;
  late ProviderContainer c;
  late TestOnline online;

  int hw() => api.count('GET', '/homework');
  int dash() => api.count('GET', '/dashboard/student');

  setUp(() async {
    api = FakeApi()
      ..on('POST /realtime/ticket', {'ticket': 'abc.def', 'expiresIn': 30, 'path': '/api/v1/realtime'})
      ..on('GET /homework', fixture('homework_list'))
      ..on('GET /dashboard/student', fixture('dashboard_student'));
    connector = FakeConnector();
    c = containerFor(
      api,
      overrides: [
        sessionProvider.overrideWith(() => _Session(loadMe('student'))),
        onlineProvider.overrideWith(TestOnline.new),
        realtimeConnectorProvider.overrideWithValue(connector),
        realtimeConfigProvider.overrideWithValue(_fast),
        clientContextProvider.overrideWithValue(ClientContext()..site = const SiteAddress(baseUrl: 'http://10.0.2.2:4000', input: 'demo', tenantCode: 'demo')),
      ],
    );
    addTearDown(c.dispose);
    online = c.read(onlineProvider.notifier) as TestOnline;
    // a student looking at the homework list and the home screen
    c.listen(homeworkListProvider(_query), (_, _) {});
    c.listen(studentDashboardProvider, (_, _) {});
    c.read(realtimeBindingProvider);
    await _until(() => connector.sockets.isNotEmpty, why: 'the first connection');
    await _until(() => hw() >= 2, why: 'the refresh after connecting');
  });

  tearDown(() => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));

  test('sign-in opens the socket with a ticket from the API and the tenant header', () {
    expect(api.count('POST', '/realtime/ticket'), 1);
    expect(connector.urls.single.toString(), 'ws://10.0.2.2:4000/api/v1/realtime?ticket=abc.def');
    expect(connector.headersSeen.single['X-Tenant'], 'demo');
    expect(connector.headersSeen.single.keys.map((k) => k.toLowerCase()), isNot(contains('origin')));
    expect(c.read(realtimeServiceProvider).state, RealtimeState.open);
  });

  test('a homework change refetches the homework list live, and only what the message names', () async {
    await _pause();
    final (h, d) = (hw(), dash());
    connector.last.serverSends({
      't': 'change',
      'topics': ['homework'],
    });
    await _until(() => hw() == h + 1, why: 'the homework refetch');
    await _pause();
    expect(dash(), d, reason: 'the dashboard topic was not in the message');
    connector.last.serverSends({
      't': 'change',
      'topics': ['homework', 'dashboard', 'calendar'],
    });
    await _until(() => hw() == h + 2 && dash() == d + 1, why: 'homework and dashboard');
  });

  test('a burst is one refetch', () async {
    await _pause();
    final h = hw();
    for (var i = 0; i < 6; i++) {
      connector.last.serverSends({
        't': 'change',
        'topics': ['homework'],
      });
    }
    await _pause(250);
    expect(hw(), h + 1);
  });

  test('an unknown topic refetches whatever is on screen', () async {
    await _pause();
    final (h, d) = (hw(), dash());
    connector.last.serverSends({
      't': 'change',
      'topics': ['other'],
    });
    await _until(() => hw() == h + 1 && dash() == d + 1, why: 'everything on screen');
  });

  test('a chat change wakes the chat listeners but not the others', () async {
    await _pause();
    final chat = <int>[];
    final fees = <int>[];
    c.listen(realtimeTopicVersionProvider('chat'), (_, n) => chat.add(n));
    c.listen(realtimeTopicVersionProvider('fees'), (_, n) => fees.add(n));
    connector.last.serverSends({
      't': 'change',
      'topics': ['chat'],
    });
    await _until(() => chat.isNotEmpty, why: 'the chat version');
    expect(fees, isEmpty);
  });

  test('a dropped connection is reopened with a NEW ticket and refreshes once more', () async {
    final tickets = api.count('POST', '/realtime/ticket');
    final h = hw();
    connector.last.serverCloses(1006);
    await _until(() => connector.sockets.length == 2, why: 'the reconnect');
    expect(api.count('POST', '/realtime/ticket'), tickets + 1);
    await _until(() => hw() > h, why: 'the refresh after the reconnect');
  });

  test('4001 (signed out on the server) stays down; the next login brings it back', () async {
    connector.last.serverCloses(4001);
    await _pause(300);
    expect(connector.sockets.length, 1);
    final session = c.read(sessionProvider.notifier) as _Session;
    session.signOut();
    await _pause();
    session.signIn();
    await _until(() => connector.sockets.length == 2, why: 'the connection after the next login');
  });

  test('signing out closes the socket and stops everything', () async {
    final session = c.read(sessionProvider.notifier) as _Session;
    session.signOut();
    await _until(() => connector.last.closedByClient, why: 'the close');
    await _pause(300);
    expect(connector.sockets.length, 1);
    expect(c.read(realtimeServiceProvider).state, RealtimeState.stopped);
  });

  test('losing the network closes it quietly; getting it back reconnects', () async {
    online.set(false);
    await _until(() => connector.last.closedByClient, why: 'the close');
    await _pause(300);
    expect(connector.sockets.length, 1);
    online.set(true);
    await _until(() => connector.sockets.length == 2, why: 'the reconnect');
  });

  test('background longer than the grace closes it; coming back reopens and refreshes', () async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await _pause(300);
    expect(connector.last.closedByClient, isFalse, reason: 'inactive is only a dialog');
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _until(() => connector.last.closedByClient, why: 'the background close');
    final h = hw();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _until(() => connector.sockets.length == 2, why: 'the reconnect');
    await _until(() => hw() > h, why: 'the refresh on return');
  });

  test('a short trip to the background keeps the socket and refreshes on return', () async {
    final h = hw();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _pause(30);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _until(() => hw() > h, why: 'the refresh on return');
    await _pause(300);
    expect(connector.sockets.length, 1);
    expect(connector.last.closedByClient, isFalse);
  });

  test('disposing the app (container) closes the socket', () async {
    c.dispose();
    expect(connector.last.closedByClient, isTrue);
  });
}
