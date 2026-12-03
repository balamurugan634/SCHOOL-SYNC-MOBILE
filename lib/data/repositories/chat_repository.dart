import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../json.dart';
import '../models/chat.dart';

/// `/chat/*` (see `docs/FEATURE-CHAT.md`). Message bodies are never logged anywhere in this layer.
class ChatRepository {
  ChatRepository(this._api);
  final ApiClient _api;

  Future<ChatConfig> config() async => ChatConfig.fromJson(await _api.get('/chat/config'));

  Future<ChatUnread> unreadCount() async => ChatUnread.fromJson(await _api.get('/chat/unread-count'));

  Future<ChatThreadPage> threads({String? studentId, String? sectionId, String? q, bool unreadOnly = false, String? cursor, int limit = 20}) async => ChatThreadPage.fromJson(
    await _api.get('/chat/threads', query: {'studentId': ?studentId, 'sectionId': ?sectionId, if (q != null && q.trim().isNotEmpty) 'q': q.trim(), if (unreadOnly) 'unreadOnly': 'true', 'cursor': ?cursor, 'limit': limit}),
  );

  Future<ChatThreadDetail> thread(String id) async => ChatThreadDetail.fromJson(jsonMap(await _api.get('/chat/threads/$id')));

  /// Oldest first. No cursor = the newest [limit]; [before] = the page before; [after] = newer messages (polling).
  Future<ChatMessagesPage> messages(String threadId, {String? after, String? before, DateTime? since, int limit = 30}) async => ChatMessagesPage.fromJson(
    await _api.get('/chat/threads/$threadId/messages', query: {'after': ?after, 'before': ?before, if (after != null && since != null) 'since': since.toUtc().toIso8601String(), 'limit': limit}),
  );

  Future<ChatSendResult> send(String threadId, {required String body, List<String> attachmentFileIds = const [], required String clientId}) async => ChatSendResult.fromJson(
    await _api.post('/chat/threads/$threadId/messages', data: {'body': body, 'attachmentFileIds': attachmentFileIds, 'clientId': clientId}),
  );

  Future<ChatThreadCreated> createThread({String? studentId, String? staffId, String? subjectId, String? body, List<String> attachmentFileIds = const [], required String clientId}) async => ChatThreadCreated.fromJson(
    await _api.post('/chat/threads', data: {
      'studentId': ?studentId,
      'staffId': ?staffId,
      'subjectId': subjectId,
      if (body != null && body.trim().isNotEmpty) 'body': body,
      if (attachmentFileIds.isNotEmpty) 'attachmentFileIds': attachmentFileIds,
      'clientId': clientId,
    }),
  );

  /// Marks the conversation read; returns the new total badge (`unread`).
  Future<int> markRead(String threadId, {int? upToSeq}) async {
    final r = jsonMap(await _api.post('/chat/threads/$threadId/read', data: {'upToSeq': ?upToSeq}));
    return jInt(r['unread']);
  }

  Future<void> report(String messageId, String reason) async {
    await _api.post('/chat/messages/$messageId/report', data: {'reason': reason});
  }

  /// Takes the person's own message back (within the delete window); returns the message as the server now shows it.
  Future<ChatMessage> deleteMessage(String messageId) async => ChatMessage.fromJson(jsonMap(jsonMap(await _api.delete('/chat/messages/$messageId'))['message']));

  Future<void> mute(String threadId) async {
    await _api.post('/chat/threads/$threadId/mute');
  }

  Future<void> unmute(String threadId) async {
    await _api.delete('/chat/threads/$threadId/mute');
  }

  /// Blocks the other side of the conversation (the server's default when no user is named).
  Future<List<ChatBlocked>> block(String threadId) async => _blocked(await _api.post('/chat/threads/$threadId/block'));

  Future<List<ChatBlocked>> unblock(String threadId) async => _blocked(await _api.delete('/chat/threads/$threadId/block'));

  List<ChatBlocked> _blocked(Object? body) => [for (final b in jsonList(jsonMap(body)['blocked'])) ChatBlocked(userId: jStrOr(b['userId']), name: jStrOr(b['name']))];

  /// Parent or student: the child's teachers. Students may omit [studentId].
  Future<ChatLearnerContacts> learnerContacts({String? studentId}) async => ChatLearnerContacts.fromJson(await _api.get('/chat/contacts', query: {'studentId': ?studentId}));

  /// Teacher: their sections (no [sectionId]) or the students and guardians of one.
  Future<ChatTeacherContacts> teacherContacts({String? sectionId, String? q}) async => ChatTeacherContacts.fromJson(await _api.get('/chat/contacts', query: {'sectionId': ?sectionId, if (q != null && q.trim().isNotEmpty) 'q': q.trim()}));
}

final chatRepositoryProvider = Provider<ChatRepository>((ref) => ChatRepository(ref.watch(apiClientProvider)));
