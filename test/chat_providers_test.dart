import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/polling.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/data/models/chat.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/chat/chat_providers.dart';

import 'support/fake_api.dart';
import 'support/feature_fixtures.dart';
import 'support/learner_harness.dart';

ProviderContainer _container(FakeApi api, {String role = 'parent'}) {
  final c = containerFor(api, overrides: [sessionProvider.overrideWith(() => FixedSession(loadMe(role)))]);
  addTearDown(c.dispose);
  return c;
}

/// Walks the app through the real lifecycle order (the framework rejects jumps such as paused to resumed).
void _background(WidgetTester tester) {
  for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

void _foreground(WidgetTester tester) {
  for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

/// Autodispose providers go away when nobody listens; a screen is the listener in the app, this is it in a test.
void _keep(ProviderContainer c, ProviderListenable<Object?> p) => c.listen(p, (_, _) {});

/// Advances the test clock in small steps so the fake network's futures and timers all get their turn.
Future<void> _pumpFor(WidgetTester tester, Duration total) async {
  for (var spent = Duration.zero; spent < total; spent += const Duration(milliseconds: 100)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Lets the (instant) fake network and zero-delay timers finish.
Future<void> _flush() async {
  for (var i = 0; i < 30; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Recorded _lastGetMessages(FakeApi api) => api.requests.lastWhere((r) => r.method == 'GET' && r.path == '/chat/threads/$threadId/messages');

FakeApi _conversationApi({int myLastReadSeq = 1, int lastSeq = 3}) {
  final api = FakeApi()
    ..on('GET /chat/config', chatConfig())
    ..on('GET /chat/threads/$threadId', threadDetail(myLastReadSeq: myLastReadSeq, lastSeq: lastSeq))
    ..on('GET /chat/threads/$threadId/messages', messagesPage([message(1), message(2), message(3)], next: 'n3', prev: 'p1'))
    ..on('POST /chat/threads/$threadId/read', {'lastReadSeq': lastSeq, 'unread': 0});
  return api;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('config and the nav badge', () {
    test('the Messages entry follows GET /chat/config', () async {
      final api = FakeApi()..on('GET /chat/config', chatConfig(available: false, reason: 'disabled', role: 'none'));
      final c = _container(api);
      await c.read(chatConfigProvider.future);
      expect(c.read(chatAvailableProvider), isFalse);
      final api2 = FakeApi()..on('GET /chat/config', chatConfig());
      final c2 = _container(api2);
      await c2.read(chatConfigProvider.future);
      expect(c2.read(chatAvailableProvider), isTrue);
    });

    test('a refused config (403) hides the entry instead of showing an error', () async {
      final api = FakeApi()..on('GET /chat/config', {'title': 'Forbidden', 'code': 'FORBIDDEN', 'status': 403}, status: 403);
      final c = _container(api);
      final cfg = await c.read(chatConfigProvider.future);
      expect(cfg.canUse, isFalse);
    });

    test('management accounts never ask for the config at all', () async {
      final api = FakeApi()..on('GET /chat/config', chatConfig());
      final c = _container(api, role: 'principal');
      expect((await c.read(chatConfigProvider.future)).canUse, isFalse);
      expect(api.count('GET', '/chat/config'), 0);
    });

    testWidgets('unread count polls every 30 s while the app is resumed, stops in the background and refreshes on return', (tester) async {
      var n = 0;
      final api = FakeApi()
        ..on('GET /chat/config', chatConfig())
        ..onFn('GET /chat/unread-count', (_) => (200, {'unread': ++n, 'threads': 1}));
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [apiClientProvider.overrideWithValue(clientFor(api)), sessionProvider.overrideWith(() => FixedSession(loadMe('parent')))],
          child: Consumer(builder: (context, ref, _) => Directionality(textDirection: TextDirection.ltr, child: Text('unread ${ref.watch(chatUnreadProvider)}'))),
        ),
      );
      await _pumpFor(tester, const Duration(milliseconds: 600));
      expect(api.count('GET', '/chat/unread-count'), 1, reason: 'one call as soon as the config says messaging is on');
      expect(find.text('unread 1'), findsOneWidget);

      await tester.pump(const Duration(seconds: 29));
      expect(api.count('GET', '/chat/unread-count'), 1);
      await tester.pump(const Duration(seconds: 2));
      expect(api.count('GET', '/chat/unread-count'), 2);
      expect(find.text('unread 2'), findsOneWidget);

      _background(tester);
      await tester.pump();
      await tester.pump(const Duration(minutes: 5));
      expect(api.count('GET', '/chat/unread-count'), 2, reason: 'nothing is requested while the app is in the background');

      _foreground(tester);
      await _pumpFor(tester, const Duration(milliseconds: 600));
      expect(api.count('GET', '/chat/unread-count'), 3, reason: 'refreshed right away on return');
      await tester.pump(const Duration(seconds: 31));
      expect(api.count('GET', '/chat/unread-count'), 4);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a server that asks for a slower unread poll is obeyed', (tester) async {
      final api = FakeApi()
        ..on('GET /chat/config', chatConfig(poll: {'messages': 5, 'threads': 30, 'unread': 60}))
        ..on('GET /chat/unread-count', {'unread': 0, 'threads': 0});
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [apiClientProvider.overrideWithValue(clientFor(api)), sessionProvider.overrideWith(() => FixedSession(loadMe('parent')))],
          child: Consumer(builder: (context, ref, _) => Directionality(textDirection: TextDirection.ltr, child: Text('${ref.watch(chatUnreadProvider)}'))),
        ),
      );
      await _pumpFor(tester, const Duration(milliseconds: 600));
      await tester.pump(const Duration(seconds: 45));
      expect(api.count('GET', '/chat/unread-count'), 1);
      await tester.pump(const Duration(seconds: 20));
      expect(api.count('GET', '/chat/unread-count'), 2);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('PollWhileVisible', () {
    Widget host(void Function(String) log, {required Widget Function(Widget) wrap}) => MaterialApp(
      home: wrap(
        PollWhileVisible(
          interval: const Duration(seconds: 5),
          onTick: () => log('tick'),
          onResume: () => log('resume'),
          child: const Scaffold(body: Text('screen')),
        ),
      ),
    );

    testWidgets('ticks every interval while visible, goes quiet under another screen and refetches when it is back', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PollWhileVisible(interval: const Duration(seconds: 5), onTick: () => log.add('tick'), onResume: () => log.add('resume'), child: const Scaffold(body: Text('conversation'))))), child: const Text('open')))))));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      expect(log, ['tick', 'tick']);

      // another screen on top: the conversation is no longer visible
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('other'))));
      await tester.pumpAndSettle();
      log.clear();
      await tester.pump(const Duration(seconds: 20));
      expect(log, isEmpty);

      nav.pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(log.first, 'resume', reason: 'the first tick after coming back is a refetch');
      expect(log.where((e) => e == 'resume').length, 1);
      await tester.pump(const Duration(seconds: 5));
      expect(log.last, 'tick');
    });

    testWidgets('stops in the background and refetches at once on resume', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(host(log.add, wrap: (c) => c));
      await tester.pump(const Duration(seconds: 5));
      expect(log, ['tick']);
      _background(tester);
      await tester.pump(const Duration(minutes: 2));
      expect(log, ['tick']);
      _foreground(tester);
      await tester.pump();
      expect(log, ['tick', 'resume']);
      await tester.pump(const Duration(seconds: 5));
      expect(log, ['tick', 'resume', 'tick']);
    });

    testWidgets('a slow poll is never run twice at the same time', (tester) async {
      var running = 0;
      var maxRunning = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: PollWhileVisible(
            interval: const Duration(seconds: 1),
            onTick: () async {
              running++;
              maxRunning = running > maxRunning ? running : maxRunning;
              await Future<void>.delayed(const Duration(seconds: 3));
              running--;
            },
            child: const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 8));
      expect(maxRunning, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a poll that throws is swallowed', (tester) async {
      await tester.pumpWidget(MaterialApp(home: PollWhileVisible(interval: const Duration(seconds: 1), onTick: () => throw StateError('boom'), child: const Text('still here'))));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('still here'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('conversation', () {
    test('opening loads the thread and messages, remembers what was new and marks it read', () async {
      final api = _conversationApi();
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      final conv = await c.read(chatConversationProvider(threadId).future);
      expect(conv.messages.map((m) => m.seq), [1, 2, 3]);
      expect(conv.markerSeq, 1, reason: 'messages after seq 1 were new when the conversation opened');
      expect(conv.hasOlder, isTrue);
      await _flush();
      expect(api.find('POST', '/chat/threads/$threadId/read')!.body, {'upToSeq': 3});
      expect(c.read(chatConversationProvider(threadId)).requireValue.markerSeq, 1, reason: 'the marker stays while the conversation is open');
      expect(c.read(chatConversationProvider(threadId)).requireValue.detail.item.unread, 0);
    });

    test('nothing unread: no marker, and no read call', () async {
      final api = _conversationApi(myLastReadSeq: 3, lastSeq: 3);
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      final conv = await c.read(chatConversationProvider(threadId).future);
      expect(conv.markerSeq, isNull);
      await _flush();
      expect(api.count('POST', '/chat/threads/$threadId/read'), 0);
    });

    test('poll asks for messages after the cursor with since=serverTime and appends only what is new', () async {
      final api = _conversationApi();
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      await _flush();
      api.on('GET /chat/threads/$threadId/messages', messagesPage([message(4, body: 'Please sign the form')], next: 'n4', serverTime: '2026-11-06T08:32:00.000Z'));
      await c.read(chatConversationProvider(threadId).notifier).poll();
      final q = _lastGetMessages(api).query;
      expect(q['after'], 'n3');
      expect(q['since'], '2026-11-06T08:31:05.000Z');
      final conv = c.read(chatConversationProvider(threadId)).requireValue;
      expect(conv.messages.map((m) => m.seq), [1, 2, 3, 4]);
      expect(conv.nextCursor, 'n4');
      expect(conv.serverTime, DateTime.parse('2026-11-06T08:32:00.000Z').toLocal());
      await _flush();
      expect(api.find('POST', '/chat/threads/$threadId/read')!.body, {'upToSeq': 4}, reason: 'a new message from someone else is read while the conversation is visible');
    });

    test('poll does not duplicate a message it already has and ignores failures', () async {
      final api = _conversationApi();
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      api.on('GET /chat/threads/$threadId/messages', messagesPage([message(3)], next: 'n3'));
      await c.read(chatConversationProvider(threadId).notifier).poll();
      expect(c.read(chatConversationProvider(threadId)).requireValue.messages.length, 3);
      api.offline = true;
      await c.read(chatConversationProvider(threadId).notifier).poll();
      expect(c.read(chatConversationProvider(threadId)).hasError, isFalse, reason: 'a dropped connection leaves the conversation as it was');
      expect(c.read(chatConversationProvider(threadId)).requireValue.messages.length, 3);
    });

    test('messages removed since the last poll turn into "Message removed"', () async {
      final api = _conversationApi();
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      api.on('GET /chat/threads/$threadId/messages', messagesPage([], next: 'n3', removedIds: ['m2']));
      await c.read(chatConversationProvider(threadId).notifier).poll();
      final m2 = c.read(chatConversationProvider(threadId)).requireValue.messages.firstWhere((m) => m.id == 'm2');
      expect(m2.removed, isTrue);
      expect(m2.body, isNull);
    });

    test('load older prepends the earlier page and ends at the start of the conversation', () async {
      final api = _conversationApi();
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      api.on('GET /chat/threads/$threadId/messages', messagesPage([message(-1, id: 'old1'), message(0, id: 'old0')], prev: null));
      await c.read(chatConversationProvider(threadId).notifier).loadOlder();
      expect(_lastGetMessages(api).query['before'], 'p1');
      final conv = c.read(chatConversationProvider(threadId)).requireValue;
      expect(conv.messages.first.id, 'old1');
      expect(conv.messages.length, 5);
      expect(conv.hasOlder, isFalse);
    });

    test('a failed "load older" keeps the list and says so', () async {
      final api = _conversationApi();
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      api.on('GET /chat/threads/$threadId/messages', {'title': 'x', 'code': 'INTERNAL', 'status': 500}, status: 500);
      await c.read(chatConversationProvider(threadId).notifier).loadOlder();
      final conv = c.read(chatConversationProvider(threadId)).requireValue;
      expect(conv.olderError, isNotNull);
      expect(conv.loadingOlder, isFalse);
      expect(conv.messages.length, 3);
      expect(conv.hasOlder, isTrue);
    });
  });

  group('sending', () {
    test('a sent message is shown at once and replaced by the server copy; the key is a UUID', () async {
      final api = _conversationApi(myLastReadSeq: 3);
      api.on('POST /chat/threads/$threadId/messages', {'message': message(4, mine: true, body: 'Thank you!', canDelete: true), 'outsideHours': true, 'hoursNotice': 'Teachers reply during school hours.'}, status: 201);
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      final n = c.read(chatConversationProvider(threadId).notifier);
      final f = n.send('  Thank you!  ');
      expect(c.read(chatConversationProvider(threadId)).requireValue.messages.last.state, ChatSendState.sending);
      final r = await f;
      expect(r!.outsideHours, isTrue);
      final sent = api.find('POST', '/chat/threads/$threadId/messages')!;
      expect((sent.body as Map)['body'], 'Thank you!');
      expect(RegExp(r'^[0-9a-f-]{36}$').hasMatch((sent.body as Map)['clientId'] as String), isTrue);
      final msgs = c.read(chatConversationProvider(threadId)).requireValue.messages;
      expect(msgs.map((m) => m.id), ['m1', 'm2', 'm3', 'm4']);
      expect(msgs.any((m) => m.pending), isFalse);
    });

    test('attachments are sent by file id', () async {
      final api = _conversationApi(myLastReadSeq: 3);
      api.on('POST /chat/threads/$threadId/messages', {'message': message(4, mine: true), 'outsideHours': false, 'hoursNotice': null}, status: 201);
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      await c.read(chatConversationProvider(threadId).notifier).send('', attachments: [const ChatAttachment(fileId: 'file-1', name: 'a.pdf', mimeType: 'application/pdf')]);
      expect((api.find('POST', '/chat/threads/$threadId/messages')!.body as Map)['attachmentFileIds'], ['file-1']);
    });

    test('a failed send stays on screen as "not sent"; Retry reuses the same key and lands once', () async {
      final api = _conversationApi(myLastReadSeq: 3);
      api.offline = false;
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      final n = c.read(chatConversationProvider(threadId).notifier);

      api.on('POST /chat/threads/$threadId/messages', {'title': 'Down', 'code': 'INTERNAL', 'status': 503}, status: 503);
      expect(await n.send('Hello'), isNull);
      var msgs = c.read(chatConversationProvider(threadId)).requireValue.messages;
      expect(msgs.last.state, ChatSendState.failed);
      expect(msgs.last.error, isNotEmpty);
      final firstKey = (api.find('POST', '/chat/threads/$threadId/messages')!.body as Map)['clientId'];

      api.on('POST /chat/threads/$threadId/messages', {'message': message(4, mine: true, body: 'Hello'), 'outsideHours': false, 'hoursNotice': null}, status: 201);
      await n.retry(msgs.last.clientId!);
      final secondKey = (api.find('POST', '/chat/threads/$threadId/messages')!.body as Map)['clientId'];
      expect(secondKey, firstKey, reason: 'the same idempotency key, so a message that did arrive cannot be posted twice');
      msgs = c.read(chatConversationProvider(threadId)).requireValue.messages;
      expect(msgs.where((m) => m.body == 'Hello').length, 1);
      expect(msgs.last.id, 'm4');
      expect(api.count('POST', '/chat/threads/$threadId/messages'), 2);
    });

    test('a closed conversation explains why the send failed; Delete removes the local copy', () async {
      final api = _conversationApi(myLastReadSeq: 3);
      api.on('POST /chat/threads/$threadId/messages', {'title': 'Closed', 'code': 'CHAT_THREAD_CLOSED', 'status': 409}, status: 409);
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      final n = c.read(chatConversationProvider(threadId).notifier);
      await n.send('Hello');
      final failed = c.read(chatConversationProvider(threadId)).requireValue.messages.last;
      expect(failed.error, 'This conversation was closed.');
      n.discard(failed.clientId!);
      expect(c.read(chatConversationProvider(threadId)).requireValue.messages.length, 3);
    });

    test('offline: the message waits as "not sent" with a plain explanation', () async {
      final api = _conversationApi(myLastReadSeq: 3);
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      api.offline = true;
      await c.read(chatConversationProvider(threadId).notifier).send('Hello');
      expect(c.read(chatConversationProvider(threadId)).requireValue.messages.last.error, contains('No connection'));
    });

    test('the poll can deliver my message before the POST answers without showing it twice', () async {
      final api = _conversationApi(myLastReadSeq: 3);
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      final n = c.read(chatConversationProvider(threadId).notifier);
      final mine = message(4, mine: true, body: 'Hi');
      api.onFn('POST /chat/threads/$threadId/messages', (_) {
        // the server has stored it, and a poll that ran meanwhile already returned it
        api.on('GET /chat/threads/$threadId/messages', messagesPage([mine], next: 'n4'));
        return (201, {'message': mine, 'outsideHours': false, 'hoursNotice': null});
      });
      final f = n.send('Hi');
      await n.poll();
      await f;
      final msgs = c.read(chatConversationProvider(threadId)).requireValue.messages;
      expect(msgs.where((m) => m.id == 'm4').length, 1);
      expect(msgs.any((m) => m.pending), isFalse);
    });
  });

  group('safety actions', () {
    test('delete takes my message back, report marks it, mute and block patch the thread', () async {
      final api = _conversationApi(myLastReadSeq: 3);
      api
        ..on('DELETE /chat/messages/m2', {'message': message(2, removed: true)})
        ..on('POST /chat/messages/m1/report', {'id': 'r', 'status': 'open'}, status: 201)
        ..on('POST /chat/threads/$threadId/mute', {'muted': true})
        ..on('DELETE /chat/threads/$threadId/mute', {'muted': false})
        ..on('POST /chat/threads/$threadId/block', {'blocked': [{'userId': 'u1', 'name': 'Rajesh Kulkarni'}]})
        ..on('DELETE /chat/threads/$threadId/block', {'blocked': <Object>[]});
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      final n = c.read(chatConversationProvider(threadId).notifier);
      CC read() => c.read(chatConversationProvider(threadId)).requireValue;

      await n.deleteMessage('m2');
      expect(read().messages.firstWhere((m) => m.id == 'm2').removed, isTrue);
      await n.report('m1', 'Rude language');
      expect(read().messages.firstWhere((m) => m.id == 'm1').reported, isTrue);
      expect(api.find('POST', '/chat/messages/m1/report')!.body, {'reason': 'Rude language'});
      await n.setMuted(true);
      expect(read().detail.item.muted, isTrue);
      await n.setMuted(false);
      expect(read().detail.item.muted, isFalse);
      await n.setBlocked(true);
      expect(read().detail.iBlockedSomeone, isTrue);
      await n.setBlocked(false);
      expect(read().detail.iBlockedSomeone, isFalse);
    });

    test('a refused delete (window passed) throws so the screen can explain', () async {
      final api = _conversationApi(myLastReadSeq: 3);
      api.on('DELETE /chat/messages/m2', {'title': 'Too late', 'code': 'CHAT_DELETE_WINDOW_PASSED', 'status': 403}, status: 403);
      final c = _container(api);
      _keep(c, chatConversationProvider(threadId));
      await c.read(chatConversationProvider(threadId).future);
      await expectLater(c.read(chatConversationProvider(threadId).notifier).deleteMessage('m2'), throwsA(anything));
      expect(c.read(chatConversationProvider(threadId)).requireValue.messages.firstWhere((m) => m.id == 'm2').removed, isFalse);
    });
  });

  group('inbox list', () {
    test('the first page is polled quietly and pages loaded further down are kept', () async {
      final api = FakeApi()..on('GET /chat/config', chatConfig());
      final t1 = threadItem(id: 'a');
      final t2 = threadItem(id: 'b');
      final t3 = threadItem(id: 'c');
      api.onFn('GET /chat/threads', (r) => r.query['cursor'] == null ? (200, threadList([t1, t2], next: 'page2')) : (200, threadList([t3])));
      final c = _container(api);
      const args = (studentId: childId, unreadOnly: false);
      _keep(c, chatThreadsProvider(args));
      await c.read(chatThreadsProvider(args).future);
      final n = c.read(chatThreadsProvider(args).notifier);
      await n.loadMore();
      expect(c.read(chatThreadsProvider(args)).requireValue.items.map((t) => t.id), ['a', 'b', 'c']);
      expect(api.requests.where((r) => r.path == '/chat/threads').first.query['studentId'], childId);

      // a new conversation appears on top; the loaded page-2 item stays
      api.onFn('GET /chat/threads', (r) => (200, threadList([threadItem(id: 'new'), t1], next: 'page2')));
      await n.poll();
      final list = c.read(chatThreadsProvider(args)).requireValue;
      expect(list.items.map((t) => t.id), ['new', 'a', 'c'], reason: 'first page replaced, the older loaded tail kept, no duplicates');
      api.offline = true;
      await n.poll();
      expect(c.read(chatThreadsProvider(args)).hasError, isFalse);
    });
  });
}

typedef CC = ChatConversation;
