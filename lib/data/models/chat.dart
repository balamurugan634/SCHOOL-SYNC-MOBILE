import '../json.dart';

/// Messages between families and the teachers of the child's subjects (`docs/FEATURE-CHAT.md`).
/// Every model tolerates missing or unknown fields; nothing here throws on odd input.

DateTime? _at(Object? v) => jDate(v);

/// "Teachers reply" window of the school.
class ChatHours {
  const ChatHours({this.enabled = false, this.from = '08:00', this.to = '17:00', this.days = const [], this.timezone, this.openNow = true, this.nextOpenAt, this.notice});
  final bool enabled;
  final String from;
  final String to;
  final List<int> days;
  final String? timezone;
  final bool openNow;
  final DateTime? nextOpenAt;

  /// Sentence for a guardian or student who writes outside the window; null while open.
  final String? notice;

  factory ChatHours.fromJson(Object? v) {
    final j = jsonMap(v);
    return ChatHours(
      enabled: jBool(j['enabled']),
      from: jStrOr(j['from'], '08:00'),
      to: jStrOr(j['to'], '17:00'),
      days: [for (final d in (j['days'] is List ? j['days'] as List : const [])) if (d is num) d.toInt()],
      timezone: jStr(j['timezone']),
      openNow: jBool(j['openNow'], true),
      nextOpenAt: _at(j['nextOpenAt']),
      notice: _clean(j['notice']),
    );
  }

  /// Show the "teachers reply during school hours" hint now?
  bool get closedNow => enabled && !openNow && notice != null;
}

String? _clean(Object? v) {
  final s = jStr(v)?.trim();
  return s == null || s.isEmpty ? null : s;
}

/// `GET /chat/config`.
class ChatConfig {
  const ChatConfig({
    this.enabled = false,
    this.available = false,
    this.unavailableReason,
    this.role = 'none',
    this.moderator = false,
    this.studentsEnabled = false,
    this.maxAttachments = 0,
    this.maxBodyLength = 2000,
    this.deleteWindowMinutes = 10,
    this.attachmentTypes = const [],
    this.maxAttachmentMb = 15,
    this.hours = const ChatHours(),
    this.pollMessages = 5,
    this.pollThreads = 30,
    this.pollUnread = 30,
  });

  final bool enabled;

  /// May THIS caller use messaging right now. Hide the Messages entry when false.
  final bool available;
  final String? unavailableReason;

  /// guardian | student | teacher | none
  final String role;
  final bool moderator;
  final bool studentsEnabled;
  final int maxAttachments;
  final int maxBodyLength;
  final int deleteWindowMinutes;
  final List<String> attachmentTypes;
  final double maxAttachmentMb;
  final ChatHours hours;
  final int pollMessages;
  final int pollThreads;
  final int pollUnread;

  bool get isTeacher => role == 'teacher';
  bool get canUse => available && role != 'none';
  bool get attachmentsOn => maxAttachments > 0;

  Duration get messagePoll => Duration(seconds: pollMessages.clamp(3, 120));
  Duration get threadPoll => Duration(seconds: pollThreads.clamp(10, 300));
  Duration get unreadPoll => Duration(seconds: pollUnread.clamp(10, 300));

  factory ChatConfig.fromJson(Object? v) {
    final j = jsonMap(v);
    final poll = jsonMap(j['pollSeconds']);
    return ChatConfig(
      enabled: jBool(j['enabled']),
      available: jBool(j['available']),
      unavailableReason: jStr(j['unavailableReason']),
      role: jStrOr(j['role'], 'none'),
      moderator: jBool(j['moderator']),
      studentsEnabled: jBool(j['studentsEnabled']),
      maxAttachments: jInt(j['maxAttachments']),
      maxBodyLength: jInt(j['maxBodyLength'], 2000),
      deleteWindowMinutes: jInt(j['deleteWindowMinutes'], 10),
      attachmentTypes: [for (final t in (j['attachmentTypes'] is List ? j['attachmentTypes'] as List : const [])) '$t'],
      maxAttachmentMb: jDouble(j['maxAttachmentMb'], 15),
      hours: ChatHours.fromJson(j['hours']),
      pollMessages: jInt(poll['messages'], 5),
      pollThreads: jInt(poll['threads'], 30),
      pollUnread: jInt(poll['unread'], 30),
    );
  }
}

class ChatUnread {
  const ChatUnread({this.unread = 0, this.threads = 0});
  final int unread;
  final int threads;
  factory ChatUnread.fromJson(Object? v) {
    final j = jsonMap(v);
    return ChatUnread(unread: jInt(j['unread']), threads: jInt(j['threads']));
  }
}

/// Why the caller cannot write to a conversation (`readOnlyReason`).
String chatReadOnlyText(String? reason) => switch (reason) {
  'closed' => 'This conversation was closed. You can read it, but you cannot reply.',
  'student_inactive' => 'This student is no longer at the school, so new messages are switched off.',
  'teacher_changed' => 'This teacher no longer teaches this class, so replies are switched off here. Start a conversation with the current teacher instead.',
  'blocked' => 'You can read this conversation, but you cannot send messages in it.',
  _ => 'You can read this conversation, but you cannot reply.',
};

class ChatLastMessage {
  const ChatLastMessage({required this.id, this.senderName = '', this.senderRole = '', this.mine = false, this.preview, this.hasAttachments = false, this.removed = false, this.at});
  final String id;
  final String senderName;
  final String senderRole;
  final bool mine;
  final String? preview;
  final bool hasAttachments;
  final bool removed;
  final DateTime? at;

  factory ChatLastMessage.fromJson(Json j) => ChatLastMessage(
    id: jStrOr(j['id']),
    senderName: jStrOr(j['senderName']),
    senderRole: jStrOr(j['senderRole']),
    mine: jBool(j['mine']),
    preview: jStr(j['preview']),
    hasAttachments: jBool(j['hasAttachments']),
    removed: jBool(j['removed']),
    at: _at(j['at']),
  );
}

class ChatThreadItem {
  const ChatThreadItem({
    required this.id,
    this.studentId = '',
    this.studentName = '',
    this.sectionLabel,
    this.teacherStaffId = '',
    this.teacherName = '',
    this.teacherDesignation,
    this.subjectId,
    this.subjectName,
    this.topic = '',
    this.status = 'open',
    this.canSend = true,
    this.readOnlyReason,
    this.muted = false,
    this.unread = 0,
    this.lastMessage,
    this.lastMessageAt,
    this.createdAt,
  });

  final String id;
  final String studentId;
  final String studentName;
  final String? sectionLabel;
  final String teacherStaffId;
  final String teacherName;
  final String? teacherDesignation;
  final String? subjectId;
  final String? subjectName;

  /// "Mathematics" or "Class teacher".
  final String topic;
  final String status;
  final bool canSend;
  final String? readOnlyReason;
  final bool muted;
  final int unread;
  final ChatLastMessage? lastMessage;
  final DateTime? lastMessageAt;
  final DateTime? createdAt;

  bool get closed => status == 'closed';

  /// When the list is ordered: last activity, else creation.
  DateTime? get activityAt => lastMessageAt ?? lastMessage?.at ?? createdAt;

  factory ChatThreadItem.fromJson(Json j) {
    final student = jsonMap(j['student']);
    final teacher = jsonMap(j['teacher']);
    final subject = j['subject'] is Map ? jsonMap(j['subject']) : null;
    final last = j['lastMessage'] is Map ? ChatLastMessage.fromJson(jsonMap(j['lastMessage'])) : null;
    return ChatThreadItem(
      id: jStrOr(j['id']),
      studentId: jStrOr(student['id']),
      studentName: jStrOr(student['name']),
      sectionLabel: jStr(student['sectionLabel']),
      teacherStaffId: jStrOr(teacher['staffId']),
      teacherName: jStrOr(teacher['name']),
      teacherDesignation: jStr(teacher['designation']),
      subjectId: jStr(subject?['id']),
      subjectName: jStr(subject?['name']),
      topic: jStrOr(j['topic'], subject == null ? 'Class teacher' : jStrOr(subject['name'])),
      status: jStrOr(j['status'], 'open'),
      canSend: jBool(j['canSend'], true),
      readOnlyReason: jStr(j['readOnlyReason']),
      muted: jBool(j['muted']),
      unread: jInt(j['unread']),
      lastMessage: last,
      lastMessageAt: _at(j['lastMessageAt']),
      createdAt: _at(j['createdAt']),
    );
  }

  ChatThreadItem copyWith({int? unread, bool? muted, bool? canSend, String? readOnlyReason, bool clearReadOnly = false}) => ChatThreadItem(
    id: id,
    studentId: studentId,
    studentName: studentName,
    sectionLabel: sectionLabel,
    teacherStaffId: teacherStaffId,
    teacherName: teacherName,
    teacherDesignation: teacherDesignation,
    subjectId: subjectId,
    subjectName: subjectName,
    topic: topic,
    status: status,
    canSend: canSend ?? this.canSend,
    readOnlyReason: clearReadOnly ? null : (readOnlyReason ?? this.readOnlyReason),
    muted: muted ?? this.muted,
    unread: unread ?? this.unread,
    lastMessage: lastMessage,
    lastMessageAt: lastMessageAt,
    createdAt: createdAt,
  );
}

class ChatGuardianName {
  const ChatGuardianName({required this.name, this.relationship});
  final String name;
  final String? relationship;
  String get label => relationship == null || relationship!.isEmpty ? name : '$name ($relationship)';
}

class ChatBlocked {
  const ChatBlocked({required this.userId, required this.name});
  final String userId;
  final String name;
}

class ChatThreadDetail {
  const ChatThreadDetail({required this.item, this.guardians = const [], this.teacherName = '', this.includesStudent = false, this.myLastReadSeq = 0, this.lastSeq = 0, this.blocks = const []});
  final ChatThreadItem item;
  final List<ChatGuardianName> guardians;
  final String teacherName;
  final bool includesStudent;
  final int myLastReadSeq;
  final int lastSeq;
  final List<ChatBlocked> blocks;

  bool get iBlockedSomeone => blocks.isNotEmpty;

  factory ChatThreadDetail.fromJson(Json j) {
    final p = jsonMap(j['participants']);
    return ChatThreadDetail(
      item: ChatThreadItem.fromJson(j),
      guardians: [for (final g in jsonList(p['guardians'])) ChatGuardianName(name: jStrOr(g['name']), relationship: jStr(g['relationship']))],
      teacherName: jStrOr(p['teacherName']),
      includesStudent: jBool(p['includesStudent']),
      myLastReadSeq: jInt(j['myLastReadSeq']),
      lastSeq: jInt(j['lastSeq']),
      blocks: [for (final b in jsonList(j['blocks'])) ChatBlocked(userId: jStrOr(b['userId']), name: jStrOr(b['name']))],
    );
  }

  ChatThreadDetail copyWith({ChatThreadItem? item, List<ChatBlocked>? blocks, int? myLastReadSeq}) => ChatThreadDetail(
    item: item ?? this.item,
    guardians: guardians,
    teacherName: teacherName,
    includesStudent: includesStudent,
    myLastReadSeq: myLastReadSeq ?? this.myLastReadSeq,
    lastSeq: lastSeq,
    blocks: blocks ?? this.blocks,
  );
}

class ChatAttachment {
  const ChatAttachment({required this.fileId, required this.name, this.mimeType, this.sizeBytes});
  final String fileId;
  final String name;
  final String? mimeType;
  final int? sizeBytes;

  bool get isImage => (mimeType ?? '').startsWith('image/');
  bool get isPdf => mimeType == 'application/pdf' || name.toLowerCase().endsWith('.pdf');

  factory ChatAttachment.fromJson(Json j) => ChatAttachment(fileId: jStrOr(j['fileId'] ?? j['id']), name: jStrOr(j['name'], 'File'), mimeType: jStr(j['mimeType']), sizeBytes: jIntN(j['sizeBytes']));
}

enum ChatSendState { sent, sending, failed }

class ChatMessage {
  const ChatMessage({
    required this.id,
    this.threadId = '',
    this.seq = 0,
    this.senderUserId,
    this.senderName = '',
    this.senderRole = '',
    this.relationship,
    this.mine = false,
    this.body,
    this.attachments = const [],
    this.removed = false,
    this.removedBy,
    this.reported = false,
    this.canDelete = false,
    this.createdAt,
    this.state = ChatSendState.sent,
    this.clientId,
    this.error,
  });

  final String id;
  final String threadId;

  /// Per-thread order and read marker. 0 for a message that is not on the server yet.
  final int seq;
  final String? senderUserId;
  final String senderName;

  /// guardian | student | teacher
  final String senderRole;
  final String? relationship;
  final bool mine;

  /// Null when removed.
  final String? body;
  final List<ChatAttachment> attachments;
  final bool removed;

  /// sender | moderator
  final String? removedBy;
  final bool reported;
  final bool canDelete;
  final DateTime? createdAt;

  /// Local state of a message the person is sending (never set by the server).
  final ChatSendState state;
  final String? clientId;
  final String? error;

  bool get pending => state != ChatSendState.sent;
  bool get hasText => (body ?? '').trim().isNotEmpty;

  factory ChatMessage.fromJson(Json j) => ChatMessage(
    id: jStrOr(j['id']),
    threadId: jStrOr(j['threadId']),
    seq: jInt(j['seq']),
    senderUserId: jStr(jsonMap(j['sender'])['userId']),
    senderName: jStrOr(jsonMap(j['sender'])['name']),
    senderRole: jStrOr(jsonMap(j['sender'])['role']),
    relationship: jStr(jsonMap(j['sender'])['relationship']),
    mine: jBool(j['mine']),
    body: jStr(j['body']),
    attachments: [for (final a in jsonList(j['attachments'])) ChatAttachment.fromJson(a)].where((a) => a.fileId.isNotEmpty).toList(growable: false),
    removed: jBool(j['removed']),
    removedBy: jStr(j['removedBy']),
    reported: jBool(j['reported']),
    canDelete: jBool(j['canDelete']),
    createdAt: _at(j['createdAt']),
  );

  /// A message typed on this device that the server has not confirmed.
  factory ChatMessage.local({required String clientId, required String threadId, required String body, required List<ChatAttachment> attachments, required DateTime at, ChatSendState state = ChatSendState.sending, String? error}) => ChatMessage(
    id: 'local:$clientId',
    threadId: threadId,
    mine: true,
    body: body,
    attachments: attachments,
    createdAt: at,
    state: state,
    clientId: clientId,
    error: error,
  );

  ChatMessage withState(ChatSendState s, {String? error}) => ChatMessage(
    id: id,
    threadId: threadId,
    seq: seq,
    senderUserId: senderUserId,
    senderName: senderName,
    senderRole: senderRole,
    relationship: relationship,
    mine: mine,
    body: body,
    attachments: attachments,
    removed: removed,
    removedBy: removedBy,
    reported: reported,
    canDelete: canDelete,
    createdAt: createdAt,
    state: s,
    clientId: clientId,
    error: error,
  );

  ChatMessage asRemoved(String by) => ChatMessage(
    id: id,
    threadId: threadId,
    seq: seq,
    senderUserId: senderUserId,
    senderName: senderName,
    senderRole: senderRole,
    relationship: relationship,
    mine: mine,
    body: null,
    attachments: const [],
    removed: true,
    removedBy: removedBy ?? by,
    reported: reported,
    canDelete: false,
    createdAt: createdAt,
  );

  ChatMessage asReported() => ChatMessage(
    id: id,
    threadId: threadId,
    seq: seq,
    senderUserId: senderUserId,
    senderName: senderName,
    senderRole: senderRole,
    relationship: relationship,
    mine: mine,
    body: body,
    attachments: attachments,
    removed: removed,
    removedBy: removedBy,
    reported: true,
    canDelete: canDelete,
    createdAt: createdAt,
  );

  /// Can the person still take their own message back? The server decides (`canDelete`); this also stops offering it once
  /// [window] has passed locally, so the button does not wait for the next poll to disappear.
  bool deletableAt(DateTime now, Duration window) {
    if (!canDelete || removed || pending) return false;
    final t = createdAt;
    return t == null || now.difference(t) <= window + const Duration(seconds: 5);
  }
}

class ChatMessagesPage {
  const ChatMessagesPage({this.items = const [], this.nextCursor, this.prevCursor, this.removedIds = const [], this.serverTime});
  final List<ChatMessage> items;
  final String? nextCursor;
  final String? prevCursor;
  final List<String> removedIds;
  final DateTime? serverTime;

  factory ChatMessagesPage.fromJson(Object? v) {
    final j = jsonMap(v);
    return ChatMessagesPage(
      items: [for (final m in jsonList(j['data'])) ChatMessage.fromJson(m)].where((m) => m.id.isNotEmpty).toList(growable: false),
      nextCursor: jStr(j['nextCursor']),
      prevCursor: jStr(j['prevCursor']),
      removedIds: [for (final id in (j['removedIds'] is List ? j['removedIds'] as List : const [])) '$id'],
      serverTime: _at(j['serverTime']),
    );
  }
}

class ChatSendResult {
  const ChatSendResult({required this.message, this.outsideHours = false, this.hoursNotice});
  final ChatMessage message;
  final bool outsideHours;
  final String? hoursNotice;

  factory ChatSendResult.fromJson(Object? v) {
    final j = jsonMap(v);
    return ChatSendResult(message: ChatMessage.fromJson(jsonMap(j['message'])), outsideHours: jBool(j['outsideHours']), hoursNotice: _clean(j['hoursNotice']));
  }
}

class ChatThreadCreated {
  const ChatThreadCreated({required this.thread, required this.created, this.send});
  final ChatThreadItem thread;
  final bool created;
  final ChatSendResult? send;

  factory ChatThreadCreated.fromJson(Object? v) {
    final j = jsonMap(v);
    return ChatThreadCreated(
      thread: ChatThreadItem.fromJson(jsonMap(j['thread'])),
      created: jBool(j['created']),
      send: j['message'] is Map ? ChatSendResult.fromJson(j['message']) : null,
    );
  }
}

class ChatThreadPage {
  const ChatThreadPage(this.items, this.nextCursor);
  final List<ChatThreadItem> items;
  final String? nextCursor;

  factory ChatThreadPage.fromJson(Object? v) {
    final j = jsonMap(v);
    return ChatThreadPage([for (final t in jsonList(j['data'])) ChatThreadItem.fromJson(t)].where((t) => t.id.isNotEmpty).toList(growable: false), jStr(j['nextCursor']));
  }
}

// ───────────────────────────── contacts ─────────────────────────────

class ChatTopic {
  const ChatTopic({this.subjectId, required this.name, this.threadId, this.unread = 0});

  /// Null = the class-teacher / general conversation.
  final String? subjectId;
  final String name;
  final String? threadId;
  final int unread;

  factory ChatTopic.fromJson(Json j) => ChatTopic(subjectId: jStr(j['subjectId']), name: jStrOr(j['name'], 'Class teacher'), threadId: jStr(j['threadId']), unread: jInt(j['unread']));
}

class ChatTeacherContact {
  const ChatTeacherContact({required this.staffId, required this.name, this.designation, this.photoUrl, this.isClassTeacher = false, this.topics = const []});
  final String staffId;
  final String name;
  final String? designation;
  final String? photoUrl;
  final bool isClassTeacher;
  final List<ChatTopic> topics;

  factory ChatTeacherContact.fromJson(Json j) => ChatTeacherContact(
    staffId: jStrOr(j['staffId']),
    name: jStrOr(j['name']),
    designation: jStr(j['designation']),
    photoUrl: jStr(j['photoUrl']),
    isClassTeacher: jBool(j['isClassTeacher']),
    topics: [for (final t in jsonList(j['topics'])) ChatTopic.fromJson(t)],
  );
}

/// `GET /chat/contacts?studentId=` for a guardian or student.
class ChatLearnerContacts {
  const ChatLearnerContacts({this.role = 'guardian', this.studentId = '', this.studentName = '', this.sectionLabel, this.canStart = true, this.reason, this.teachers = const []});
  final String role;
  final String studentId;
  final String studentName;
  final String? sectionLabel;
  final bool canStart;
  final String? reason;
  final List<ChatTeacherContact> teachers;

  factory ChatLearnerContacts.fromJson(Object? v) {
    final j = jsonMap(v);
    final s = jsonMap(j['student']);
    return ChatLearnerContacts(
      role: jStrOr(j['role'], 'guardian'),
      studentId: jStrOr(s['id']),
      studentName: jStrOr(s['name']),
      sectionLabel: jStr(s['sectionLabel']),
      canStart: jBool(j['canStart'], true),
      reason: _clean(j['reason']),
      teachers: [for (final t in jsonList(j['data'])) ChatTeacherContact.fromJson(t)].where((t) => t.staffId.isNotEmpty).toList(growable: false),
    );
  }
}

class ChatSection {
  const ChatSection({required this.id, required this.label, this.studentCount = 0, this.topics = const []});
  final String id;
  final String label;
  final int studentCount;
  final List<ChatTopic> topics;

  factory ChatSection.fromJson(Json j) => ChatSection(id: jStrOr(j['id']), label: jStrOr(j['label']), studentCount: jInt(j['studentCount']), topics: [for (final t in jsonList(j['topics'])) ChatTopic.fromJson(t)]);
}

class ChatStudentThread {
  const ChatStudentThread({required this.id, this.subjectId, this.name = '', this.lastMessageAt, this.unread = 0});
  final String id;
  final String? subjectId;
  final String name;
  final DateTime? lastMessageAt;
  final int unread;
  factory ChatStudentThread.fromJson(Json j) => ChatStudentThread(id: jStrOr(j['id']), subjectId: jStr(j['subjectId']), name: jStrOr(j['name']), lastMessageAt: _at(j['lastMessageAt']), unread: jInt(j['unread']));
}

class ChatStudentContact {
  const ChatStudentContact({required this.studentId, required this.name, this.admissionNo = '', this.rollNo, this.studentCanChat = false, this.guardians = const [], this.threads = const []});
  final String studentId;
  final String name;
  final String admissionNo;
  final int? rollNo;
  final bool studentCanChat;
  final List<ChatGuardianName> guardians;
  final List<ChatStudentThread> threads;

  factory ChatStudentContact.fromJson(Json j) => ChatStudentContact(
    studentId: jStrOr(j['studentId']),
    name: jStrOr(j['name']),
    admissionNo: jStrOr(j['admissionNo']),
    rollNo: jIntN(j['rollNo']),
    studentCanChat: jBool(j['studentCanChat']),
    guardians: [for (final g in jsonList(j['guardians'])) ChatGuardianName(name: jStrOr(g['name']), relationship: jStr(g['relationship']))],
    threads: [for (final t in jsonList(j['threads'])) ChatStudentThread.fromJson(t)].where((t) => t.id.isNotEmpty).toList(growable: false),
  );
}

/// `GET /chat/contacts` for a teacher: the sections, and (with `sectionId`) the students of one.
class ChatTeacherContacts {
  const ChatTeacherContacts({this.sections = const [], this.students = const []});
  final List<ChatSection> sections;
  final List<ChatStudentContact> students;

  factory ChatTeacherContacts.fromJson(Object? v) {
    final j = jsonMap(v);
    return ChatTeacherContacts(
      sections: [for (final s in jsonList(j['sections'])) ChatSection.fromJson(s)].where((s) => s.id.isNotEmpty).toList(growable: false),
      students: [for (final s in jsonList(j['students'])) ChatStudentContact.fromJson(s)].where((s) => s.studentId.isNotEmpty).toList(growable: false),
    );
  }
}
