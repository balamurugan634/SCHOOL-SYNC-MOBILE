import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/data/models/chat.dart';
import 'package:schoolsync/data/repositories/chat_repository.dart';
import 'package:schoolsync/features/chat/chat_inbox_screen.dart' show chatListTime;
import 'package:schoolsync/features/chat/chat_logic.dart';

import 'support/fake_api.dart';
import 'support/feature_fixtures.dart';

ChatRepository _repo(FakeApi api) => ChatRepository(clientFor(api));

void main() {
  group('chat models', () {
    test('config parses the contract example, including hours and poll hints', () {
      final c = ChatConfig.fromJson(chatConfig(hoursEnabled: true, openNow: false));
      expect(c.canUse, isTrue);
      expect(c.role, 'guardian');
      expect(c.maxAttachments, 3);
      expect(c.deleteWindowMinutes, 10);
      expect(c.hours.enabled, isTrue);
      expect(c.hours.closedNow, isTrue);
      expect(c.hours.notice, contains('school hours'));
      expect(c.messagePoll, const Duration(seconds: 5));
      expect(c.threadPoll, const Duration(seconds: 30));
    });

    test('config tolerates nothing at all: messaging is simply unavailable', () {
      for (final bad in <Object?>[null, 'x', 5, <Object>[], <String, dynamic>{}]) {
        final c = ChatConfig.fromJson(bad);
        expect(c.canUse, isFalse);
        expect(c.hours.closedNow, isFalse);
        expect(c.messagePoll.inSeconds, greaterThanOrEqualTo(3));
      }
    });

    test('poll hints are clamped so a bad value cannot hammer the server', () {
      final c = ChatConfig.fromJson(chatConfig(poll: {'messages': 0, 'threads': 1, 'unread': -4}));
      expect(c.messagePoll.inSeconds, 3);
      expect(c.threadPoll.inSeconds, 10);
      expect(c.unreadPoll.inSeconds, 10);
    });

    test('a student config is not usable until the school turns students on', () {
      final c = ChatConfig.fromJson(chatConfig(available: false, role: 'student', reason: 'students_disabled'));
      expect(c.canUse, isFalse);
      expect(c.unavailableReason, 'students_disabled');
    });

    test('thread item: class-teacher conversation has no subject', () {
      final t = ChatThreadItem.fromJson(threadItem(topic: 'Class teacher'));
      expect(t.subjectId, isNull);
      expect(t.topic, 'Class teacher');
      expect(t.unread, 2);
      expect(t.lastMessage?.preview, contains('worksheets'));
      expect(chatPreview(t), contains('worksheets'));
    });

    test('thread item with missing, null or odd fields never throws', () {
      final t = ChatThreadItem.fromJson({'id': 7, 'student': 'x', 'teacher': null, 'unread': 'many', 'lastMessage': 'text', 'canSend': 'yes'});
      expect(t.id, '7');
      expect(t.unread, 0);
      expect(t.canSend, isTrue);
      expect(t.lastMessage, isNull);
      expect(chatPreview(t), 'No messages yet');
      expect(ChatThreadItem.fromJson(<String, dynamic>{}).id, '');
    });

    test('preview: own messages are prefixed, removed ones say so, attachment-only messages are named', () {
      final mine = ChatThreadItem.fromJson({...threadItem(), 'lastMessage': {'id': 'x', 'mine': true, 'preview': 'Thank you', 'removed': false, 'hasAttachments': false}});
      expect(chatPreview(mine), 'You: Thank you');
      final removed = ChatThreadItem.fromJson({...threadItem(), 'lastMessage': {'id': 'x', 'removed': true, 'preview': null}});
      expect(chatPreview(removed), 'Message removed');
      final file = ChatThreadItem.fromJson({...threadItem(), 'lastMessage': {'id': 'x', 'preview': null, 'hasAttachments': true}});
      expect(chatPreview(file), 'Attachment');
    });

    test('thread detail carries participants, read position and blocks', () {
      final d = ChatThreadDetail.fromJson(threadDetail(myLastReadSeq: 1, lastSeq: 3, blocks: [{'userId': 'u9', 'name': 'Priya Sharma'}]));
      expect(d.guardians.map((g) => g.label), ['Priya Sharma (mother)', 'Rahul Sharma (father)']);
      expect(d.myLastReadSeq, 1);
      expect(d.lastSeq, 3);
      expect(d.iBlockedSomeone, isTrue);
      expect(d.item.unread, 2);
    });

    test('message: fields, removed and attachments', () {
      final m = ChatMessage.fromJson(message(4, mine: true, body: 'Thank you!', canDelete: true, attachments: [{'fileId': 'f1', 'name': 'worksheet.png', 'mimeType': 'image/png', 'sizeBytes': 20481, 'url': '/api/v1/files/f1'}]));
      expect(m.mine, isTrue);
      expect(m.seq, 4);
      expect(m.attachments.single.isImage, isTrue);
      expect(m.attachments.single.name, 'worksheet.png');
      expect(m.canDelete, isTrue);
      final r = ChatMessage.fromJson(message(5, removed: true, removedBy: 'moderator'));
      expect(r.removed, isTrue);
      expect(r.body, isNull);
      expect(r.attachments, isEmpty);
      expect(r.removedBy, 'moderator');
    });

    test('an attachment without an id is dropped, not shown', () {
      final m = ChatMessage.fromJson({...message(1), 'attachments': [{'name': 'x'}, {'fileId': 'f2', 'name': 'a.pdf', 'mimeType': 'application/pdf'}]});
      expect(m.attachments.map((a) => a.fileId), ['f2']);
      expect(m.attachments.single.isPdf, isTrue);
    });

    test('deletable only inside the window, and never once removed or pending', () {
      final at = DateTime.now().subtract(const Duration(minutes: 3));
      final m = ChatMessage.fromJson(message(1, mine: true, canDelete: true, at: at.toUtc().toIso8601String()));
      expect(m.deletableAt(DateTime.now(), const Duration(minutes: 10)), isTrue);
      expect(m.deletableAt(DateTime.now().add(const Duration(minutes: 20)), const Duration(minutes: 10)), isFalse);
      expect(ChatMessage.fromJson(message(1, mine: true, canDelete: false)).deletableAt(at, const Duration(minutes: 10)), isFalse);
      expect(m.asRemoved('sender').deletableAt(at, const Duration(minutes: 10)), isFalse);
    });

    test('messages page: cursors, removed ids and server time; junk rows are skipped', () {
      final p = ChatMessagesPage.fromJson({
        ...messagesPage([message(1), message(2)], next: 'n', prev: 'p', removedIds: ['m1']),
        'data': [message(1), 'junk', {'seq': 3}],
      });
      expect(p.items.map((m) => m.id), ['m1']);
      expect(p.nextCursor, 'n');
      expect(p.prevCursor, 'p');
      expect(p.removedIds, ['m1']);
      expect(p.serverTime, isNotNull);
      expect(ChatMessagesPage.fromJson(null).items, isEmpty);
    });

    test('send result carries the hours notice only when outside hours', () {
      final r = ChatSendResult.fromJson({'message': message(7, mine: true), 'outsideHours': true, 'hoursNotice': 'Teachers reply during school hours.'});
      expect(r.outsideHours, isTrue);
      expect(r.hoursNotice, 'Teachers reply during school hours.');
      final ok = ChatSendResult.fromJson({'message': message(8, mine: true), 'outsideHours': false, 'hoursNotice': null});
      expect(ok.hoursNotice, isNull);
    });

    test('created thread: with and without the first message', () {
      final c = ChatThreadCreated.fromJson({'created': true, 'thread': threadItem(), 'message': {'message': message(1, mine: true), 'outsideHours': false, 'hoursNotice': null}});
      expect(c.created, isTrue);
      expect(c.send?.message.id, 'm1');
      final none = ChatThreadCreated.fromJson({'created': false, 'thread': threadItem(), 'message': null});
      expect(none.created, isFalse);
      expect(none.send, isNull);
    });

    test('learner contacts: class teacher first, existing thread ids and unread counts', () {
      final c = ChatLearnerContacts.fromJson(learnerContacts());
      expect(c.canStart, isTrue);
      expect(c.studentName, 'Aarav Sharma');
      expect(c.teachers.first.isClassTeacher, isTrue);
      expect(c.teachers.first.topics.first.threadId, 'th-ct');
      expect(c.teachers.first.topics.first.unread, 1);
      expect(c.teachers.first.topics.last.threadId, isNull);
      final closed = ChatLearnerContacts.fromJson(learnerContacts(canStart: false, reason: 'This student is no longer enrolled.'));
      expect(closed.canStart, isFalse);
      expect(closed.reason, contains('no longer'));
    });

    test('teacher contacts: sections with topics, and students with guardians and threads', () {
      final s = ChatTeacherContacts.fromJson(teacherSections());
      expect(s.sections.map((e) => e.label), ['Grade 6 · A', 'Grade 7 · B']);
      expect(s.sections.first.topics.first.name, 'Class teacher');
      expect(s.sections.first.topics.first.subjectId, isNull);
      final st = ChatTeacherContacts.fromJson(teacherStudents());
      expect(st.students.first.guardians.single.label, 'Rahul Sharma (father)');
      expect(st.students.first.threads.single.subjectId, 'sub-ma');
      expect(st.students.last.guardians, isEmpty);
    });

    test('read-only reasons all have their own sentence', () {
      final seen = {for (final r in ['closed', 'student_inactive', 'teacher_changed', 'blocked', null, 'something new']) chatReadOnlyText(r)};
      expect(seen.length, 5, reason: 'unknown reasons share the generic sentence');
      expect(chatReadOnlyText('teacher_changed'), contains('no longer teaches'));
    });
  });

  group('chat logic', () {
    test('client ids are v4 UUIDs and never repeat', () {
      final ids = {for (var i = 0; i < 50; i++) newClientId()};
      expect(ids.length, 50);
      for (final id in ids) {
        expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(id), isTrue, reason: id);
      }
    });

    test('rows: date separators, the new-messages marker and sender runs', () {
      final msgs = [
        ChatMessage.fromJson(message(1, at: '2026-11-05T08:00:00.000Z')),
        ChatMessage.fromJson(message(2, at: '2026-11-05T08:01:00.000Z')),
        ChatMessage.fromJson(message(3, mine: true, at: '2026-11-06T09:00:00.000Z')),
        ChatMessage.fromJson(message(4, at: '2026-11-06T09:05:00.000Z')),
      ];
      final rows = buildChatRows(msgs, markerSeq: 2);
      final kinds = rows.map((r) => switch (r) { ChatDateRow() => 'date', ChatNewMarkerRow() => 'new', ChatMessageRow() => 'msg' }).toList();
      expect(kinds, ['date', 'msg', 'msg', 'date', 'msg', 'new', 'msg']);
      final sender = rows.whereType<ChatMessageRow>().map((r) => r.showSender).toList();
      // same teacher twice: the name shows once; own messages never show a name
      expect(sender, [true, false, false, true]);
      // no marker without unread messages
      expect(buildChatRows(msgs).whereType<ChatNewMarkerRow>(), isEmpty);
    });

    test('the marker never lands on my own message', () {
      final msgs = [ChatMessage.fromJson(message(1)), ChatMessage.fromJson(message(2, mine: true)), ChatMessage.fromJson(message(3))];
      final rows = buildChatRows(msgs, markerSeq: 1);
      final i = rows.indexWhere((r) => r is ChatNewMarkerRow);
      expect((rows[i + 1] as ChatMessageRow).message.seq, 3);
    });

    test('text splitting: only https links are links', () {
      final parts = splitChatText('See https://school.example/notes/6a. (also http://insecure.example and javascript:alert(1)) Bye');
      final links = parts.where((p) => p.link != null).toList();
      expect(links.map((p) => p.link.toString()), ['https://school.example/notes/6a']);
      expect(parts.map((p) => p.text).join(), 'See https://school.example/notes/6a. (also http://insecure.example and javascript:alert(1)) Bye', reason: 'nothing is lost or rewritten');
    });

    test('text splitting: credentials in the host, html and markdown stay plain text', () {
      expect(splitChatText('https://zoom.us@evil.example/x').where((p) => p.link != null), isEmpty);
      final html = splitChatText('<a href="https://x.example">click</a> **bold** [md](https://y.example)');
      expect(html.map((p) => p.text).join(), '<a href="https://x.example">click</a> **bold** [md](https://y.example)');
      expect(html.where((p) => p.link != null).map((p) => p.link.toString()), everyElement(startsWith('https://')));
      expect(splitChatText(''), isEmpty);
    });

    test('sender label shows a guardian relationship', () {
      expect(chatSenderLabel(ChatMessage.fromJson(message(1, role: 'guardian', name: 'Priya Sharma', relationship: 'mother'))), 'Priya Sharma (mother)');
      expect(chatSenderLabel(ChatMessage.fromJson(message(2))), 'Rajesh Kulkarni');
    });

    test('inbox time: today shows the time, yesterday says so, older shows the date', () {
      final now = DateTime(2026, 11, 6, 15);
      expect(chatListTime(DateTime(2026, 11, 6, 8, 30), now), '8:30 am');
      expect(chatListTime(DateTime(2026, 11, 5, 23), now), 'Yesterday');
      expect(chatListTime(DateTime(2026, 10, 20), now), '20 Oct');
      expect(chatListTime(null, now), '');
    });
  });

  group('chat repository (the exact requests)', () {
    test('config, unread count, threads with filters and paging', () async {
      final api = FakeApi()
        ..on('GET /chat/config', chatConfig())
        ..on('GET /chat/unread-count', {'unread': 5, 'threads': 2})
        ..on('GET /chat/threads', threadList([threadItem()], next: 'abc'));
      final repo = _repo(api);
      expect((await repo.config()).canUse, isTrue);
      final u = await repo.unreadCount();
      expect((u.unread, u.threads), (5, 2));
      final page = await repo.threads(studentId: childId, unreadOnly: true, cursor: 'c1', limit: 20);
      expect(page.nextCursor, 'abc');
      final q = api.find('GET', '/chat/threads')!.query;
      expect(q, {'studentId': childId, 'unreadOnly': 'true', 'cursor': 'c1', 'limit': 20});
      await repo.threads();
      expect(api.find('GET', '/chat/threads')!.query, {'limit': 20}, reason: 'nothing optional is sent when unused');
    });

    test('messages: newest, older page and the poll (after + since)', () async {
      final api = FakeApi()..on('GET /chat/threads/$threadId/messages', messagesPage([message(1)], next: 'n1'));
      final repo = _repo(api);
      await repo.messages(threadId);
      expect(api.requests.last.query, {'limit': 30});
      await repo.messages(threadId, before: 'p1');
      expect(api.requests.last.query, {'before': 'p1', 'limit': 30});
      await repo.messages(threadId, after: 'n1', since: DateTime.utc(2026, 11, 6, 8, 31, 5));
      expect(api.requests.last.query, {'after': 'n1', 'since': '2026-11-06T08:31:05.000Z', 'limit': 30});
      await repo.messages(threadId, since: DateTime.utc(2026, 11, 6));
      expect(api.requests.last.query.containsKey('since'), isFalse, reason: '`since` only goes with `after`');
    });

    test('send posts body, attachment ids and the idempotency key', () async {
      final api = FakeApi()..on('POST /chat/threads/$threadId/messages', {'message': message(9, mine: true), 'outsideHours': false, 'hoursNotice': null}, status: 201);
      final r = await _repo(api).send(threadId, body: 'Thank you!', attachmentFileIds: ['f1'], clientId: 'cid-1');
      expect(r.message.id, 'm9');
      expect(api.requests.last.body, {'body': 'Thank you!', 'attachmentFileIds': ['f1'], 'clientId': 'cid-1'});
    });

    test('create thread: class teacher sends a null subject, optional fields are left out', () async {
      final api = FakeApi()..on('POST /chat/threads', {'created': true, 'thread': threadItem(), 'message': null}, status: 201);
      await _repo(api).createThread(studentId: childId, staffId: 't1', body: 'Hello', clientId: 'cid-2');
      expect(api.requests.last.body, {'studentId': childId, 'staffId': 't1', 'subjectId': null, 'body': 'Hello', 'clientId': 'cid-2'});
      await _repo(api).createThread(studentId: childId, subjectId: 'sub-ma', body: '  ', clientId: 'cid-3');
      expect(api.requests.last.body, {'studentId': childId, 'subjectId': 'sub-ma', 'clientId': 'cid-3'});
    });

    test('read, report, delete, mute, block use the contract paths', () async {
      final api = FakeApi()
        ..on('POST /chat/threads/$threadId/read', {'lastReadSeq': 3, 'unread': 1})
        ..on('POST /chat/messages/m1/report', {'id': 'r1', 'status': 'open'}, status: 201)
        ..on('DELETE /chat/messages/m1', {'message': message(1, removed: true)})
        ..on('POST /chat/threads/$threadId/mute', {'muted': true})
        ..on('DELETE /chat/threads/$threadId/mute', {'muted': false})
        ..on('POST /chat/threads/$threadId/block', {'blocked': [{'userId': 'u9', 'name': 'Rajesh Kulkarni'}]})
        ..on('DELETE /chat/threads/$threadId/block', {'blocked': <Object>[]});
      final repo = _repo(api);
      expect(await repo.markRead(threadId, upToSeq: 3), 1);
      expect(api.find('POST', '/chat/threads/$threadId/read')!.body, {'upToSeq': 3});
      await repo.report('m1', 'Rude');
      expect(api.find('POST', '/chat/messages/m1/report')!.body, {'reason': 'Rude'});
      expect((await repo.deleteMessage('m1')).removed, isTrue);
      await repo.mute(threadId);
      await repo.unmute(threadId);
      expect((await repo.block(threadId)).single.name, 'Rajesh Kulkarni');
      expect(await repo.unblock(threadId), isEmpty);
      expect(api.count('DELETE', '/chat/threads/$threadId/mute'), 1);
    });

    test('contacts: a child for a learner, a section and search for a teacher', () async {
      final api = FakeApi()..on('GET /chat/contacts', learnerContacts());
      await _repo(api).learnerContacts(studentId: childId);
      expect(api.requests.last.query, {'studentId': childId});
      await _repo(api).learnerContacts();
      expect(api.requests.last.query, isEmpty, reason: 'a student sends nothing');
      await _repo(api).teacherContacts(sectionId: 's1', q: ' aar ');
      expect(api.requests.last.query, {'sectionId': 's1', 'q': 'aar'});
    });

    test('API problems arrive as AppException with the stable code', () async {
      final api = FakeApi()
        ..on('POST /chat/threads/$threadId/messages', {'title': 'Closed', 'code': 'CHAT_THREAD_CLOSED', 'status': 409}, status: 409)
        ..on('DELETE /chat/messages/m1', {'title': 'Too late', 'code': 'CHAT_DELETE_WINDOW_PASSED', 'status': 403}, status: 403);
      await expectLater(_repo(api).send(threadId, body: 'x', clientId: 'c'), throwsA(isA<AppException>().having((e) => e.code, 'code', 'CHAT_THREAD_CLOSED')));
      await expectLater(_repo(api).deleteMessage('m1'), throwsA(isA<AppException>().having((e) => e.kind, 'kind', ErrorKind.forbidden)));
    });
  });
}
