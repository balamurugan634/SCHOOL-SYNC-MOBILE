/// Response bodies written from the contracts (docs/FEATURE-CHAT.md, FEATURE-DOCUMENTS.md, FEATURE-ACADEMICS.md).
/// The server with these tables was not running when they were written, so these are not recordings.
library;

const childId = '01a15f30-0fbd-744b-ad80-6a39209c98d9';
const threadId = '0198f6a0-0000-7000-8000-000000000001';

Map<String, dynamic> chatConfig({
  bool available = true,
  String role = 'guardian',
  String? reason,
  bool hoursEnabled = false,
  bool openNow = true,
  int maxAttachments = 3,
  Map<String, dynamic>? poll,
}) => {
  'enabled': true,
  'available': available,
  'unavailableReason': reason,
  'role': role,
  'moderator': false,
  'studentsEnabled': role == 'student',
  'maxAttachments': maxAttachments,
  'maxBodyLength': 2000,
  'deleteWindowMinutes': 10,
  'attachmentTypes': ['image/jpeg', 'image/png', 'application/pdf'],
  'maxAttachmentMb': 15,
  'hours': {
    'enabled': hoursEnabled,
    'from': '08:00',
    'to': '17:00',
    'days': [1, 2, 3, 4, 5, 6],
    'timezone': 'Asia/Kolkata',
    'openNow': openNow,
    'nextOpenAt': openNow ? null : '2026-11-07T02:30:00.000Z',
    'notice': openNow ? null : 'Teachers reply during school hours (Mon–Sat, 08:00–17:00).',
  },
  'pollSeconds': poll ?? {'messages': 5, 'threads': 30, 'unread': 30},
};

Map<String, dynamic> threadItem({
  String id = threadId,
  int unread = 2,
  bool canSend = true,
  String? readOnly,
  String status = 'open',
  bool muted = false,
  String topic = 'Mathematics',
  bool noLast = false,
  String? preview = 'I checked Aarav\'s worksheets today…',
  String teacher = 'Rajesh Kulkarni',
  String student = 'Aarav Sharma',
}) => {
  'id': id,
  'student': {'id': childId, 'name': student, 'sectionId': 's1', 'sectionLabel': 'Grade 6 · A'},
  'teacher': {'staffId': 't1', 'name': teacher, 'designation': 'Mathematics Teacher'},
  'subject': topic == 'Class teacher' ? null : {'id': 'sub1', 'name': topic},
  'topic': topic,
  'status': status,
  'canSend': canSend,
  'readOnlyReason': readOnly,
  'muted': muted,
  'unread': unread,
  'lastMessage': noLast
      ? null
      : {'id': 'm9', 'senderName': teacher, 'senderRole': 'teacher', 'mine': false, 'preview': preview, 'hasAttachments': false, 'removed': false, 'at': '2026-11-06T08:30:00.000Z'},
  'lastMessageAt': noLast ? null : '2026-11-06T08:30:00.000Z',
  'createdAt': '2026-11-04T05:00:00.000Z',
};

Map<String, dynamic> threadList(List<Map<String, dynamic>> items, {String? next}) => {'data': items, 'nextCursor': next};

Map<String, dynamic> threadDetail({
  int myLastReadSeq = 0,
  int lastSeq = 3,
  bool canSend = true,
  String? readOnly,
  bool muted = false,
  List<Map<String, String>> blocks = const [],
  bool includesStudent = false,
}) => {
  ...threadItem(unread: lastSeq - myLastReadSeq, canSend: canSend, readOnly: readOnly, muted: muted),
  'participants': {
    'guardians': [
      {'name': 'Priya Sharma', 'relationship': 'mother'},
      {'name': 'Rahul Sharma', 'relationship': 'father'},
    ],
    'teacherName': 'Rajesh Kulkarni',
    'includesStudent': includesStudent,
  },
  'myLastReadSeq': myLastReadSeq,
  'lastSeq': lastSeq,
  'blocks': blocks,
};

Map<String, dynamic> message(
  int seq, {
  String? id,
  bool mine = false,
  String? body,
  bool removed = false,
  String? removedBy,
  bool canDelete = false,
  bool reported = false,
  String at = '2026-11-06T08:30:00.000Z',
  List<Map<String, dynamic>> attachments = const [],
  String role = 'teacher',
  String name = 'Rajesh Kulkarni',
  String? relationship,
}) => {
  'id': id ?? 'm$seq',
  'threadId': threadId,
  'seq': seq,
  'sender': {'userId': mine ? 'u-me' : 'u-$name', 'name': mine ? 'Priya Sharma' : name, 'role': mine ? 'guardian' : role, 'relationship': mine ? 'mother' : relationship},
  'mine': mine,
  'body': removed ? null : (body ?? 'Message number $seq'),
  'attachments': removed ? <Object>[] : attachments,
  'removed': removed,
  'removedBy': removed ? (removedBy ?? 'sender') : null,
  'reported': reported,
  'canDelete': canDelete,
  'createdAt': at,
};

Map<String, dynamic> messagesPage(List<Map<String, dynamic>> items, {String? next, String? prev, List<String> removedIds = const [], String serverTime = '2026-11-06T08:31:05.000Z'}) => {
  'data': items,
  'nextCursor': next,
  'prevCursor': prev,
  'removedIds': removedIds,
  'serverTime': serverTime,
};

Map<String, dynamic> learnerContacts({bool canStart = true, String? reason}) => {
  'role': 'guardian',
  'student': {'id': childId, 'name': 'Aarav Sharma', 'admissionNo': 'GV20260001', 'sectionId': 's1', 'sectionLabel': 'Grade 6 · A'},
  'canStart': canStart,
  'reason': reason,
  'data': [
    {
      'staffId': 't2',
      'name': 'Sunita Verma',
      'designation': 'English Teacher',
      'photoUrl': null,
      'isClassTeacher': true,
      'topics': [
        {'subjectId': null, 'name': 'Class teacher', 'threadId': 'th-ct', 'unread': 1},
        {'subjectId': 'sub-en', 'name': 'English', 'threadId': null, 'unread': 0},
      ],
    },
    {
      'staffId': 't1',
      'name': 'Rajesh Kulkarni',
      'designation': 'Mathematics Teacher',
      'photoUrl': null,
      'isClassTeacher': false,
      'topics': [
        {'subjectId': 'sub-ma', 'name': 'Mathematics', 'threadId': null, 'unread': 0},
      ],
    },
  ],
};

Map<String, dynamic> teacherSections() => {
  'role': 'teacher',
  'sections': [
    {
      'id': 's1',
      'label': 'Grade 6 · A',
      'studentCount': 24,
      'topics': [
        {'subjectId': null, 'name': 'Class teacher'},
        {'subjectId': 'sub-ma', 'name': 'Mathematics'},
      ],
    },
    {
      'id': 's2',
      'label': 'Grade 7 · B',
      'studentCount': 20,
      'topics': [
        {'subjectId': 'sub-ma', 'name': 'Mathematics'},
      ],
    },
  ],
  'students': <Object>[],
};

Map<String, dynamic> teacherStudents() => {
  'role': 'teacher',
  'sections': <Object>[],
  'students': [
    {
      'studentId': childId,
      'name': 'Aarav Sharma',
      'admissionNo': 'GV20260001',
      'rollNo': 1,
      'studentCanChat': false,
      'guardians': [
        {'guardianId': 'g1', 'name': 'Rahul Sharma', 'relationship': 'father'},
      ],
      'threads': [
        {'id': 'th-1', 'subjectId': 'sub-ma', 'name': 'Mathematics', 'lastMessageAt': '2026-11-05T09:12:00.000Z', 'unread': 0},
      ],
    },
    {'studentId': 'st2', 'name': 'Diya Nair', 'admissionNo': 'GV20260002', 'rollNo': 2, 'studentCanChat': false, 'guardians': <Object>[], 'threads': <Object>[]},
  ],
};

Map<String, dynamic> document({
  String id = 'd1',
  String type = 'bonafide',
  String label = 'Bonafide certificate',
  String serial = 'GVS/BF/2026/000012',
  String status = 'issued',
  bool duplicate = false,
  String? revokedAt,
  String? purpose = 'Passport application',
}) => {
  'id': id,
  'serial': serial,
  'docType': type,
  'docTypeLabel': label,
  'studentId': childId,
  'studentName': 'Aarav Sharma',
  'admissionNo': 'GV20260001',
  'classLabel': 'Grade 6 A',
  'academicYear': '2026-27',
  'issuedAt': '2026-11-06T06:41:09.120Z',
  'issuedOn': '2026-11-06',
  'validUntil': null,
  'status': status,
  'revokedAt': revokedAt,
  'revokeReason': null,
  'purpose': purpose,
  'isDuplicate': duplicate,
  'copyOfId': null,
  'copyOfSerial': null,
  'issuedBy': null,
  'sizeBytes': 31845,
  'downloadUrl': '/api/v1/documents/$id/file',
  'verifyUrl': 'https://greenvalley.schoolsync.app/verify/K7M2Q9XW4P8TB3NA',
  'verifyCode': 'K7M2-Q9XW-4P8T-B3NA',
};

Map<String, dynamic> pagedOf(List<Map<String, dynamic>> items) => {
  'data': items,
  'meta': {'page': 1, 'pageSize': 50, 'total': items.length, 'totalPages': 1},
};

Map<String, dynamic> docRequest({String id = 'r1', String status = 'pending', String? note, String? issuedId, String? serial}) => {
  'id': id,
  'studentId': childId,
  'studentName': 'Aarav Sharma',
  'admissionNo': 'GV20260001',
  'classLabel': 'Grade 6 A',
  'docType': 'bonafide',
  'docTypeLabel': 'Bonafide certificate',
  'purpose': 'Bank account for the student',
  'note': null,
  'status': status,
  'requestedByUserId': 'u1',
  'requestedByName': 'Rahul Sharma',
  'requestedAt': '2026-11-06T06:30:00.000Z',
  'decidedAt': status == 'pending' ? null : '2026-11-06T07:30:00.000Z',
  'decisionNote': note,
  'issuedDocumentId': issuedId,
  'issuedSerial': serial,
  'downloadUrl': issuedId == null ? null : '/api/v1/documents/$issuedId/file',
};

Map<String, dynamic> documentTypes() => {
  'data': [
    {
      'docType': 'bonafide',
      'label': 'Bonafide certificate',
      'code': 'BF',
      'requestable': true,
      'fields': <Object>[],
      'placeholders': <Object>[],
      'defaultTemplate': '',
      'template': '',
      'customized': false,
      'usesTemplate': true,
    },
    {
      'docType': 'transfer_certificate',
      'label': 'Transfer certificate',
      'code': 'TC',
      'requestable': true,
      'fields': <Object>[],
      'placeholders': <Object>[],
      'defaultTemplate': '',
      'template': '',
      'customized': false,
      'usesTemplate': true,
    },
    {
      'docType': 'report_card',
      'label': 'Report card',
      'code': 'RC',
      'requestable': false,
      'fields': <Object>[],
      'placeholders': <Object>[],
      'defaultTemplate': '',
      'template': '',
      'customized': false,
      'usesTemplate': false,
    },
  ],
};

Map<String, dynamic> birthdays({bool enabled = true, List<Map<String, dynamic>>? items}) => {
  'from': '2026-11-06',
  'to': '2026-11-12',
  'enabled': enabled,
  'data':
      items ??
      [
        {'id': 'student:1', 'kind': 'student', 'personId': '1', 'name': 'Aarav Sharma', 'date': '2026-11-06', 'month': 11, 'day': 6, 'isToday': true, 'label': 'Grade 6 A', 'sectionId': 's1'},
        {
          'id': 'staff:2',
          'kind': 'staff',
          'personId': '2',
          'name': 'Rajesh Kulkarni',
          'date': '2026-11-08',
          'month': 11,
          'day': 8,
          'isToday': false,
          'label': 'Mathematics Teacher',
          'sectionId': null,
        },
      ],
};

Map<String, dynamic> material({String id = 'mat1', String audience = 'students', bool sharedWithMe = true, int recipientCount = 0, String? fileId = 'f1', String? url}) => {
  'id': id,
  'title': 'Fractions practice sheet',
  'description': 'Do questions 1 to 10.',
  'subjectId': 'sub-ma',
  'subjectName': 'Mathematics',
  'gradeId': 'g6',
  'gradeName': 'Grade 6',
  'sectionId': 's1',
  'sectionName': 'A',
  'fileId': fileId,
  'url': url,
  'createdBy': 'u1',
  'createdByName': 'Rajesh Kulkarni',
  'createdAt': '2026-11-05T09:00:00.000Z',
  'archivedAt': null,
  'audience': audience,
  'recipientCount': recipientCount,
  'recipients': <Object>[],
  'sharedWithMe': sharedWithMe,
};
