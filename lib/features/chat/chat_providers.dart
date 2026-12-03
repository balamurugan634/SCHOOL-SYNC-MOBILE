import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/app_exception.dart';
import '../../core/paged.dart';
import '../../core/polling.dart';
import '../../data/json.dart' show CursorPage;
import '../../data/models/chat.dart';
import '../../data/models/me.dart';
import '../../data/repositories/chat_repository.dart';
import '../auth/session.dart';
import '../learner/learner_context.dart';
import 'chat_logic.dart';

/// `GET /chat/config` for the signed-in person. Management accounts and anyone refused (403/404) get an "unavailable"
/// config so the Messages entry stays hidden; a network failure is an error (the entry stays hidden until it loads).
final chatConfigProvider = FutureProvider<ChatConfig>((ref) async {
  final experience = ref.watch(sessionProvider.select((s) => s.signedIn ? s.me?.experience : null));
  // Messaging is for families and teachers; management moderates on the web and drivers have no conversations.
  if (experience == null || experience == Experience.management || experience == Experience.driver) return const ChatConfig();
  try {
    return await ref.watch(chatRepositoryProvider).config();
  } catch (e) {
    final ex = AppException.from(e);
    if (ex.kind == ErrorKind.forbidden || ex.kind == ErrorKind.notFound) return const ChatConfig();
    rethrow;
  }
});

/// Show the Messages entry? (school switch on, and for students the students switch too.)
final chatAvailableProvider = Provider<bool>((ref) => ref.watch(chatConfigProvider).value?.canUse ?? false);

/// The badge: unread messages across all conversations. Polls `GET /chat/unread-count` every `pollSeconds.unread` while
/// the app is in the foreground, stops in the background and refreshes when the app comes back.
class ChatUnreadController extends Notifier<int> {
  Timer? _timer;

  @override
  int build() {
    ref.onDispose(_stop);
    final cfg = ref.watch(chatConfigProvider).value;
    if (cfg == null || !cfg.canUse) return 0;
    ref.listen<bool>(appResumedProvider, (_, resumed) => resumed ? _start(cfg.unreadPoll) : _stop());
    if (ref.read(appResumedProvider)) _start(cfg.unreadPoll);
    return 0;
  }

  void _start(Duration every) {
    _stop();
    unawaited(refresh());
    _timer = Timer.periodic(every, (_) => unawaited(refresh()));
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refresh() async {
    try {
      final u = await ref.read(chatRepositoryProvider).unreadCount();
      state = u.unread;
    } catch (_) {
      // keep the last number
    }
  }

  /// The server told us the new total (after marking a conversation read).
  void set(int unread) => state = unread < 0 ? 0 : unread;
}

final chatUnreadProvider = NotifierProvider<ChatUnreadController, int>(ChatUnreadController.new);

// ───────────────────────────── inbox ─────────────────────────────

typedef ChatInboxArgs = ({String? studentId, bool unreadOnly});

class ChatThreadsNotifier extends CursorNotifier<ChatThreadItem, ChatInboxArgs> {
  ChatThreadsNotifier(super.arg);

  @override
  Future<CursorPage<ChatThreadItem>> fetch(String? cursor) async {
    final p = await ref.read(chatRepositoryProvider).threads(studentId: arg.studentId, unreadOnly: arg.unreadOnly, cursor: cursor);
    return CursorPage(p.items, p.nextCursor);
  }

  /// Refreshes the first page quietly (the 30 s poll). Pages loaded further down are kept; errors are ignored.
  Future<void> poll() async {
    final cur = state.value;
    if (cur == null || cur.loadingMore) return;
    try {
      final p = await fetch(null);
      final fresh = {for (final t in p.items) t.id};
      final tail = cur.items.length > p.items.length ? cur.items.skip(p.items.length).where((t) => !fresh.contains(t.id)).toList() : <ChatThreadItem>[];
      state = AsyncData(CursorList([...p.items, ...tail], tail.isEmpty ? p.nextCursor : cur.nextCursor));
    } catch (_) {
      // keep what is on screen
    }
  }

  /// Local patch (a conversation was read, muted ...) without a refetch.
  void patch(String threadId, ChatThreadItem Function(ChatThreadItem) change) => edit((l) => [for (final t in l) t.id == threadId ? change(t) : t]);
}

/// The inbox of the current person; for a parent keyed on the selected child.
final chatThreadsProvider = AsyncNotifierProvider.autoDispose.family<ChatThreadsNotifier, CursorList<ChatThreadItem>, ChatInboxArgs>(ChatThreadsNotifier.new);

/// The inbox arguments for the signed-in person: the selected child for a parent.
final chatInboxChildProvider = Provider<String?>((ref) => ref.watch(learnerQueryIdProvider));

// ───────────────────────────── conversation ─────────────────────────────

class ChatConversation {
  const ChatConversation({
    required this.detail,
    this.messages = const [],
    this.nextCursor,
    this.prevCursor,
    this.serverTime,
    this.markerSeq,
    this.loadingOlder = false,
    this.olderError,
  });

  final ChatThreadDetail detail;

  /// Oldest first; messages being sent (or that failed) are at the end.
  final List<ChatMessage> messages;
  final String? nextCursor;
  final String? prevCursor;
  final DateTime? serverTime;

  /// Show "New messages" before the first message of someone else with a higher `seq` (null = nothing was unread).
  final int? markerSeq;
  final bool loadingOlder;
  final Object? olderError;

  bool get hasOlder => prevCursor != null;

  int get lastServerSeq {
    var s = 0;
    for (final m in messages) {
      if (!m.pending && m.seq > s) s = m.seq;
    }
    return s;
  }

  ChatConversation copyWith({ChatThreadDetail? detail, List<ChatMessage>? messages, String? nextCursor, String? prevCursor, bool clearPrev = false, DateTime? serverTime, bool? loadingOlder, Object? olderError, bool clearOlderError = false}) => ChatConversation(
    detail: detail ?? this.detail,
    messages: messages ?? this.messages,
    nextCursor: nextCursor ?? this.nextCursor,
    prevCursor: clearPrev ? null : (prevCursor ?? this.prevCursor),
    serverTime: serverTime ?? this.serverTime,
    markerSeq: markerSeq,
    loadingOlder: loadingOlder ?? this.loadingOlder,
    olderError: clearOlderError ? null : (olderError ?? this.olderError),
  );
}

class ChatConversationNotifier extends AsyncNotifier<ChatConversation> {
  ChatConversationNotifier(this.threadId);
  final String threadId;

  int _readUpTo = -1;

  ChatRepository get _repo => ref.read(chatRepositoryProvider);

  @override
  Future<ChatConversation> build() async {
    final detail = await _repo.thread(threadId);
    final page = await _repo.messages(threadId);
    final unreadAtOpen = detail.lastSeq > detail.myLastReadSeq;
    _readUpTo = detail.myLastReadSeq;
    // Mark read once the first screenful is shown.
    Timer.run(() => unawaited(markRead()));
    return ChatConversation(
      detail: detail,
      messages: page.items,
      nextCursor: page.nextCursor,
      prevCursor: page.prevCursor,
      serverTime: page.serverTime,
      markerSeq: unreadAtOpen ? detail.myLastReadSeq : null,
    );
  }

  ChatConversation? get _cur => state.value;

  void _set(ChatConversation c) => state = AsyncData(c);

  // ── reading ──

  /// Poll for newer messages and removals (`after` + `since`). Errors are ignored: the screen keeps what it has.
  Future<void> poll() async {
    final cur = _cur;
    if (cur == null) return;
    final ChatMessagesPage page;
    try {
      page = await _repo.messages(threadId, after: cur.nextCursor, since: cur.serverTime);
    } catch (_) {
      return;
    }
    final latest = _cur;
    if (latest == null) return;
    final known = {for (final m in latest.messages) m.id};
    final removed = page.removedIds.toSet();
    final fresh = [for (final m in page.items) if (!known.contains(m.id)) m];
    if (fresh.isEmpty && removed.isEmpty && page.nextCursor == latest.nextCursor) {
      if (page.serverTime != null) _set(latest.copyWith(serverTime: page.serverTime));
      return;
    }
    final server = [for (final m in latest.messages) if (!m.pending) removed.contains(m.id) ? m.asRemoved('sender') : m, ...fresh]..sort((a, b) => a.seq.compareTo(b.seq));
    final pending = [for (final m in latest.messages) if (m.pending) m];
    _set(latest.copyWith(messages: [...server, ...pending], nextCursor: page.nextCursor, serverTime: page.serverTime));
    if (fresh.any((m) => !m.mine)) unawaited(markRead());
  }

  Future<void> loadOlder() async {
    final cur = _cur;
    if (cur == null || !cur.hasOlder || cur.loadingOlder) return;
    _set(cur.copyWith(loadingOlder: true, clearOlderError: true));
    try {
      final page = await _repo.messages(threadId, before: cur.prevCursor);
      final now = _cur ?? cur;
      final known = {for (final m in now.messages) m.id};
      final older = [for (final m in page.items) if (!known.contains(m.id)) m];
      _set(now.copyWith(messages: [...older, ...now.messages], prevCursor: page.prevCursor, clearPrev: page.prevCursor == null, loadingOlder: false));
    } catch (e) {
      _set((_cur ?? cur).copyWith(loadingOlder: false, olderError: e));
    }
  }

  /// Tells the server what has been read and updates the badge. Safe to call often; it only sends when something is new.
  Future<void> markRead() async {
    final cur = _cur;
    if (cur == null) return;
    final upTo = cur.lastServerSeq;
    if (upTo <= _readUpTo) return;
    _readUpTo = upTo;
    try {
      final unread = await _repo.markRead(threadId, upToSeq: upTo);
      ref.read(chatUnreadProvider.notifier).set(unread);
      final now = _cur;
      if (now != null) _set(now.copyWith(detail: now.detail.copyWith(myLastReadSeq: upTo, item: now.detail.item.copyWith(unread: 0))));
      ref.invalidate(chatThreadsProvider);
    } catch (_) {
      _readUpTo = upTo - 1; // try again on the next opportunity
    }
  }

  // ── writing ──

  /// Sends a message. It appears at once as "sending"; a failure keeps it with a Retry that reuses the same `clientId`.
  /// Returns the server's answer (for the "teachers reply during school hours" hint), or null when it failed.
  Future<ChatSendResult?> send(String body, {List<ChatAttachment> attachments = const []}) async {
    final cur = _cur;
    if (cur == null) return null;
    final local = ChatMessage.local(clientId: newClientId(), threadId: threadId, body: body.trim(), attachments: attachments, at: DateTime.now());
    _set(cur.copyWith(messages: [...cur.messages, local]));
    return _post(local);
  }

  Future<ChatSendResult?> retry(String clientId) async {
    final cur = _cur;
    if (cur == null) return null;
    final i = cur.messages.indexWhere((m) => m.clientId == clientId);
    if (i < 0) return null;
    final sending = cur.messages[i].withState(ChatSendState.sending);
    _set(cur.copyWith(messages: [...cur.messages]..[i] = sending));
    return _post(sending);
  }

  void discard(String clientId) {
    final cur = _cur;
    if (cur == null) return;
    _set(cur.copyWith(messages: [for (final m in cur.messages) if (m.clientId != clientId) m]));
  }

  Future<ChatSendResult?> _post(ChatMessage local) async {
    final clientId = local.clientId!;
    try {
      final r = await _repo.send(threadId, body: local.body ?? '', attachmentFileIds: [for (final a in local.attachments) a.fileId], clientId: clientId);
      final now = _cur;
      if (now != null) {
        final others = [for (final m in now.messages) if (m.clientId != clientId) m];
        // The poll may already have delivered this very message; then only the local copy goes away.
        final server = [for (final m in others) if (!m.pending) m, if (!others.any((m) => m.id == r.message.id)) r.message]..sort((a, b) => a.seq.compareTo(b.seq));
        // The polling cursor stays where it is: messages from others before this one are still to be fetched.
        _set(now.copyWith(messages: [...server, for (final m in others) if (m.pending) m]));
      }
      return r;
    } catch (e) {
      final now = _cur;
      if (now != null) {
        final msg = _sendFailure(e);
        _set(now.copyWith(messages: [for (final m in now.messages) m.clientId == clientId ? m.withState(ChatSendState.failed, error: msg) : m]));
      }
      return null;
    }
  }

  String _sendFailure(Object e) {
    final ex = AppException.from(e);
    return switch (ex.code) {
      'CHAT_THREAD_CLOSED' => 'This conversation was closed.',
      'CHAT_BLOCKED' => 'You cannot send messages in this conversation.',
      'CHAT_STUDENT_INACTIVE' => 'This student is no longer at the school.',
      'CHAT_TEACHER_CHANGED' => 'This teacher no longer teaches this class.',
      'MESSAGE_TOO_LONG' => 'The message is too long.',
      'MESSAGE_EMPTY' => 'Write a message or attach a file.',
      'CHAT_RATE_LIMITED' => 'You are sending too fast. Wait a moment, then retry.',
      _ => ex.isNetwork ? 'No connection. Tap Retry when you are back online.' : ex.displayMessage,
    };
  }

  /// Takes the person's own message back. Throws the [AppException] so the screen can say why (window passed ...).
  Future<void> deleteMessage(String messageId) async {
    final removed = await _repo.deleteMessage(messageId);
    final cur = _cur;
    if (cur == null) return;
    _set(cur.copyWith(messages: [for (final m in cur.messages) m.id == messageId ? (removed.id.isEmpty ? m.asRemoved('sender') : removed) : m]));
  }

  Future<void> report(String messageId, String reason) async {
    await _repo.report(messageId, reason);
    final cur = _cur;
    if (cur == null) return;
    _set(cur.copyWith(messages: [for (final m in cur.messages) m.id == messageId ? m.asReported() : m]));
  }

  Future<void> setMuted(bool muted) async {
    if (muted) {
      await _repo.mute(threadId);
    } else {
      await _repo.unmute(threadId);
    }
    final cur = _cur;
    if (cur != null) _set(cur.copyWith(detail: cur.detail.copyWith(item: cur.detail.item.copyWith(muted: muted))));
    ref.invalidate(chatThreadsProvider);
  }

  Future<void> setBlocked(bool blocked) async {
    final list = blocked ? await _repo.block(threadId) : await _repo.unblock(threadId);
    final cur = _cur;
    if (cur != null) _set(cur.copyWith(detail: cur.detail.copyWith(blocks: blocked ? list : const [])));
  }
}

final chatConversationProvider = AsyncNotifierProvider.autoDispose.family<ChatConversationNotifier, ChatConversation, String>(ChatConversationNotifier.new);

// ───────────────────────────── contacts ─────────────────────────────

/// A parent's or student's teachers for the child (null = the student's own account).
final chatLearnerContactsProvider = FutureProvider.autoDispose.family<ChatLearnerContacts, String?>((ref, studentId) => ref.watch(chatRepositoryProvider).learnerContacts(studentId: studentId));

/// A teacher's sections.
final chatTeacherSectionsProvider = FutureProvider.autoDispose<List<ChatSection>>((ref) async => (await ref.watch(chatRepositoryProvider).teacherContacts()).sections);

/// The students of one section, optionally searched.
typedef ChatStudentQuery = ({String sectionId, String q});
final chatTeacherStudentsProvider = FutureProvider.autoDispose.family<List<ChatStudentContact>, ChatStudentQuery>((ref, a) async => (await ref.watch(chatRepositoryProvider).teacherContacts(sectionId: a.sectionId, q: a.q)).students);

/// Opens the right thread/creates it, then gives the new thread back (used by the "new message" flows).
Future<ChatThreadCreated> startConversation(WidgetRef ref, {String? studentId, String? staffId, String? subjectId, required String body, List<ChatAttachment> attachments = const []}) async {
  final created = await ref.read(chatRepositoryProvider).createThread(studentId: studentId, staffId: staffId, subjectId: subjectId, body: body, attachmentFileIds: [for (final a in attachments) a.fileId], clientId: newClientId());
  ref.invalidate(chatThreadsProvider);
  unawaited(ref.read(chatUnreadProvider.notifier).refresh());
  return created;
}
