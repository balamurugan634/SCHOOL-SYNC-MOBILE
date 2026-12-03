import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/realtime/realtime_service.dart';

import 'support/fake_realtime.dart';

/// Jitter is `nextInt(max + 1)`; this picks a fixed fraction of it so timings are exact.
class _FixedRandom implements Random {
  _FixedRandom(this.fraction);
  final double fraction;
  @override
  int nextInt(int max) => (max * fraction).floor().clamp(0, max - 1);
  @override
  double nextDouble() => fraction;
  @override
  bool nextBool() => false;
}

const _endpoint = RealtimeEndpoint(baseUrl: 'https://demo.school.test', headers: {'X-Tenant': 'demo'});

class Rig {
  Rig({double jitter = 0, RealtimeEndpoint? Function()? endpoint}) {
    service = RealtimeService(
      fetchTicket: () async {
        tickets++;
        if (ticketFails) throw StateError('no ticket');
        return RealtimeTicket(ticket: 'ticket$tickets');
      },
      endpoint: endpoint ?? () => _endpoint,
      connector: connector,
      random: _FixedRandom(jitter),
    );
    service.changes.listen(batches.add);
  }

  final connector = FakeConnector();
  late final RealtimeService service;
  final batches = <Set<String>>[];
  int tickets = 0;
  bool ticketFails = false;
}

/// Lets the connect futures settle.
void _settle(FakeAsync a) => a.flushMicrotasks();

void main() {
  group('connecting', () {
    test('asks for a ticket, then opens wss://host/api/v1/realtime?ticket= with the tenant header and no Origin', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        expect(r.tickets, 1);
        expect(r.connector.urls.single.toString(), 'wss://demo.school.test/api/v1/realtime?ticket=ticket1');
        expect(r.connector.headersSeen.single, {'X-Tenant': 'demo'});
        expect(r.connector.headersSeen.single.keys.map((k) => k.toLowerCase()), isNot(contains('origin')));
        expect(r.service.state, RealtimeState.open);
        r.service.dispose();
      });
    });

    test('plain http (development) becomes ws:// and keeps the port', () {
      fakeAsync((a) {
        final r = Rig(
          endpoint: () => const RealtimeEndpoint(baseUrl: 'http://10.0.2.2:4000', headers: {'X-Tenant': 'demo'}),
        )..service.start();
        _settle(a);
        expect(r.connector.urls.single.toString(), 'ws://10.0.2.2:4000/api/v1/realtime?ticket=ticket1');
        r.service.dispose();
      });
    });

    test('uses the path the server gives with the ticket', () {
      const ep = RealtimeEndpoint(baseUrl: 'https://a.test');
      expect(ep.socketUri(const RealtimeTicket(ticket: 'x y', path: '/api/v2/rt')).toString(), 'wss://a.test/api/v2/rt?ticket=x+y');
      expect(ep.socketUri(const RealtimeTicket(ticket: 'x', path: 'weird')).path, '/api/v1/realtime');
    });

    test('does nothing before start() and nothing without a school address', () {
      fakeAsync((a) {
        final idle = Rig();
        a.elapse(const Duration(minutes: 1));
        expect(idle.tickets, 0);
        final noSite = Rig(endpoint: () => null)..service.start();
        a.elapse(const Duration(seconds: 40));
        expect(noSite.connector.attempts, 0);
        expect(noSite.service.state, RealtimeState.waiting);
        noSite.service.dispose();
        idle.service.dispose();
      });
    });

    test('a slow handshake that finishes after stop() is closed, not leaked', () {
      fakeAsync((a) {
        final r = Rig();
        r.connector.gate = Completer<void>();
        r.service.start();
        _settle(a);
        r.service.stop();
        r.connector.gate!.complete();
        _settle(a);
        expect(r.connector.last.closedByClient, isTrue);
        expect(r.service.state, RealtimeState.stopped);
        a.elapse(const Duration(minutes: 2));
        expect(r.connector.attempts, 1);
      });
    });
  });

  group('frames', () {
    test('hello sets the heartbeat; a ping is answered by a pong and keeps the link', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        r.connector.last.serverSends({'t': 'hello', 'v': 1, 'ping': 10});
        a.elapse(const Duration(seconds: 10));
        expect(r.connector.last.pings, 1);
        a.elapse(const Duration(seconds: 10));
        expect(r.connector.last.pings, 2);
        a.elapse(const Duration(seconds: 60));
        expect(r.connector.last.pings, 8);
        expect(r.connector.attempts, 1, reason: 'a healthy link is never reopened');
        r.service.dispose();
      });
    });

    test('no frame for a whole heartbeat interval means the link is dead: reconnect with a new ticket', () {
      fakeAsync((a) {
        final r = Rig();
        r.connector.autoPong = false;
        r.service.start();
        _settle(a);
        r.connector.last.serverSends({'t': 'hello', 'v': 1, 'ping': 10});
        a.elapse(const Duration(seconds: 10)); // ping sent, no pong
        expect(r.connector.attempts, 1);
        a.elapse(const Duration(seconds: 10)); // nothing heard since: dead
        expect(r.connector.sockets.first.closedByClient, isTrue);
        a.elapse(const Duration(seconds: 1));
        _settle(a);
        expect(r.connector.attempts, 2);
        expect(r.connector.urls.last.queryParameters['ticket'], 'ticket2');
        r.service.dispose();
      });
    });

    test('a change frame is delivered after the coalescing window, once', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        a.elapse(const Duration(seconds: 2)); // the post-connect refresh-all
        r.batches.clear();
        r.connector.last.serverSends({
          't': 'change',
          'topics': ['homework', 'dashboard'],
        });
        a.elapse(const Duration(milliseconds: 499));
        expect(r.batches, isEmpty);
        a.elapse(const Duration(milliseconds: 2));
        expect(r.batches, [
          {'homework', 'dashboard'},
        ]);
        r.service.dispose();
      });
    });

    test('a burst of changes is one batch with the union of the topics', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        a.elapse(const Duration(seconds: 2));
        r.batches.clear();
        for (final t in ['homework', 'dashboard', 'homework', 'calendar']) {
          r.connector.last.serverSends({
            't': 'change',
            'topics': [t],
          });
          a.elapse(const Duration(milliseconds: 100));
        }
        a.elapse(const Duration(seconds: 3));
        expect(r.batches, [
          {'homework', 'dashboard', 'calendar'},
        ]);
        r.connector.last.serverSends({
          't': 'change',
          'topics': ['fees'],
        });
        a.elapse(const Duration(seconds: 3));
        expect(r.batches.length, 2, reason: 'a later change is a new batch');
        r.service.dispose();
      });
    });

    test('the random jitter (0-1 s) is added to the 500 ms window', () {
      fakeAsync((a) {
        final r = Rig(jitter: 1)..service.start(); // the largest jitter: 1000 ms
        _settle(a);
        a.elapse(const Duration(seconds: 2));
        r.batches.clear();
        r.connector.last.serverSends({
          't': 'change',
          'topics': ['marks'],
        });
        a.elapse(const Duration(milliseconds: 1499));
        expect(r.batches, isEmpty);
        a.elapse(const Duration(milliseconds: 2));
        expect(r.batches.length, 1);
        r.service.dispose();
      });
    });

    test('garbage is ignored; a change without topics means everything', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        a.elapse(const Duration(seconds: 2));
        r.batches.clear();
        r.connector.last
          ..serverSends('not json')
          ..serverSends('[1,2]')
          ..serverSends({'t': 'mystery'})
          ..serverSends({'t': 'change', 'topics': 'homework'});
        a.elapse(const Duration(seconds: 3));
        expect(r.batches, [
          {allTopics},
        ]);
        expect(r.connector.attempts, 1);
        r.service.dispose();
      });
    });

    test('unknown topics are passed through for the topic map to treat as "everything"', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        a.elapse(const Duration(seconds: 2));
        r.batches.clear();
        r.connector.last.serverSends({
          't': 'change',
          'topics': ['other', 'brand-new'],
        });
        a.elapse(const Duration(seconds: 3));
        expect(r.batches.single, {'other', 'brand-new'});
        r.service.dispose();
      });
    });
  });

  group('refresh after (re)connect', () {
    test('every successful connect refreshes everything once', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        a.elapse(const Duration(seconds: 2));
        expect(r.batches, [
          {allTopics},
        ]);
        r.connector.last.serverCloses(1006);
        a.elapse(const Duration(seconds: 3));
        _settle(a);
        a.elapse(const Duration(seconds: 2));
        expect(r.connector.attempts, 2);
        expect(r.batches.length, 2);
        r.service.dispose();
      });
    });
  });

  group('reconnecting', () {
    test('backoff doubles from 1 s to 30 s', () {
      fakeAsync((a) {
        final r = Rig();
        r.connector.failNext = 100;
        r.service.start();
        _settle(a);
        expect(r.connector.attempts, 1);
        final seen = <int>[];
        // attempt n+1 happens after 1, 2, 4, 8, 16, 30, 30 seconds
        for (final wait in [1, 2, 4, 8, 16, 30, 30]) {
          a.elapse(Duration(seconds: wait) - const Duration(milliseconds: 1));
          _settle(a);
          final before = r.connector.attempts;
          a.elapse(const Duration(milliseconds: 1));
          _settle(a);
          seen.add(r.connector.attempts - before);
        }
        expect(seen, everyElement(1), reason: 'each retry fires exactly at its backoff time');
        expect(r.connector.attempts, 8);
        r.service.dispose();
      });
    });

    test('the backoff has up to a second of jitter on top', () {
      fakeAsync((a) {
        final r = Rig(jitter: 1);
        r.connector.failNext = 100;
        r.service.start();
        _settle(a);
        a.elapse(const Duration(milliseconds: 1999));
        _settle(a);
        expect(r.connector.attempts, 1);
        a.elapse(const Duration(milliseconds: 2));
        _settle(a);
        expect(r.connector.attempts, 2);
        r.service.dispose();
      });
    });

    test('a failing ticket call backs off too, and never throws', () {
      fakeAsync((a) {
        final r = Rig()..ticketFails = true;
        r.service.start();
        a.elapse(const Duration(seconds: 10));
        _settle(a);
        expect(r.tickets, greaterThanOrEqualTo(3));
        expect(r.connector.attempts, 0);
        r.ticketFails = false;
        a.elapse(const Duration(seconds: 40));
        _settle(a);
        expect(r.connector.attempts, 1);
        expect(r.service.state, RealtimeState.open);
        r.service.dispose();
      });
    });

    test('every reconnect uses a fresh ticket', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        r.connector.last.serverCloses(1006);
        a.elapse(const Duration(seconds: 2));
        _settle(a);
        r.connector.last.serverCloses(1006);
        a.elapse(const Duration(seconds: 3));
        _settle(a);
        expect([for (final u in r.connector.urls) u.queryParameters['ticket']], ['ticket1', 'ticket2', 'ticket3']);
        r.service.dispose();
      });
    });

    test('a connection that was healthy resets the backoff', () {
      fakeAsync((a) {
        final r = Rig();
        r.connector.failNext = 3;
        r.service.start();
        a.elapse(const Duration(seconds: 12)); // 1 + 2 + 4 s of waiting, then connected
        _settle(a);
        expect(r.service.state, RealtimeState.open);
        expect(r.service.failures, 3);
        a.elapse(const Duration(seconds: 11)); // stable
        r.connector.last.serverCloses(1006);
        a.elapse(const Duration(milliseconds: 1001));
        _settle(a);
        expect(r.connector.attempts, 5, reason: 'the retry after a healthy link waits 1 s again, not 8');
        r.service.dispose();
      });
    });

    test('4000 and 1001 after a healthy connection reconnect at once (within the 1 s jitter)', () {
      for (final code in [4000, 1001]) {
        fakeAsync((a) {
          final r = Rig()..service.start();
          _settle(a);
          a.elapse(const Duration(seconds: 20));
          r.connector.last.serverCloses(code);
          a.elapse(const Duration(milliseconds: 1001));
          _settle(a);
          expect(r.connector.attempts, 2, reason: 'code $code');
          r.service.dispose();
        });
      }
    });

    test('1001 right after connecting is treated as a failure (no tight loop)', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        r.connector.last.serverCloses(1001);
        a.elapse(const Duration(milliseconds: 999));
        _settle(a);
        expect(r.connector.attempts, 1);
        a.elapse(const Duration(milliseconds: 2));
        _settle(a);
        expect(r.connector.attempts, 2);
        r.connector.last.serverCloses(1001);
        a.elapse(const Duration(milliseconds: 1999));
        _settle(a);
        expect(r.connector.attempts, 2, reason: 'second quick failure waits 2 s');
        r.service.dispose();
      });
    });

    test('4008 (too many connections) waits 15 s before trying again', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        r.connector.last.serverCloses(4008);
        a.elapse(const Duration(seconds: 14));
        _settle(a);
        expect(r.connector.attempts, 1);
        a.elapse(const Duration(seconds: 2));
        _settle(a);
        expect(r.connector.attempts, 2);
        r.service.dispose();
      });
    });

    test('4001 (signed out) stops for good until start() is called again', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        r.connector.last.serverCloses(4001);
        a.elapse(const Duration(minutes: 10));
        _settle(a);
        expect(r.connector.attempts, 1);
        expect(r.service.state, RealtimeState.stopped);
        // coming back to the foreground or the network does not revive it either
        r.service
          ..setOnline(false)
          ..setOnline(true)
          ..setForeground(false)
          ..setForeground(true);
        a.elapse(const Duration(minutes: 1));
        _settle(a);
        expect(r.connector.attempts, 1);
        // the next login does
        r.service.start();
        _settle(a);
        expect(r.connector.attempts, 2);
        expect(r.service.state, RealtimeState.open);
        r.service.dispose();
      });
    });
  });

  group('lifecycle', () {
    test('stop() (sign-out) closes the socket, drops pending changes and never retries', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        a.elapse(const Duration(seconds: 2));
        r.batches.clear();
        r.connector.last.serverSends({
          't': 'change',
          'topics': ['homework'],
        });
        _settle(a); // the change is queued...
        r.service.stop(); // ...and sign-out drops it
        a.elapse(const Duration(minutes: 5));
        _settle(a);
        expect(r.connector.last.closedByClient, isTrue);
        expect(r.batches, isEmpty);
        expect(r.connector.attempts, 1);
        expect(r.service.state, RealtimeState.stopped);
        r.service.dispose();
      });
    });

    test('offline closes quietly and does not retry; back online connects at once', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        r.service.setOnline(false);
        expect(r.connector.last.closedByClient, isTrue);
        a.elapse(const Duration(minutes: 3));
        _settle(a);
        expect(r.connector.attempts, 1);
        r.service.setOnline(true);
        _settle(a);
        expect(r.connector.attempts, 2);
        r.service.dispose();
      });
    });

    test('more than 30 s in the background closes the socket; coming back reopens it and refreshes once', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        a.elapse(const Duration(seconds: 2));
        r.batches.clear();
        r.service.setForeground(false);
        a.elapse(const Duration(seconds: 29));
        expect(r.connector.last.closedByClient, isFalse);
        a.elapse(const Duration(seconds: 2));
        expect(r.connector.last.closedByClient, isTrue);
        a.elapse(const Duration(minutes: 5));
        _settle(a);
        expect(r.connector.attempts, 1, reason: 'no reconnect while in the background');
        r.service.setForeground(true);
        _settle(a);
        expect(r.connector.attempts, 2);
        a.elapse(const Duration(seconds: 3));
        expect(r.batches, [
          {allTopics},
        ]);
        r.service.dispose();
      });
    });

    test('a short trip to the background keeps the socket and refreshes at once on return', () {
      fakeAsync((a) {
        final r = Rig()..service.start();
        _settle(a);
        a.elapse(const Duration(seconds: 2));
        r.batches.clear();
        r.service.setForeground(false);
        a.elapse(const Duration(seconds: 10));
        r.connector.last.serverSends({
          't': 'change',
          'topics': ['homework'],
        }); // not worth fetching in the background
        a.elapse(const Duration(seconds: 3));
        expect(r.batches, isEmpty);
        r.service.setForeground(true);
        _settle(a);
        expect(r.batches, [
          {allTopics},
        ], reason: 'delivered without waiting for the window');
        expect(r.connector.attempts, 1);
        a.elapse(const Duration(minutes: 1)); // the 30 s close timer was cancelled
        expect(r.connector.last.closedByClient, isFalse);
        r.service.dispose();
      });
    });

    test('back in the foreground with a network that blocks the socket: the screen is refreshed anyway after 3 s', () {
      fakeAsync((a) {
        final r = Rig();
        r.connector.failNext = 100;
        r.service.start();
        _settle(a);
        r.service.setForeground(false);
        a.elapse(const Duration(minutes: 1));
        r.service.setForeground(true);
        a.elapse(const Duration(milliseconds: 2900));
        expect(r.batches, isEmpty);
        a.elapse(const Duration(milliseconds: 200));
        expect(r.batches, [
          {allTopics},
        ]);
        r.service.dispose();
      });
    });

    test('start() twice is one connection', () {
      fakeAsync((a) {
        final r = Rig()
          ..service.start()
          ..service.start();
        _settle(a);
        r.service.start();
        _settle(a);
        expect(r.connector.attempts, 1);
        r.service.dispose();
      });
    });
  });
}
