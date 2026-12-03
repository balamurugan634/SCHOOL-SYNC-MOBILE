/// Response bodies written from the contract (`packages/shared/src/complaints.ts`): small, one function per shape.
library;

const complaintId = '0199a000-0000-7000-8000-000000000c01';
const categoryTeaching = '0199a000-0000-7000-8000-00000000ca01';
const categorySafety = '0199a000-0000-7000-8000-00000000ca02';
const staffRaoId = '0199a000-0000-7000-8000-00000000f001';

Map<String, dynamic> complaintConfig({bool enabled = true, bool canRaise = true, bool canHandle = false, int maxAttachments = 5, int firstResponseHours = 48}) => {
  'enabled': enabled,
  'canRaise': canRaise,
  'canHandle': canHandle,
  'categories': [
    {'id': categoryTeaching, 'name': 'Teaching', 'defaultPriority': 'normal', 'handlerRole': 'principal', 'sortOrder': 1, 'active': true},
    {'id': categorySafety, 'name': 'Safety', 'defaultPriority': 'urgent', 'handlerRole': 'principal', 'sortOrder': 2, 'active': true},
  ],
  'firstResponseHours': firstResponseHours,
  'reopenDays': 14,
  'limits': {
    'subjectMax': 120,
    'detailsMax': 4000,
    'replyMax': 4000,
    'maxAttachments': maxAttachments,
    'attachmentTypes': ['image/jpeg', 'image/png', 'application/pdf'],
    'maxAttachmentMb': 10,
    'newPerDay': 5,
  },
};

Map<String, dynamic> staffPicker() => {
  'data': [
    {'id': staffRaoId, 'name': 'Mrs. Rao', 'designation': 'Class teacher', 'subjects': ['Mathematics'], 'teachesMyClass': true},
    {'id': '0199a000-0000-7000-8000-00000000f002', 'name': 'Mr. Iyer', 'designation': null, 'subjects': <String>[], 'teachesMyClass': true},
  ],
};

Map<String, dynamic> _base({String id = complaintId, String number = 'C-2026-0007', String subject = 'Homework is too much', String status = 'open', String priority = 'normal', Map<String, dynamic>? about, int? rating}) => {
  'id': id,
  'number': number,
  'subject': subject,
  'categoryId': categoryTeaching,
  'categoryName': 'Teaching',
  'priority': priority,
  'status': status,
  'statusLabel': {'open': 'Open', 'in_review': 'In review', 'resolved': 'Resolved', 'closed': 'Closed', 'acknowledged': 'Acknowledged', 'reopened': 'Reopened', 'escalated': 'Escalated'}[status],
  'about': about,
  'createdAt': '2026-11-20T04:30:00.000Z',
  'lastActivityAt': '2026-11-21T06:00:00.000Z',
  'resolvedAt': status == 'resolved' || status == 'closed' ? '2026-11-22T06:00:00.000Z' : null,
  'closedAt': status == 'closed' ? '2026-11-22T07:00:00.000Z' : null,
  'rating': rating,
};

Map<String, dynamic> mineItem({String id = complaintId, String status = 'open', String priority = 'normal', int schoolReplies = 0, bool canReply = true, bool canReopen = false, bool canClose = true, bool canRate = false, Map<String, dynamic>? about}) => {
  ..._base(id: id, status: status, priority: priority, about: about),
  'schoolReplies': schoolReplies,
  'canReply': canReply,
  'canReopen': canReopen,
  'canClose': canClose,
  'canRate': canRate,
};

Map<String, dynamic> entry({String id = 'e1', String kind = 'reply', bool internal = false, bool fromMe = false, String authorKind = 'school', String? author = 'Principal', String body = 'We are looking into it.', String? event, List<Map<String, dynamic>> files = const []}) => {
  'id': id,
  'kind': kind,
  'internal': internal,
  'fromMe': fromMe,
  'authorKind': authorKind,
  'authorName': author,
  'body': body,
  'event': event,
  'attachments': files,
  'createdAt': '2026-11-21T06:00:00.000Z',
};

Map<String, dynamic> mineDetail({String status = 'open', bool canReply = true, bool canReopen = false, bool canClose = true, bool canRate = false, String? respondBy = '2026-11-22T04:30:00.000Z', int? rating, List<Map<String, dynamic>>? entries, Map<String, dynamic>? about}) => {
  ...mineItem(status: status, canReply: canReply, canReopen: canReopen, canClose: canClose, canRate: canRate, about: about),
  'rating': rating,
  'view': 'mine',
  'details': 'We get three worksheets a night and cannot finish them.',
  'attachments': [
    {'fileId': 'f1', 'name': 'worksheet.jpg', 'mimeType': 'image/jpeg', 'sizeBytes': 120000, 'url': '/api/v1/files/f1'},
  ],
  'entries': entries ?? [entry(id: 'e0', authorKind: 'family', fromMe: true, author: 'Ishaan Bose', body: 'Any update?'), entry(), entry(id: 'e2', kind: 'event', authorKind: 'system', author: null, body: 'Marked as In review', event: 'status:in_review')],
  'respondBy': respondBy,
  'ratingComment': rating == null ? null : 'Quick answer',
};

Map<String, dynamic> handlerItem({String id = complaintId, String status = 'open', String priority = 'normal', String? overdue, bool assigned = false, Map<String, dynamic>? about, String raisedBy = 'Ishaan Bose'}) => {
  ..._base(id: id, status: status, priority: priority, about: about),
  'raisedBy': {'userId': 'u-student', 'name': raisedBy, 'kind': 'student', 'studentId': 's1', 'className': 'Grade 6 A', 'admissionNo': 'GV2026001'},
  'assignedTo': assigned ? {'userId': 'u-head', 'name': 'Dr. Mehta'} : null,
  'firstRespondedAt': null,
  'firstResponseDueAt': '2026-11-22T04:30:00.000Z',
  'resolutionDueAt': '2026-11-27T04:30:00.000Z',
  'overdue': overdue,
  'escalationLevel': 0,
  'reopenCount': 0,
};

Map<String, dynamic> handlerDetail({String status = 'open', Map<String, dynamic>? about, List<Map<String, dynamic>>? entries}) => {
  ...handlerItem(status: status, about: about, assigned: true),
  'view': 'handler',
  'details': 'We get three worksheets a night and cannot finish them.',
  'attachments': <Map<String, dynamic>>[],
  'entries': entries ??
      [
        entry(id: 'e0', authorKind: 'family', author: 'Ishaan Bose', body: 'Any update?'),
        entry(id: 'e1', kind: 'note', internal: true, fromMe: true, body: 'Spoke to the maths teacher.'),
        entry(id: 'e2', kind: 'event', internal: true, authorKind: 'system', author: null, body: 'Assigned to Dr. Mehta', event: 'assigned'),
      ],
  'ratingComment': null,
  'assignable': [
    {'userId': 'u-head', 'name': 'Dr. Mehta', 'role': 'Principal'},
    {'userId': 'u-admin', 'name': 'Ms. Kapoor', 'role': 'Administrator'},
  ],
};

Map<String, dynamic> complaintOverview({int overdue = 2}) => {
  'byStatus': {'open': 4, 'in_review': 2},
  'active': 6,
  'unassigned': 3,
  'mine': 1,
  'urgent': 1,
  'overdue': overdue,
  'overdueFirstResponse': overdue,
  'overdueResolution': 0,
  'avgFirstResponseHours': 5.5,
  'satisfaction': {'average': 4.2, 'count': 9},
};

Map<String, dynamic> cursorOf(List<Map<String, dynamic>> items, {String? next}) => {'data': items, 'nextCursor': next};
