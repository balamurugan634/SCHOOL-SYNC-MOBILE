import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/connectivity.dart';
import 'package:schoolsync/core/network/api_client.dart' show ClientContext;
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/realtime/realtime_providers.dart';
import 'package:schoolsync/core/realtime/realtime_service.dart';
import 'package:schoolsync/core/util/site_address.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/auth/session.dart';

import 'support/fake_api.dart';
import 'support/fake_realtime.dart';
import 'support/learner_harness.dart';

/// A signed-in session that can become another child's (what a restart of the live-sync binding must notice).
class _Session extends FixedSession {
  _Session(super.me);
  void become(Me other) => state = state.copyWith(me: other);
  void signOut() => state = state.copyWith(auth: AuthStatus.signedOut, me: null);
}

const _fast = RealtimeConfig(
  coalesce: Duration(milliseconds: 20),
  jitter: Duration(milliseconds: 10),
  backoffMin: Duration(milliseconds: 20),
  backoffMax: Duration(milliseconds: 80),
  backgroundGrace: Duration(milliseconds: 150),
  foregroundFallback: Duration(milliseconds: 100),
  stableAfter: Duration(milliseconds: 60),
);

Future<void> _until(bool Function() test, {String? why}) async {
  final end = DateTime.now().add(const Duration(seconds: 3));
  while (!test()) {
    if (DateTime.now().isAfter(end)) fail('timed out waiting for ${why ?? 'a condition'}');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeApi api;
  late FakeConnector connector;
  late ProviderContainer c;
  late _Session session;

  setUp(() async {
    api = FakeApi()..on('POST /realtime/ticket', {'ticket': 'abc.def', 'expiresIn': 30, 'path': '/api/v1/realtime'});
    connector = FakeConnector();
    session = _Session(loadMe('student_family'));
    c = containerFor(
      api,
      overrides: [
        sessionProvider.overrideWith(() => session),
        onlineProvider.overrideWith(TestOnline.new),
        realtimeConnectorProvider.overrideWithValue(connector),
        realtimeConfigProvider.overrideWithValue(_fast),
        clientContextProvider.overrideWithValue(ClientContext()..site = const SiteAddress(baseUrl: 'http://10.0.2.2:4000', input: 'demo', tenantCode: 'demo')),
      ],
    );
    addTearDown(c.dispose);
    c.read(realtimeBindingProvider);
    await _until(() => connector.sockets.length == 1, why: 'the first connection');
  });

  test('switching to another child closes the socket of the previous child and connects again with a new ticket', () async {
    final first = connector.sockets.single;
    expect(api.count('POST', '/realtime/ticket'), 1);
    final sibling = Me.fromJson({...loadMe('student_family').raw!, 'id': 'b2222222-2222-4222-8222-222222222222', 'displayName': 'Lakshmi Nair'});
    c.read(sessionProvider.notifier);
    (c.read(sessionProvider.notifier) as _Session).become(sibling);
    await _until(() => connector.sockets.length == 2, why: 'the new connection');
    expect(first.closedByClient, isTrue, reason: 'nothing of the previous child\'s connection stays open');
    expect(api.count('POST', '/realtime/ticket'), 2, reason: 'the service asks for a ticket of the new user');
    expect(c.read(realtimeServiceProvider).state, RealtimeState.open);
  });

  test('a refreshed profile of the same child does not reconnect', () async {
    final me = loadMe('student_family');
    (c.read(sessionProvider.notifier) as _Session).become(Me.fromJson({...me.raw!, 'displayName': 'Ishaan B'}));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(connector.sockets, hasLength(1));
    expect(api.count('POST', '/realtime/ticket'), 1);
  });

  test('signing out still stops it', () async {
    (c.read(sessionProvider.notifier) as _Session).signOut();
    await _until(() => connector.sockets.single.closedByClient, why: 'the socket to close');
    expect(c.read(realtimeServiceProvider).state, RealtimeState.stopped);
    expect(connector.sockets, hasLength(1));
  });
}
