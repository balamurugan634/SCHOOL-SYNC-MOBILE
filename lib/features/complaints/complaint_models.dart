import '../../data/json.dart';

/// Complaints and queries (`/complaints/*`, contract in `packages/shared/src/complaints.ts` of the API repo). Every parser is tolerant:
/// a missing or odd field never throws. Nothing here is ever written to disk (a complaint is confidential).

enum ComplaintPriority {
  low('Low'),
  normal('Normal'),
  high('High'),
  urgent('Urgent');

  const ComplaintPriority(this.label);
  final String label;

  static ComplaintPriority parse(Object? v) => values.firstWhere((p) => p.name == v, orElse: () => normal);

  /// Shown on a card only when it is out of the ordinary, so a list stays calm.
  bool get stands => this == high || this == urgent;
}

enum ComplaintStatus {
  open('open', 'Open'),
  acknowledged('acknowledged', 'Acknowledged'),
  inReview('in_review', 'In review'),
  resolved('resolved', 'Resolved'),
  closed('closed', 'Closed'),
  reopened('reopened', 'Reopened'),
  escalated('escalated', 'Escalated');

  const ComplaintStatus(this.code, this.label);
  final String code;
  final String label;

  static ComplaintStatus parse(Object? v) => values.firstWhere((s) => s.code == v, orElse: () => open);

  /// Still needs the school's attention.
  bool get isActive => this != resolved && this != closed;

  /// Nobody has answered yet (the first-response clock runs).
  bool get unanswered => this == open || this == reopened || this == escalated;

  /// The moves a handler may make (the server answers 409 INVALID_TRANSITION for anything else).
  List<ComplaintStatus> get handlerMoves => switch (this) {
    open || reopened => const [acknowledged, inReview, resolved, escalated],
    escalated => const [acknowledged, inReview, resolved],
    acknowledged => const [inReview, resolved, escalated],
    inReview => const [acknowledged, resolved, escalated],
    resolved => const [inReview, closed],
    closed => const [],
  };

  /// The forward step offered first.
  ComplaintStatus? get primaryMove => switch (this) {
    open || reopened || escalated => acknowledged,
    acknowledged => inReview,
    inReview => resolved,
    resolved => closed,
    closed => null,
  };
}

class ComplaintCategory {
  const ComplaintCategory({required this.id, required this.name, this.defaultPriority = ComplaintPriority.normal, this.handlerRole = 'principal', this.sortOrder = 0});
  final String id;
  final String name;
  final ComplaintPriority defaultPriority;
  final String handlerRole;
  final int sortOrder;

  factory ComplaintCategory.fromJson(Json j) => ComplaintCategory(
    id: jStrOr(j['id']),
    name: jStrOr(j['name'], 'Other'),
    defaultPriority: ComplaintPriority.parse(j['defaultPriority']),
    handlerRole: jStrOr(j['handlerRole'], 'principal'),
    sortOrder: jInt(j['sortOrder']),
  );
}

class ComplaintLimits {
  const ComplaintLimits({this.subjectMax = 120, this.detailsMax = 4000, this.replyMax = 4000, this.maxAttachments = 5, this.attachmentTypes = const [], this.maxAttachmentMb = 10, this.newPerDay = 5});
  final int subjectMax;
  final int detailsMax;
  final int replyMax;
  final int maxAttachments;
  final List<String> attachmentTypes;
  final double maxAttachmentMb;
  final int newPerDay;

  /// The comment on a rating (not sent in the config; the contract's constant).
  static const commentMax = 1000;

  factory ComplaintLimits.fromJson(Object? v) {
    final j = jsonMap(v);
    const d = ComplaintLimits();
    return ComplaintLimits(
      subjectMax: jInt(j['subjectMax'], d.subjectMax),
      detailsMax: jInt(j['detailsMax'], d.detailsMax),
      replyMax: jInt(j['replyMax'], d.replyMax),
      maxAttachments: jInt(j['maxAttachments'], d.maxAttachments),
      attachmentTypes: j['attachmentTypes'] is List ? [for (final e in j['attachmentTypes'] as List) '$e'] : d.attachmentTypes,
      maxAttachmentMb: jDouble(j['maxAttachmentMb'], d.maxAttachmentMb),
      newPerDay: jInt(j['newPerDay'], d.newPerDay),
    );
  }

  /// File extensions for the file picker, from the allowed MIME types (photos and PDF). Unknown types are ignored; photos and PDF when the server names none.
  List<String> get pickerExtensions {
    const byMime = {
      'image/jpeg': ['jpg', 'jpeg'],
      'image/png': ['png'],
      'image/webp': ['webp'],
      'image/heic': ['heic'],
      'image/heif': ['heif'],
      'application/pdf': ['pdf'],
    };
    final out = <String>{};
    for (final t in attachmentTypes) {
      out.addAll(byMime[t.toLowerCase()] ?? const []);
    }
    return out.isEmpty ? const ['jpg', 'jpeg', 'png', 'webp', 'heic', 'pdf'] : out.toList(growable: false);
  }
}

/// `GET /complaints/config`: everything the "raise" form needs in one call.
class ComplaintConfig {
  const ComplaintConfig({this.enabled = true, this.canRaise = false, this.canHandle = false, this.categories = const [], this.firstResponseHours = 48, this.reopenDays = 14, this.limits = const ComplaintLimits()});
  final bool enabled;
  final bool canRaise;
  final bool canHandle;
  final List<ComplaintCategory> categories;
  final int firstResponseHours;
  final int reopenDays;
  final ComplaintLimits limits;

  factory ComplaintConfig.fromJson(Json j) => ComplaintConfig(
    enabled: jBool(j['enabled'], true),
    canRaise: jBool(j['canRaise']),
    canHandle: jBool(j['canHandle']),
    categories: jsonList(j['categories']).map(ComplaintCategory.fromJson).where((c) => c.id.isNotEmpty).toList(growable: false),
    firstResponseHours: jInt(j['firstResponseHours'], 48),
    reopenDays: jInt(j['reopenDays'], 14),
    limits: ComplaintLimits.fromJson(j['limits']),
  );

  /// "The school aims to reply within 2 days."
  String get slaText => 'The school aims to reply within ${hoursText(firstResponseHours)}.';

  static String hoursText(int h) => h < 48 ? '$h ${h == 1 ? 'hour' : 'hours'}' : '${(h / 24).round()} days';
}

/// One line of the "about" picker.
class ComplaintStaffPick {
  const ComplaintStaffPick({required this.id, required this.name, this.designation, this.subjects = const [], this.teachesMyClass = false});
  final String id;
  final String name;
  final String? designation;
  final List<String> subjects;
  final bool teachesMyClass;

  factory ComplaintStaffPick.fromJson(Json j) => ComplaintStaffPick(
    id: jStrOr(j['id']),
    name: jStrOr(j['name'], 'Staff member'),
    designation: jStr(j['designation']),
    subjects: j['subjects'] is List ? [for (final e in j['subjects'] as List) '$e'] : const [],
    teachesMyClass: jBool(j['teachesMyClass']),
  );

  /// "Mathematics, English · Class teacher" style second line.
  String get detail => [if (subjects.isNotEmpty) subjects.join(', '), if (designation != null && designation!.isNotEmpty) designation!].join(' · ');
}

class ComplaintAbout {
  const ComplaintAbout({required this.staffId, required this.name, this.designation});
  final String staffId;
  final String name;
  final String? designation;

  static ComplaintAbout? fromJson(Object? v) {
    if (v is! Map) return null;
    final j = jsonMap(v);
    final id = jStr(j['staffId']);
    if (id == null || id.isEmpty) return null;
    return ComplaintAbout(staffId: id, name: jStrOr(j['name'], 'Staff member'), designation: jStr(j['designation']));
  }

  String get label => designation == null || designation!.isEmpty ? name : '$name, $designation';
}

/// What every shape of a complaint carries.
abstract class ComplaintCore {
  ComplaintCore.fromJson(Json j)
    : id = jStrOr(j['id']),
      number = jStrOr(j['number']),
      subject = jStrOr(j['subject']),
      categoryId = jStr(j['categoryId']),
      categoryName = jStrOr(j['categoryName']),
      priority = ComplaintPriority.parse(j['priority']),
      status = ComplaintStatus.parse(j['status']),
      statusLabel = jStr(j['statusLabel']) ?? ComplaintStatus.parse(j['status']).label,
      about = ComplaintAbout.fromJson(j['about']),
      createdAt = jDate(j['createdAt']),
      lastActivityAt = jDate(j['lastActivityAt']),
      resolvedAt = jDate(j['resolvedAt']),
      closedAt = jDate(j['closedAt']),
      rating = jIntN(j['rating']);

  final String id;
  final String number;
  final String subject;
  final String? categoryId;
  final String categoryName;
  final ComplaintPriority priority;
  final ComplaintStatus status;
  final String statusLabel;

  /// The staff member it is about (null = the school in general).
  final ComplaintAbout? about;
  final DateTime? createdAt;
  final DateTime? lastActivityAt;
  final DateTime? resolvedAt;
  final DateTime? closedAt;
  final int? rating;

  DateTime? get when => lastActivityAt ?? createdAt;
}

/// An item of "my complaints". The buttons of the screens are driven by the `can*` flags and nothing else.
class ComplaintMineItem extends ComplaintCore {
  ComplaintMineItem.fromJson(super.j)
    : schoolReplies = jInt(j['schoolReplies']),
      canReply = jBool(j['canReply']),
      canReopen = jBool(j['canReopen']),
      canClose = jBool(j['canClose']),
      canRate = jBool(j['canRate']),
      super.fromJson();

  /// Public replies from the school.
  final int schoolReplies;
  final bool canReply;

  /// Resolved or closed, and still inside the reopen window.
  final bool canReopen;

  /// Resolved: "it is sorted". Anything else active: withdraw it.
  final bool canClose;

  /// Resolved or closed and not rated yet.
  final bool canRate;
}

class ComplaintRaisedBy {
  const ComplaintRaisedBy({this.userId, this.name = 'Unknown', this.kind = 'student', this.studentId, this.className, this.admissionNo});
  final String? userId;
  final String name;
  final String kind;
  final String? studentId;
  final String? className;
  final String? admissionNo;

  bool get isStaff => kind == 'staff';

  factory ComplaintRaisedBy.fromJson(Object? v) {
    final j = jsonMap(v);
    return ComplaintRaisedBy(userId: jStr(j['userId']), name: jStrOr(j['name'], 'Unknown'), kind: jStrOr(j['kind'], 'student'), studentId: jStr(j['studentId']), className: jStr(j['className']), admissionNo: jStr(j['admissionNo']));
  }

  /// "Ishaan Bose · Grade 6 A" or "Mrs. Rao (staff)".
  String get label => isStaff ? '$name (staff)' : [name, if (className != null && className!.isNotEmpty) className!].join(' · ');
}

class ComplaintAssignee {
  const ComplaintAssignee({required this.userId, required this.name});
  final String userId;
  final String name;

  static ComplaintAssignee? fromJson(Object? v) {
    if (v is! Map) return null;
    final j = jsonMap(v);
    final id = jStr(j['userId']);
    return id == null || id.isEmpty ? null : ComplaintAssignee(userId: id, name: jStrOr(j['name'], 'Handler'));
  }
}

enum ComplaintOverdue {
  firstResponse,
  resolution;

  static ComplaintOverdue? parse(Object? v) => switch (v) {
    'first_response' => firstResponse,
    'resolution' => resolution,
    _ => null,
  };
}

/// An item of the handler queue.
class ComplaintHandlerItem extends ComplaintCore {
  ComplaintHandlerItem.fromJson(super.j)
    : raisedBy = ComplaintRaisedBy.fromJson(j['raisedBy']),
      assignedTo = ComplaintAssignee.fromJson(j['assignedTo']),
      firstRespondedAt = jDate(j['firstRespondedAt']),
      firstResponseDueAt = jDate(j['firstResponseDueAt']),
      resolutionDueAt = jDate(j['resolutionDueAt']),
      overdue = ComplaintOverdue.parse(j['overdue']),
      escalationLevel = jInt(j['escalationLevel']),
      reopenCount = jInt(j['reopenCount']),
      super.fromJson();

  final ComplaintRaisedBy raisedBy;
  final ComplaintAssignee? assignedTo;
  final DateTime? firstRespondedAt;
  final DateTime? firstResponseDueAt;
  final DateTime? resolutionDueAt;

  /// Which target is missed right now (null = on time, or done).
  final ComplaintOverdue? overdue;
  final int escalationLevel;
  final int reopenCount;

  /// Open, reopened or escalated: the handler's first move is to acknowledge it.
  bool get needsAcknowledge => status.unanswered;
}

enum ComplaintEntryKind {
  reply,
  note,
  event;

  static ComplaintEntryKind parse(Object? v) => values.firstWhere((k) => k.name == v, orElse: () => reply);
}

/// One line of the thread.
class ComplaintEntry {
  const ComplaintEntry({required this.id, required this.kind, this.internal = false, this.fromMe = false, this.authorKind = 'system', this.authorName, this.body = '', this.event, this.attachments = const [], this.createdAt});
  final String id;
  final ComplaintEntryKind kind;

  /// Internal notes and events: handlers only. The family never receives these.
  final bool internal;
  final bool fromMe;

  /// `family`, `school` or `system`.
  final String authorKind;
  final String? authorName;
  final String body;
  final String? event;
  final List<Attachment> attachments;
  final DateTime? createdAt;

  bool get isNote => kind == ComplaintEntryKind.note;
  bool get isEvent => kind == ComplaintEntryKind.event;
  bool get fromSchool => authorKind == 'school';

  factory ComplaintEntry.fromJson(Json j) => ComplaintEntry(
    id: jStrOr(j['id']),
    kind: ComplaintEntryKind.parse(j['kind']),
    internal: jBool(j['internal']),
    fromMe: jBool(j['fromMe']),
    authorKind: jStrOr(j['authorKind'], 'system'),
    authorName: jStr(j['authorName']),
    body: jStrOr(j['body']),
    event: jStr(j['event']),
    attachments: Attachment.list(j['attachments']),
    createdAt: jDate(j['createdAt']),
  );
}

/// The thread, the text and the files of one complaint, in either view.
abstract interface class ComplaintDetail implements ComplaintCore {
  String get details;
  List<Attachment> get attachments;

  /// Oldest first. The family's view holds public lines only.
  List<ComplaintEntry> get entries;
  String? get ratingComment;
}

/// `view: 'mine'`: the person who raised it (the student's login, or a staff member for their own query).
class ComplaintMineDetail extends ComplaintMineItem implements ComplaintDetail {
  ComplaintMineDetail.fromJson(super.j)
    : details = jStrOr(j['details']),
      attachments = Attachment.list(j['attachments']),
      entries = jsonList(j['entries']).map(ComplaintEntry.fromJson).toList(growable: false),
      respondBy = jDate(j['respondBy']),
      ratingComment = jStr(j['ratingComment']),
      super.fromJson();

  @override
  final String details;
  @override
  final List<Attachment> attachments;
  @override
  final List<ComplaintEntry> entries;
  @override
  final String? ratingComment;

  /// When the school promised a first answer (null once it has answered).
  final DateTime? respondBy;
}

class ComplaintAssignable {
  const ComplaintAssignable({required this.userId, required this.name, this.role = ''});
  final String userId;
  final String name;
  final String role;

  factory ComplaintAssignable.fromJson(Json j) => ComplaintAssignable(userId: jStrOr(j['userId']), name: jStrOr(j['name'], 'Handler'), role: jStrOr(j['role']));
}

/// `view: 'handler'`: everything, with internal notes.
class ComplaintHandlerDetail extends ComplaintHandlerItem implements ComplaintDetail {
  ComplaintHandlerDetail.fromJson(super.j)
    : details = jStrOr(j['details']),
      attachments = Attachment.list(j['attachments']),
      entries = jsonList(j['entries']).map(ComplaintEntry.fromJson).toList(growable: false),
      ratingComment = jStr(j['ratingComment']),
      assignable = jsonList(j['assignable']).map(ComplaintAssignable.fromJson).where((a) => a.userId.isNotEmpty).toList(growable: false),
      super.fromJson();

  @override
  final String details;
  @override
  final List<Attachment> attachments;
  @override
  final List<ComplaintEntry> entries;
  @override
  final String? ratingComment;

  /// Handlers this complaint can be assigned to (not the subject, not the author).
  final List<ComplaintAssignable> assignable;
}

/// `GET /complaints/:id` and every action answer with the shape the CALLER may see, chosen by `view`.
ComplaintDetail parseComplaintDetail(Object? body) {
  final j = jsonMap(body);
  return j['view'] == 'handler' ? ComplaintHandlerDetail.fromJson(j) : ComplaintMineDetail.fromJson(j);
}

class ComplaintOverview {
  const ComplaintOverview({this.active = 0, this.unassigned = 0, this.mine = 0, this.urgent = 0, this.overdue = 0, this.overdueFirstResponse = 0, this.overdueResolution = 0, this.avgFirstResponseHours, this.satisfactionAverage, this.satisfactionCount = 0, this.byStatus = const {}});
  final int active;
  final int unassigned;
  final int mine;
  final int urgent;
  final int overdue;
  final int overdueFirstResponse;
  final int overdueResolution;

  /// Average hours to the first response over the last 90 days (null = none yet).
  final double? avgFirstResponseHours;
  final double? satisfactionAverage;
  final int satisfactionCount;
  final Map<String, int> byStatus;

  factory ComplaintOverview.fromJson(Json j) {
    final sat = jsonMap(j['satisfaction']);
    final by = jsonMap(j['byStatus']);
    return ComplaintOverview(
      active: jInt(j['active']),
      unassigned: jInt(j['unassigned']),
      mine: jInt(j['mine']),
      urgent: jInt(j['urgent']),
      overdue: jInt(j['overdue']),
      overdueFirstResponse: jInt(j['overdueFirstResponse']),
      overdueResolution: jInt(j['overdueResolution']),
      avgFirstResponseHours: jDoubleN(j['avgFirstResponseHours']),
      satisfactionAverage: jDoubleN(sat['average']),
      satisfactionCount: jInt(sat['count']),
      byStatus: {for (final e in by.entries) e.key: jInt(e.value)},
    );
  }
}

/// The filters of the handler queue. Value-equal, so a provider family can be keyed by it.
class ComplaintQueueFilter {
  const ComplaintQueueFilter({this.status = 'active', this.categoryId, this.priority, this.overdue = false, this.assignee, this.q = '', this.sortOldest = false});

  /// `active` (default), `done`, `all` or one status code.
  final String status;
  final String? categoryId;
  final ComplaintPriority? priority;
  final bool overdue;

  /// `me`, `unassigned` or a handler's user id.
  final String? assignee;
  final String q;
  final bool sortOldest;

  static const initial = ComplaintQueueFilter();

  bool get narrowed => categoryId != null || priority != null || overdue || assignee != null || q.trim().isNotEmpty;

  ComplaintQueueFilter copyWith({String? status, Object? categoryId = _keep, Object? priority = _keep, bool? overdue, Object? assignee = _keep, String? q, bool? sortOldest}) => ComplaintQueueFilter(
    status: status ?? this.status,
    categoryId: identical(categoryId, _keep) ? this.categoryId : categoryId as String?,
    priority: identical(priority, _keep) ? this.priority : priority as ComplaintPriority?,
    overdue: overdue ?? this.overdue,
    assignee: identical(assignee, _keep) ? this.assignee : assignee as String?,
    q: q ?? this.q,
    sortOldest: sortOldest ?? this.sortOldest,
  );

  /// The query string of `GET /complaints/queue`.
  Map<String, dynamic> toQuery() => {
    'status': status,
    'categoryId': ?categoryId,
    if (priority != null) 'priority': priority!.name,
    if (overdue) 'overdue': 'true',
    'assignee': ?assignee,
    if (q.trim().isNotEmpty) 'q': q.trim(),
    if (sortOldest) 'sort': 'oldest',
  };

  @override
  bool operator ==(Object other) => other is ComplaintQueueFilter && other.status == status && other.categoryId == categoryId && other.priority == priority && other.overdue == overdue && other.assignee == assignee && other.q == q && other.sortOldest == sortOldest;

  @override
  int get hashCode => Object.hash(status, categoryId, priority, overdue, assignee, q, sortOldest);
}

const Object _keep = Object();
