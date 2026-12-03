import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/util/external_launcher.dart';
import 'package:schoolsync/core/util/format.dart';
import 'package:schoolsync/data/models/chat.dart' show chatReadOnlyText;
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/chat/chat_inbox_screen.dart';
import 'package:schoolsync/features/chat/chat_new_screen.dart';
import 'package:schoolsync/features/chat/chat_thread_screen.dart';

import 'support/fake_api.dart';
import 'support/feature_fixtures.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';
import 'support/routed_harness.dart';

class _Launcher implements ExternalLauncher {
  final opened = <Uri>[];
  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}

Me _parentWithTwoChildren() {
  final raw = jsonDecode(File('test/fixtures/me_parent.json').readAsStringSync()) as Map<String, dynamic>;
  final kids = (raw['profile'] as Map)['children'] as List;
  kids.add({...(kids.first as Map).cast<String, dynamic>(), 'studentId': 'child-2', 'name': 'Diya Bose'});
  return Me.fromJson(raw);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void _phone(WidgetTester tester, {double height = 2400}) {
  tester.view.physicalSize = Size(1080, height);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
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

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

FakeApi _inboxApi({List<Map<String, dynamic>>? threads, Map<String, dynamic>? config, String? next}) => FakeApi()
  ..on('GET /chat/config', config ?? chatConfig())
  ..on('GET /chat/unread-count', {'unread': 2, 'threads': 1})
  ..on('GET /chat/threads', threadList(threads ?? [threadItem(), threadItem(id: 'th2', unread: 0, topic: 'Class teacher', teacher: 'Sunita Verma', preview: 'Thank you, see you on Friday.')], next: next));

FakeApi _threadApi({List<Map<String, dynamic>>? messages, Map<String, dynamic>? detail, Map<String, dynamic>? config}) => FakeApi()
  ..on('GET /chat/config', config ?? chatConfig())
  ..on('GET /chat/threads/$threadId', detail ?? threadDetail(myLastReadSeq: 3, lastSeq: 3))
  ..on('GET /chat/threads/$threadId/messages', messagesPage(messages ?? [message(1, at: '2026-11-05T08:00:00.000Z'), message(2, at: '2026-11-06T08:30:00.000Z'), message(3, mine: true, body: 'Thank you!', at: '2026-11-06T08:31:00.000Z')], next: 'n3'))
  ..on('POST /chat/threads/$threadId/read', {'lastReadSeq': 3, 'unread': 0})
  ..on('GET /chat/unread-count', {'unread': 0, 'threads': 0});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);
  setUp(() => appNow = () => DateTime(2026, 11, 6, 12));
  tearDown(() => appNow = DateTime.now);

  group('inbox', () {
    for (final scale in [1.0, 2.0]) {
      for (final dark in [false, true]) {
        testWidgets('lists conversations at ${(scale * 100).round()}% text${dark ? ' in dark' : ''}', (tester) async {
          _phone(tester);
          final api = _inboxApi();
          await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatInboxScreen(), textScale: scale, brightness: dark ? Brightness.dark : Brightness.light));
          await _settle(tester);
          expect(find.text('Messages'), findsWidgets);
          expect(find.text('Rajesh Kulkarni'), findsOneWidget);
          expect(find.text('Sunita Verma'), findsOneWidget);
          expect(find.text('Mathematics'), findsOneWidget, reason: 'the subject chip');
          expect(find.text('Class teacher'), findsOneWidget);
          expect(find.textContaining('worksheets'), findsOneWidget, reason: 'last message preview');
          expect(find.text('2'), findsOneWidget, reason: 'the unread badge');
          expect(find.byType(ErrorState), findsNothing);
          expect(tester.takeException(), isNull);
          await _leave(tester);
        });
      }
    }

    testWidgets('a parent sees conversations of the selected child and the list follows the child selector', (tester) async {
      _phone(tester);
      final api = _inboxApi();
      await tester.pumpWidget(await appAround(api, _parentWithTwoChildren(), const ChatInboxScreen()));
      await _settle(tester);
      expect(api.find('GET', '/chat/threads')!.query['studentId'], '01a15f30-0fbd-744b-ad80-6a39209c98d9');
      await tester.tap(find.text('Diya'));
      await _settle(tester);
      expect(api.find('GET', '/chat/threads')!.query['studentId'], 'child-2');
      await _leave(tester);
    });

    testWidgets('a student sends no studentId', (tester) async {
      _phone(tester);
      final api = _inboxApi(config: chatConfig(role: 'student'));
      await tester.pumpWidget(await appAround(api, loadMe('student'), const ChatInboxScreen()));
      await _settle(tester);
      expect(api.find('GET', '/chat/threads')!.query.containsKey('studentId'), isFalse);
      expect(find.text('Rajesh Kulkarni'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('a teacher sees "Parents of <student>" and the class', (tester) async {
      _phone(tester);
      final api = _inboxApi(config: chatConfig(role: 'teacher'));
      await tester.pumpWidget(await appAround(api, loadMe('teacher'), const ChatInboxScreen()));
      await _settle(tester);
      expect(find.text('Parents of Aarav Sharma'), findsWidgets);
      expect(find.text('Grade 6 · A'), findsWidgets);
      await _leave(tester);
    });

    testWidgets('empty: a friendly state with a way to start', (tester) async {
      _phone(tester);
      final api = _inboxApi(threads: const []);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatInboxScreen()));
      await _settle(tester);
      expect(find.text('No messages yet'), findsOneWidget);
      expect(find.text('New message'), findsWidgets);
      await _leave(tester);
    });

    testWidgets('the Unread filter asks the server for unread conversations only', (tester) async {
      _phone(tester);
      final api = _inboxApi();
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatInboxScreen()));
      await _settle(tester);
      await tester.tap(find.text('Unread'));
      await _settle(tester);
      expect(api.find('GET', '/chat/threads')!.query['unreadOnly'], 'true');
      await _leave(tester);
    });

    testWidgets('load more follows the cursor; a failed load more keeps the list', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /chat/config', chatConfig())
        ..on('GET /chat/unread-count', {'unread': 0, 'threads': 0})
        ..onFn('GET /chat/threads', (r) => r.query['cursor'] == null ? (200, threadList([threadItem(id: 'a')], next: 'page2')) : (200, threadList([threadItem(id: 'b', teacher: 'Anita Rao')])));
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatInboxScreen()));
      await _settle(tester);
      await tester.scrollUntilVisible(find.text('Load more'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Load more'));
      await _settle(tester);
      expect(api.requests.where((r) => r.path == '/chat/threads').last.query['cursor'], 'page2');
      expect(find.text('Anita Rao'), findsOneWidget);
      expect(find.text('Rajesh Kulkarni'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('messaging switched off: no list, a clear sentence', (tester) async {
      _phone(tester);
      final api = _inboxApi(config: chatConfig(available: false, role: 'none', reason: 'disabled'));
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatInboxScreen()));
      await _settle(tester);
      expect(find.text('Messages are not available'), findsOneWidget);
      expect(find.textContaining('turned messaging off'), findsOneWidget);
      expect(find.text('New message'), findsNothing);
      await _leave(tester);
    });

    testWidgets('students while the school keeps students off', (tester) async {
      _phone(tester);
      final api = _inboxApi(config: chatConfig(available: false, role: 'student', reason: 'students_disabled'));
      await tester.pumpWidget(await appAround(api, loadMe('student'), const ChatInboxScreen()));
      await _settle(tester);
      expect(find.textContaining('not turned messaging on for students'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('offline: friendly error, then it recovers with Try again', (tester) async {
      _phone(tester);
      final api = _inboxApi();
      api.offline = true;
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatInboxScreen()));
      await _settle(tester);
      expect(find.text('You are offline'), findsOneWidget);
      api.offline = false;
      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect(find.text('Rajesh Kulkarni'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('the list refreshes every 30 s while the screen is showing', (tester) async {
      _phone(tester);
      final api = _inboxApi();
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatInboxScreen()));
      await _settle(tester);
      final before = api.count('GET', '/chat/threads');
      await tester.pump(const Duration(seconds: 31));
      await _settle(tester);
      expect(api.count('GET', '/chat/threads'), before + 1);
      await _leave(tester);
    });

    testWidgets('tapping a conversation opens it; the New message button opens the picker', (tester) async {
      _phone(tester);
      final api = _inboxApi();
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, loadMe('parent'), routes: [GoRoute(path: '/screen', builder: (_, _) => const ChatInboxScreen()), stubRoute('/chat/threads/:id'), stubRoute('/chat/new')], onRouter: (r) => router = r));
      unawaitedPush(router, '/screen');
      await _settle(tester);
      await tester.tap(find.text('Rajesh Kulkarni'));
      await _settle(tester);
      expect(find.text('at /chat/threads/$threadId'), findsOneWidget);
      router.pop();
      await _settle(tester);
      await tester.tap(find.text('New message'));
      await _settle(tester);
      expect(find.text('at /chat/new'), findsOneWidget);
      await _leave(tester);
    });
  });

  group('conversation', () {
    for (final scale in [1.0, 2.0]) {
      for (final dark in [false, true]) {
        testWidgets('shows bubbles, separators and the composer at ${(scale * 100).round()}% text${dark ? ' in dark' : ''}', (tester) async {
          // at 200% text the refreshed (slightly taller) bubbles need a taller phone for the whole thread to be built
          _phone(tester, height: scale > 1 ? 4200 : 2400);
          final api = _threadApi(
            detail: threadDetail(myLastReadSeq: 1, lastSeq: 3),
            messages: [
              message(1, at: '2026-11-05T08:00:00.000Z'),
              message(2, at: '2026-11-06T08:30:00.000Z', body: 'Please look at the attached sheet.', attachments: [{'fileId': 'f1', 'name': 'worksheet.pdf', 'mimeType': 'application/pdf', 'sizeBytes': 20481, 'url': '/api/v1/files/f1'}]),
              message(3, mine: true, body: 'Thank you!', at: '2026-11-06T08:31:00.000Z'),
              message(4, removed: true, at: '2026-11-06T08:32:00.000Z'),
            ],
          );
          await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId), textScale: scale, brightness: dark ? Brightness.dark : Brightness.light));
          await _settle(tester);
          expect(find.text('Rajesh Kulkarni'), findsWidgets, reason: 'the teacher in the app bar and as sender');
          expect(find.text('Today'), findsOneWidget);
          expect(find.text('New messages'), findsOneWidget, reason: 'messages after the last read one were new');
          expect(find.text('Please look at the attached sheet.'), findsOneWidget);
          expect(find.textContaining('worksheet.pdf'), findsOneWidget);
          expect(find.text('Thank you!'), findsOneWidget);
          expect(find.text('Message removed'), findsOneWidget);
          expect(find.byTooltip('Send message'), findsOneWidget);
          expect(find.byType(ErrorState), findsNothing);
          expect(tester.takeException(), isNull);
          expect(api.find('POST', '/chat/threads/$threadId/read')!.body, {'upToSeq': 4}, reason: 'opening marks it read');
          await tester.drag(find.byType(ListView).first, const Offset(0, 900));
          await _settle(tester);
          expect(find.text('Yesterday'), findsOneWidget, reason: 'older messages are above, under their own date');
          await _leave(tester);
        });
      }
    }

    testWidgets('sending: the message appears, the POST has the text and an idempotency key', (tester) async {
      _phone(tester);
      final api = _threadApi();
      api.on('POST /chat/threads/$threadId/messages', {'message': message(4, mine: true, body: 'See you Monday'), 'outsideHours': false, 'hoursNotice': null}, status: 201);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send_rounded)).onPressed, isNull, reason: 'nothing to send yet');
      await tester.enterText(find.byType(TextField), '  See you Monday ');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await _settle(tester);
      final body = api.find('POST', '/chat/threads/$threadId/messages')!.body as Map;
      expect(body['body'], 'See you Monday');
      expect(body['clientId'], isA<String>());
      expect(find.text('See you Monday'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      await _leave(tester);
    });

    testWidgets('outside the school hours the answer\'s notice is shown, and the screen hints before sending', (tester) async {
      _phone(tester);
      const notice = 'Teachers reply during school hours (Mon–Sat, 08:00–17:00).';
      final api = _threadApi(config: chatConfig(hoursEnabled: true, openNow: false));
      api.on('POST /chat/threads/$threadId/messages', {'message': message(4, mine: true, body: 'Hello'), 'outsideHours': true, 'hoursNotice': notice}, status: 201);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      expect(find.text(notice), findsOneWidget, reason: 'the hint above the composer');
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await _settle(tester);
      expect(find.text(notice), findsNWidgets(2), reason: 'hint plus the snackbar after sending');
      await _leave(tester);
    });

    testWidgets('a failed send shows Retry; Retry sends the same key again and the message appears once', (tester) async {
      _phone(tester);
      final api = _threadApi();
      api.on('POST /chat/threads/$threadId/messages', {'title': 'Down', 'code': 'INTERNAL', 'status': 503}, status: 503);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await _settle(tester);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Hello'), findsOneWidget);
      final key = (api.find('POST', '/chat/threads/$threadId/messages')!.body as Map)['clientId'];
      api.on('POST /chat/threads/$threadId/messages', {'message': message(4, mine: true, body: 'Hello'), 'outsideHours': false, 'hoursNotice': null}, status: 201);
      await tester.tap(find.text('Retry'));
      await _settle(tester);
      expect((api.find('POST', '/chat/threads/$threadId/messages')!.body as Map)['clientId'], key);
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Hello'), findsOneWidget);
      await _leave(tester);
    });

    for (final reason in ['closed', 'student_inactive', 'teacher_changed', 'blocked']) {
      testWidgets('read-only ($reason): the reason is explained and there is no composer', (tester) async {
        _phone(tester);
        final api = _threadApi(detail: threadDetail(myLastReadSeq: 3, lastSeq: 3, canSend: false, readOnly: reason));
        await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId), textScale: 2));
        await _settle(tester);
        expect(find.byTooltip('Send message'), findsNothing);
        expect(find.text(chatReadOnlyText(reason)), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Message number 1'), findsOneWidget, reason: 'the conversation can still be read');
        expect(tester.takeException(), isNull);
        await _leave(tester);
      });
    }

    testWidgets('own message inside the delete window can be deleted; an old one cannot', (tester) async {
      _phone(tester);
      final recent = DateTime.now().subtract(const Duration(minutes: 3)).toUtc().toIso8601String();
      final api = _threadApi(messages: [message(1, mine: true, body: 'Old one', canDelete: false, at: '2026-11-01T08:00:00.000Z'), message(2, mine: true, body: 'Typo here', canDelete: true, at: recent)]);
      api.on('DELETE /chat/messages/m2', {'message': message(2, mine: true, removed: true)});
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      // the old message (the list is newest first): copy only
      await tester.tap(find.byTooltip('Message options').last);
      await _settle(tester);
      expect(find.text('Delete message'), findsNothing);
      expect(find.text('Copy text'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      // the recent one: delete
      await tester.tap(find.byTooltip('Message options').first);
      await _settle(tester);
      expect(find.text('Delete message'), findsOneWidget);
      await tester.tap(find.text('Delete message'));
      await _settle(tester);
      expect(find.text('Delete this message?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await _settle(tester);
      expect(api.count('DELETE', '/chat/messages/m2'), 1);
      expect(find.text('Message removed'), findsOneWidget);
      expect(find.text('Typo here'), findsNothing);
      await _leave(tester);
    });

    testWidgets('report: needs a reason of three characters, then posts it', (tester) async {
      _phone(tester);
      final api = _threadApi();
      api.on('POST /chat/messages/m2/report', {'id': 'r1', 'status': 'open'}, status: 201);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      await tester.tap(find.byTooltip('Message options').at(1));
      await _settle(tester);
      expect(find.text('Report to the school'), findsOneWidget);
      await tester.tap(find.text('Report to the school'));
      await _settle(tester);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Report')).onPressed, isNull);
      await tester.enterText(find.byType(TextField).last, 'Rude');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Report'));
      await _settle(tester);
      expect(api.find('POST', '/chat/messages/m2/report')!.body, {'reason': 'Rude'});
      expect(find.textContaining('Reported'), findsWidgets);
      await _leave(tester);
    });

    testWidgets('my own messages cannot be reported', (tester) async {
      _phone(tester);
      final api = _threadApi(messages: [message(1, mine: true, body: 'Mine')]);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      await tester.tap(find.byTooltip('Message options'));
      await _settle(tester);
      expect(find.text('Report to the school'), findsNothing);
      await _leave(tester);
    });

    testWidgets('overflow menu: mute, then block after a confirmation', (tester) async {
      _phone(tester);
      final api = _threadApi();
      api
        ..on('POST /chat/threads/$threadId/mute', {'muted': true})
        ..on('POST /chat/threads/$threadId/block', {'blocked': [{'userId': 'u1', 'name': 'Rajesh Kulkarni'}]});
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      await tester.tap(find.byTooltip('More options'));
      await _settle(tester);
      await tester.tap(find.text('Mute notifications'));
      await _settle(tester);
      expect(api.count('POST', '/chat/threads/$threadId/mute'), 1);
      expect(find.textContaining('Muted'), findsWidgets);

      await tester.tap(find.byTooltip('More options'));
      await _settle(tester);
      expect(find.text('Unmute'), findsOneWidget);
      await tester.tap(find.text('Block'));
      await _settle(tester);
      expect(find.text('Block Rajesh Kulkarni?'), findsOneWidget);
      expect(api.count('POST', '/chat/threads/$threadId/block'), 0, reason: 'nothing happens before the confirmation');
      await tester.tap(find.widgetWithText(FilledButton, 'Block'));
      await _settle(tester);
      expect(api.count('POST', '/chat/threads/$threadId/block'), 1);
      await tester.tap(find.byTooltip('More options'));
      await _settle(tester);
      expect(find.text('Unblock'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('a teacher is told that parents see the conversation', (tester) async {
      _phone(tester);
      final api = _threadApi(config: chatConfig(role: 'teacher'));
      await tester.pumpWidget(await appAround(api, loadMe('teacher'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      expect(find.text('Parents can see this conversation.'), findsOneWidget);
      expect(find.text('Parents of Aarav Sharma'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('new messages arrive by polling every 5 s while the screen is visible', (tester) async {
      _phone(tester);
      final api = _threadApi();
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      final before = api.count('GET', '/chat/threads/$threadId/messages');
      api.on('GET /chat/threads/$threadId/messages', messagesPage([message(4, body: 'New homework is up')], next: 'n4'));
      await tester.pump(const Duration(seconds: 5));
      await _settle(tester);
      expect(api.count('GET', '/chat/threads/$threadId/messages'), greaterThan(before));
      expect(find.text('New homework is up'), findsOneWidget);
      expect(api.requests.where((r) => r.path.endsWith('/messages')).last.query['after'], 'n3');

      // the app goes to the background: no more polling
      _background(tester);
      await tester.pump();
      final paused = api.count('GET', '/chat/threads/$threadId/messages');
      await tester.pump(const Duration(minutes: 1));
      expect(api.count('GET', '/chat/threads/$threadId/messages'), paused);
      _foreground(tester);
      await _settle(tester);
      expect(api.count('GET', '/chat/threads/$threadId/messages'), greaterThan(paused), reason: 'refetched on return');
      await _leave(tester);
    });

    testWidgets('"Load earlier messages" fetches the page before', (tester) async {
      _phone(tester);
      final api = _threadApi();
      api.on('GET /chat/threads/$threadId/messages', messagesPage([message(2), message(3)], next: 'n3', prev: 'p2'));
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      api.on('GET /chat/threads/$threadId/messages', messagesPage([message(1, body: 'The very first message')], prev: null));
      await tester.scrollUntilVisible(find.text('Load earlier messages'), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Load earlier messages'));
      await _settle(tester);
      expect(find.text('The very first message'), findsOneWidget);
      expect(find.text('Load earlier messages'), findsNothing);
      await _leave(tester);
    });

    testWidgets('message text is plain: html and markdown are shown as typed, only https links are tappable', (tester) async {
      _phone(tester);
      const text = '<b>bold</b> **x** see https://school.example/notes and http://plain.example';
      final launcher = _Launcher();
      final api = _threadApi(messages: [message(1, body: text)]);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId), overrides: [externalLauncherProvider.overrideWithValue(launcher)]));
      await _settle(tester);
      final st = tester.widget<SelectableText>(find.byType(SelectableText).first);
      final root = st.textSpan!;
      expect(root.toPlainText(), text, reason: 'nothing is interpreted or removed');
      final linked = <TextSpan>[];
      root.visitChildren((s) {
        if (s is TextSpan && s.recognizer != null) linked.add(s);
        return true;
      });
      expect(linked.map((s) => s.text), ['https://school.example/notes']);
      (linked.single.recognizer as TapGestureRecognizer).onTap!();
      await tester.pump();
      expect(launcher.opened.map((u) => u.toString()), ['https://school.example/notes']);
      await _leave(tester);
    });

    testWidgets('offline with nothing loaded: friendly error', (tester) async {
      _phone(tester);
      final api = _threadApi();
      api.offline = true;
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      expect(find.text('You are offline'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('a conversation that is not mine looks like it does not exist', (tester) async {
      _phone(tester);
      final api = _threadApi();
      api.on('GET /chat/threads/$threadId', {'title': 'Not found', 'code': 'NOT_FOUND', 'status': 404}, status: 404);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatThreadScreen(threadId: threadId)));
      await _settle(tester);
      expect(find.text('Not found'), findsOneWidget);
      await _leave(tester);
    });
  });

  group('new message', () {
    testWidgets('parent: the child\'s teachers with their subjects; an existing conversation opens, a new one is started from a sheet', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /chat/config', chatConfig())
        ..on('GET /chat/contacts', learnerContacts())
        ..on('POST /chat/threads', {'created': true, 'thread': threadItem(id: 'th-new'), 'message': {'message': message(1, mine: true, body: 'Hello Ma\'am'), 'outsideHours': false, 'hoursNotice': null}}, status: 201)
        ..on('GET /chat/threads', threadList([]))
        ..on('GET /chat/unread-count', {'unread': 0, 'threads': 0});
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, loadMe('parent'), routes: [GoRoute(path: '/screen', builder: (_, _) => const ChatNewScreen()), stubRoute('/chat/threads/:id')], onRouter: (r) => router = r));
      unawaitedPush(router, '/screen');
      await _settle(tester);
      expect(api.find('GET', '/chat/contacts')!.query, {'studentId': '01a15f30-0fbd-744b-ad80-6a39209c98d9'});
      expect(find.text('Sunita Verma'), findsOneWidget);
      expect(find.text('Class teacher'), findsWidgets);
      expect(find.text('Rajesh Kulkarni'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('1 new'), findsOneWidget);

      await tester.tap(find.text('English'));
      await _settle(tester);
      expect(find.text('Message Sunita Verma'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send message')).onPressed, isNull, reason: 'a first message is required');
      await tester.enterText(find.byType(TextField).last, 'Hello Ma\'am');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send message'));
      await _settle(tester);
      final body = api.find('POST', '/chat/threads')!.body as Map;
      expect(body['studentId'], '01a15f30-0fbd-744b-ad80-6a39209c98d9');
      expect(body['staffId'], 't2');
      expect(body['subjectId'], 'sub-en');
      expect(body['body'], 'Hello Ma\'am');
      expect(find.text('at /chat/threads/th-new'), findsOneWidget, reason: 'then the conversation opens');
      await _leave(tester);
    });

    testWidgets('parent: an existing conversation opens instead of creating a new one', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /chat/config', chatConfig())
        ..on('GET /chat/contacts', learnerContacts());
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, loadMe('parent'), routes: [GoRoute(path: '/screen', builder: (_, _) => const ChatNewScreen()), stubRoute('/chat/threads/:id')], onRouter: (r) => router = r));
      unawaitedPush(router, '/screen');
      await _settle(tester);
      await tester.tap(find.text('Open your conversation'));
      await _settle(tester);
      expect(find.text('at /chat/threads/th-ct'), findsOneWidget);
      expect(api.count('POST', '/chat/threads'), 0);
      await _leave(tester);
    });

    testWidgets('a child who left: old conversations stay, new ones are not offered', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /chat/config', chatConfig())
        ..on('GET /chat/contacts', learnerContacts(canStart: false, reason: 'This student is no longer at the school.'));
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatNewScreen(), textScale: 2));
      await _settle(tester);
      expect(find.text('This student is no longer at the school.'), findsOneWidget);
      expect(find.text('Not available'), findsWidgets);
      expect(tester.takeException(), isNull);
      await _leave(tester);
    });

    testWidgets('start errors are explained in the sheet', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /chat/config', chatConfig())
        ..on('GET /chat/contacts', learnerContacts())
        ..on('POST /chat/threads', {'title': 'Slow down', 'code': 'CHAT_RATE_LIMITED', 'status': 429}, status: 429);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const ChatNewScreen()));
      await _settle(tester);
      await tester.tap(find.text('English'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Hi');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send message'));
      await _settle(tester);
      expect(find.textContaining('too fast'), findsOneWidget);
      await _leave(tester);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('teacher: class, student, topic, message at ${(scale * 100).round()}% text', (tester) async {
        _phone(tester);
        final api = FakeApi()
          ..on('GET /chat/config', chatConfig(role: 'teacher'))
          ..onFn('GET /chat/contacts', (r) => (200, r.query.containsKey('sectionId') ? teacherStudents() : teacherSections()))
          ..on('POST /chat/threads', {'created': true, 'thread': threadItem(id: 'th-t'), 'message': null}, status: 201);
        late GoRouter router;
        await tester.pumpWidget(await routedApp(api, loadMe('teacher'), textScale: scale, routes: [GoRoute(path: '/screen', builder: (_, _) => const ChatNewScreen()), stubRoute('/chat/threads/:id')], onRouter: (r) => router = r));
        unawaitedPush(router, '/screen');
        await _settle(tester);
        expect(find.text('Grade 6 · A'), findsOneWidget);
        expect(api.requests.where((r) => r.path == '/chat/contacts').last.query['sectionId'], 's1');
        expect(find.text('Aarav Sharma'), findsOneWidget);
        expect(find.textContaining('Rahul Sharma (father)'), findsOneWidget);
        expect(find.text('No parent with an account yet'), findsOneWidget);

        await tester.tap(find.text('Aarav Sharma'));
        await _settle(tester);
        expect(find.text('Message the parents of Aarav Sharma'), findsOneWidget);
        // the existing Mathematics conversation is offered instead of a second one
        await tester.tap(find.text('Mathematics'));
        await _settle(tester);
        expect(find.textContaining('already have a conversation'), findsOneWidget);
        await tester.tap(find.text('Class teacher').last);
        await _settle(tester);
        await tester.enterText(find.byType(TextField).last, 'Aarav did very well this week.');
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, 'Send message'));
        await _settle(tester);
        final body = api.find('POST', '/chat/threads')!.body as Map;
        expect(body['studentId'], childId);
        expect(body['subjectId'], isNull);
        expect(body.containsKey('staffId'), isFalse, reason: 'a teacher is always themselves');
        expect(find.text('at /chat/threads/th-t'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _leave(tester);
      });
    }

    testWidgets('teacher: a student without a parent account cannot be messaged', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /chat/config', chatConfig(role: 'teacher'))
        ..onFn('GET /chat/contacts', (r) => (200, r.query.containsKey('sectionId') ? teacherStudents() : teacherSections()));
      await tester.pumpWidget(await appAround(api, loadMe('teacher'), const ChatNewScreen()));
      await _settle(tester);
      await tester.tap(find.text('Diya Nair'));
      await _settle(tester);
      expect(find.textContaining('No parent with an app account'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Hello');
      await tester.pump();
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send message')).onPressed, isNull);
      await _leave(tester);
    });

    testWidgets('teacher: searching students asks the server with q', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /chat/config', chatConfig(role: 'teacher'))
        ..onFn('GET /chat/contacts', (r) => (200, r.query.containsKey('sectionId') ? teacherStudents() : teacherSections()));
      await tester.pumpWidget(await appAround(api, loadMe('teacher'), const ChatNewScreen()));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).first, 'aar');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await _settle(tester);
      expect(api.requests.where((r) => r.path == '/chat/contacts').last.query['q'], 'aar');
      await _leave(tester);
    });
  });
}

void unawaitedPush(GoRouter router, String path) {
  router.push<void>(path);
}
