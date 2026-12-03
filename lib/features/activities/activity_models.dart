import '../../data/json.dart';

/// ECA, extra-curricular activities (`/activities/*`; contract in `packages/shared/src/activities.ts` of the API repo). Every parser is
/// tolerant: a missing or unknown field never throws. Dates are school-local `YYYY-MM-DD`, times `HH:MM`.

T _byCode<T extends Enum>(List<T> values, Object? v, T fallback, String Function(T) code) {
  for (final e in values) {
    if (code(e) == v) return e;
  }
  return fallback;
}

enum ActivityStatus {
  draft('draft', 'Draft'),
  open('open', 'Open for sign-up'),
  running('running', 'Running'),
  closed('closed', 'Closed');

  const ActivityStatus(this.code, this.label);
  final String code;
  final String label;
  static ActivityStatus parse(Object? v) => _byCode(values, v, draft, (e) => e.code);
}

enum ParticipantStatus {
  pending('pending', 'Waiting for approval'),
  active('active', 'Joined'),
  waitlisted('waitlisted', 'On the waiting list'),
  rejected('rejected', 'Not accepted'),
  left('left', 'Left'),
  removed('removed', 'Removed');

  const ParticipantStatus(this.code, this.label);
  final String code;
  final String label;
  static ParticipantStatus parse(Object? v) => _byCode(values, v, pending, (e) => e.code);
  static ParticipantStatus? parseOrNull(Object? v) => v == null ? null : parse(v);
}

enum ActivityLevel {
  school('school', 'School'),
  interSchool('inter_school', 'Inter-school'),
  district('district', 'District'),
  state('state', 'State'),
  national('national', 'National'),
  international('international', 'International');

  const ActivityLevel(this.code, this.label);
  final String code;
  final String label;
  static ActivityLevel parse(Object? v) => _byCode(values, v, school, (e) => e.code);
}

enum Attendance {
  present('present', 'Present'),
  absent('absent', 'Absent');

  const Attendance(this.code, this.label);
  final String code;
  final String label;
  static Attendance? parse(Object? v) => v == null ? null : _byCode(values, v, present, (e) => e.code);
}

class InChargeStaff {
  const InChargeStaff({required this.staffId, required this.name});
  final String staffId;
  final String name;
  factory InChargeStaff.fromJson(Json j) => InChargeStaff(staffId: jStrOr(j['staffId']), name: jStrOr(j['name']));
}

/// What the signed-in student can do with an activity (`my` on the card). Null for staff.
class ActivityMine {
  const ActivityMine({this.status, this.participantId, this.waitlistPosition, this.canJoin = false, this.reason, this.canLeave = false, this.needsApproval = false});
  final ParticipantStatus? status;
  final String? participantId;
  final int? waitlistPosition;
  final bool canJoin;

  /// NOT_OPEN | NOT_ELIGIBLE | ALREADY_JOINED | LIMIT_REACHED | NOT_A_STUDENT | STUDENT_INACTIVE
  final String? reason;
  final bool canLeave;
  final bool needsApproval;

  static ActivityMine? from(Object? v) {
    if (v is! Map) return null;
    final j = jsonMap(v);
    return ActivityMine(
      status: ParticipantStatus.parseOrNull(j['status']),
      participantId: jStr(j['participantId']),
      waitlistPosition: jIntN(j['waitlistPosition']),
      canJoin: jBool(j['canJoin']),
      reason: jStr(j['reason']),
      canLeave: jBool(j['canLeave']),
      needsApproval: jBool(j['needsApproval']),
    );
  }
}

class ActivityCan {
  const ActivityCan({this.edit = false, this.manage = false, this.delete = false});
  final bool edit;
  final bool manage;
  final bool delete;
  factory ActivityCan.fromJson(Object? v) {
    final j = jsonMap(v);
    return ActivityCan(edit: jBool(j['edit']), manage: jBool(j['manage']), delete: jBool(j['delete']));
  }
}

class SessionBrief {
  const SessionBrief({required this.id, this.date, this.startTime, this.endTime, this.topic, this.venue, this.cancelled = false});
  final String id;
  final DateTime? date;
  final String? startTime;
  final String? endTime;
  final String? topic;
  final String? venue;
  final bool cancelled;

  factory SessionBrief.fromJson(Json j) => SessionBrief(
    id: jStrOr(j['id']),
    date: jDay(j['date']),
    startTime: jStr(j['startTime']),
    endTime: jStr(j['endTime']),
    topic: jStr(j['topic']),
    venue: jStr(j['venue']),
    cancelled: jBool(j['cancelled']),
  );
  static SessionBrief? from(Object? v) => v is Map ? SessionBrief.fromJson(jsonMap(v)) : null;
}

class ActivityCard {
  const ActivityCard({
    required this.id,
    required this.name,
    this.categoryName = '',
    this.categoryId = '',
    this.status = ActivityStatus.open,
    this.coverUrl,
    this.venue,
    this.scheduleText = '',
    this.academicYearName = '',
    this.termName,
    this.startDate,
    this.endDate,
    this.eligibleGradeNames = const [],
    this.capacity = 0,
    this.enrolled = 0,
    this.spotsLeft,
    this.feeMinor = 0,
    this.inCharge = const [],
    this.requiresApproval = false,
    this.pendingCount,
    this.waitlistCount,
    this.my,
    this.can = const ActivityCan(),
  });

  final String id;
  final String name;
  final String categoryName;
  final String categoryId;
  final ActivityStatus status;
  final String? coverUrl;
  final String? venue;
  final String scheduleText;
  final String academicYearName;
  final String? termName;
  final DateTime? startDate;
  final DateTime? endDate;
  final List<String> eligibleGradeNames;
  final int capacity;
  final int enrolled;

  /// Null = unlimited.
  final int? spotsLeft;
  final int feeMinor;
  final List<InChargeStaff> inCharge;
  final bool requiresApproval;
  final int? pendingCount;
  final int? waitlistCount;
  final ActivityMine? my;
  final ActivityCan can;

  bool get full => spotsLeft != null && spotsLeft! <= 0;
  bool get unlimited => capacity == 0;
  String get inChargeText => inCharge.map((e) => e.name).where((e) => e.isNotEmpty).join(', ');

  factory ActivityCard.fromJson(Json j) => ActivityCard(
    id: jStrOr(j['id']),
    name: jStrOr(j['name'], 'Activity'),
    categoryName: jStrOr(j['categoryName']),
    categoryId: jStrOr(j['categoryId']),
    status: ActivityStatus.parse(j['status']),
    coverUrl: jStr(j['coverUrl']),
    venue: jStr(j['venue']),
    scheduleText: jStrOr(j['scheduleText']),
    academicYearName: jStrOr(j['academicYearName']),
    termName: jStr(j['termName']),
    startDate: jDay(j['startDate']),
    endDate: jDay(j['endDate']),
    eligibleGradeNames: [for (final g in (j['eligibleGradeNames'] is List ? j['eligibleGradeNames'] as List : const [])) '$g'],
    capacity: jInt(j['capacity']),
    enrolled: jInt(j['enrolled']),
    spotsLeft: jIntN(j['spotsLeft']),
    feeMinor: jInt(j['feeMinor']),
    inCharge: jsonList(j['inCharge']).map(InChargeStaff.fromJson).toList(growable: false),
    requiresApproval: jBool(j['requiresApproval']),
    pendingCount: jIntN(j['pendingCount']),
    waitlistCount: jIntN(j['waitlistCount']),
    my: ActivityMine.from(j['my']),
    can: ActivityCan.fromJson(j['can']),
  );
}

class ActivityDetail {
  const ActivityDetail({required this.card, this.description, this.upcoming = const [], this.achievements = const [], this.attendancePct, this.sessionCount = 0});
  final ActivityCard card;
  final String? description;
  final List<SessionBrief> upcoming;
  final List<Achievement> achievements;
  final double? attendancePct;
  final int sessionCount;

  String get id => card.id;

  factory ActivityDetail.fromJson(Json j) => ActivityDetail(
    card: ActivityCard.fromJson(j),
    description: jStr(j['description']),
    upcoming: jsonList(j['upcoming']).map(SessionBrief.fromJson).toList(growable: false),
    achievements: jsonList(j['achievements']).map(Achievement.fromJson).toList(growable: false),
    attendancePct: jDoubleN(j['attendancePct']),
    sessionCount: jInt(j['sessionCount']),
  );
}

class Participant {
  const Participant({
    required this.id,
    required this.studentId,
    required this.studentName,
    this.admissionNo = '',
    this.gradeName,
    this.sectionName,
    this.status = ParticipantStatus.active,
    this.source = 'self',
    this.requestedAt,
    this.joinedAt,
    this.decidedByName,
    this.consentBy,
    this.consentAt,
    this.waitlistPosition,
    this.sessionsAttended = 0,
    this.sessionsMarked = 0,
    this.attendancePct,
    this.feeInvoiceStatus,
  });

  final String id;
  final String studentId;
  final String studentName;
  final String admissionNo;
  final String? gradeName;
  final String? sectionName;
  final ParticipantStatus status;
  final String source;
  final DateTime? requestedAt;
  final DateTime? joinedAt;
  final String? decidedByName;
  final String? consentBy;
  final DateTime? consentAt;
  final int? waitlistPosition;
  final int sessionsAttended;
  final int sessionsMarked;
  final double? attendancePct;
  final String? feeInvoiceStatus;

  String get className => [gradeName, sectionName].whereType<String>().where((e) => e.isNotEmpty).join(' ');

  factory Participant.fromJson(Json j) => Participant(
    id: jStrOr(j['id']),
    studentId: jStrOr(j['studentId']),
    studentName: jStrOr(j['studentName']),
    admissionNo: jStrOr(j['admissionNo']),
    gradeName: jStr(j['gradeName']),
    sectionName: jStr(j['sectionName']),
    status: ParticipantStatus.parse(j['status']),
    source: jStrOr(j['source'], 'self'),
    requestedAt: jDate(j['requestedAt']),
    joinedAt: jDate(j['joinedAt']),
    decidedByName: jStr(j['decidedByName']),
    consentBy: jStr(j['consentBy']),
    consentAt: jDate(j['consentAt']),
    waitlistPosition: jIntN(j['waitlistPosition']),
    sessionsAttended: jInt(j['sessionsAttended']),
    sessionsMarked: jInt(j['sessionsMarked']),
    attendancePct: jDoubleN(j['attendancePct']),
    feeInvoiceStatus: jStr(j['feeInvoiceStatus']),
  );
}

/// A row of the requests queue: a participation with the activity it is for.
class ActivityRequest {
  const ActivityRequest({required this.participant, required this.activityId, this.activityName = '', this.activityCategory = '', this.capacity = 0, this.enrolled = 0});
  final Participant participant;
  final String activityId;
  final String activityName;
  final String activityCategory;
  final int capacity;
  final int enrolled;

  factory ActivityRequest.fromJson(Json j) => ActivityRequest(
    participant: Participant.fromJson(j),
    activityId: jStrOr(j['activityId']),
    activityName: jStrOr(j['activityName']),
    activityCategory: jStrOr(j['activityCategory']),
    capacity: jInt(j['capacity']),
    enrolled: jInt(j['enrolled']),
  );
}

class MyActivity {
  const MyActivity({
    required this.participantId,
    required this.activity,
    this.status = ParticipantStatus.active,
    this.waitlistPosition,
    this.sessionsAttended = 0,
    this.sessionsMarked = 0,
    this.attendancePct,
    this.achievementCount = 0,
    this.nextSession,
  });
  final String participantId;
  final ParticipantStatus status;
  final int? waitlistPosition;
  final int sessionsAttended;
  final int sessionsMarked;
  final double? attendancePct;
  final int achievementCount;
  final SessionBrief? nextSession;
  final ActivityCard activity;

  factory MyActivity.fromJson(Json j) {
    final a = jsonMap(j['activity']);
    return MyActivity(
      participantId: jStrOr(j['participantId']),
      status: ParticipantStatus.parse(j['status']),
      waitlistPosition: jIntN(j['waitlistPosition']),
      sessionsAttended: jInt(j['sessionsAttended']),
      sessionsMarked: jInt(j['sessionsMarked']),
      attendancePct: jDoubleN(j['attendancePct']),
      achievementCount: jInt(j['achievementCount']),
      nextSession: SessionBrief.from(j['nextSession']),
      activity: ActivityCard(
        id: jStrOr(a['id']),
        name: jStrOr(a['name'], 'Activity'),
        categoryName: jStrOr(a['categoryName']),
        status: ActivityStatus.parse(a['status']),
        coverUrl: jStr(a['coverUrl']),
        venue: jStr(a['venue']),
        scheduleText: jStrOr(a['scheduleText']),
        academicYearName: jStrOr(a['academicYearName']),
        feeMinor: jInt(a['feeMinor']),
        inCharge: jsonList(a['inCharge']).map(InChargeStaff.fromJson).toList(growable: false),
      ),
    );
  }
}

class MyActivities {
  const MyActivities({this.items = const [], this.years = const []});
  final List<MyActivity> items;
  final List<({String id, String name, bool isCurrent})> years;

  /// Activities the student holds or waits for right now (not left, rejected or removed).
  List<MyActivity> get current => [
    for (final a in items)
      if (a.status == ParticipantStatus.active || a.status == ParticipantStatus.pending || a.status == ParticipantStatus.waitlisted) a,
  ];

  /// History: the others.
  List<MyActivity> get past => [
    for (final a in items)
      if (!(a.status == ParticipantStatus.active || a.status == ParticipantStatus.pending || a.status == ParticipantStatus.waitlisted)) a,
  ];

  factory MyActivities.fromJson(Json j) => MyActivities(
    items: jsonList(j['data']).map(MyActivity.fromJson).toList(growable: false),
    years: [for (final y in jsonList(j['years'])) (id: jStrOr(y['id']), name: jStrOr(y['name']), isCurrent: jBool(y['isCurrent']))],
  );
}

class ActivitySession {
  const ActivitySession({required this.brief, this.notes, this.attendanceTaken = false, this.presentCount = 0, this.absentCount = 0, this.myMark});
  final SessionBrief brief;
  final String? notes;
  final bool attendanceTaken;
  final int presentCount;
  final int absentCount;
  final Attendance? myMark;

  String get id => brief.id;
  factory ActivitySession.fromJson(Json j) => ActivitySession(
    brief: SessionBrief.fromJson(j),
    notes: jStr(j['notes']),
    attendanceTaken: jBool(j['attendanceTaken']),
    presentCount: jInt(j['presentCount']),
    absentCount: jInt(j['absentCount']),
    myMark: Attendance.parse(j['myMark']),
  );
}

class RosterRow {
  const RosterRow({required this.studentId, required this.studentName, this.admissionNo = '', this.rollNo, this.className, this.status});
  final String studentId;
  final String studentName;
  final String admissionNo;
  final int? rollNo;
  final String? className;

  /// Null = not marked yet (the screen shows "present" as the default).
  final Attendance? status;

  factory RosterRow.fromJson(Json j) => RosterRow(
    studentId: jStrOr(j['studentId']),
    studentName: jStrOr(j['studentName']),
    admissionNo: jStrOr(j['admissionNo']),
    rollNo: jIntN(j['rollNo']),
    className: jStr(j['className']),
    status: Attendance.parse(j['status']),
  );
}

class Roster {
  const Roster({required this.session, this.students = const []});
  final ActivitySession session;
  final List<RosterRow> students;
  factory Roster.fromJson(Json j) => Roster(session: ActivitySession.fromJson(jsonMap(j['session'])), students: jsonList(j['students']).map(RosterRow.fromJson).toList(growable: false));
}

class AchievementPerson {
  const AchievementPerson({required this.studentId, required this.name, this.className});
  final String studentId;
  final String name;
  final String? className;
  factory AchievementPerson.fromJson(Json j) => AchievementPerson(studentId: jStrOr(j['studentId']), name: jStrOr(j['name']), className: jStr(j['className']));
}

class Achievement {
  const Achievement({
    required this.id,
    required this.title,
    this.activityId = '',
    this.activityName = '',
    this.level = ActivityLevel.school,
    this.date,
    this.venue,
    this.result,
    this.position,
    this.description,
    this.certificate,
    this.photos = const [],
    this.participants = const [],
    this.participantCount = 0,
    this.announced = false,
    this.mine = false,
  });
  final String id;
  final String title;
  final String activityId;
  final String activityName;
  final ActivityLevel level;
  final DateTime? date;
  final String? venue;
  final String? result;
  final int? position;
  final String? description;
  final Attachment? certificate;
  final List<Attachment> photos;
  final List<AchievementPerson> participants;
  final int participantCount;
  final bool announced;
  final bool mine;

  /// "Winner, 1st" / "Runner up".
  String get resultText => [if (result != null && result!.isNotEmpty) result!, if (position != null) ordinal(position!)].join(', ');

  factory Achievement.fromJson(Json j) => Achievement(
    id: jStrOr(j['id']),
    title: jStrOr(j['title']),
    activityId: jStrOr(j['activityId']),
    activityName: jStrOr(j['activityName']),
    level: ActivityLevel.parse(j['level']),
    date: jDay(j['date']),
    venue: jStr(j['venue']),
    result: jStr(j['result']),
    position: jIntN(j['position']),
    description: jStr(j['description']),
    certificate: j['certificate'] is Map ? Attachment.fromJson(jsonMap(j['certificate'])) : null,
    photos: jsonList(j['photos']).map(Attachment.fromJson).toList(growable: false),
    participants: jsonList(j['participants']).map(AchievementPerson.fromJson).toList(growable: false),
    participantCount: jInt(j['participantCount']),
    announced: jBool(j['announced']),
    mine: jBool(j['mine']),
  );
}

/// 1 -> "1st", 2 -> "2nd", 11 -> "11th".
String ordinal(int n) {
  final v = n % 100;
  if (v >= 11 && v <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

class ActivityCategory {
  const ActivityCategory({required this.id, required this.name});
  final String id;
  final String name;
  factory ActivityCategory.fromJson(Json j) => ActivityCategory(id: jStrOr(j['id']), name: jStrOr(j['name']));
}

/// `GET /activities/overview`.
class ActivitiesOverview {
  const ActivitiesOverview({
    this.schoolWide = false,
    this.total = 0,
    this.open = 0,
    this.running = 0,
    this.students = 0,
    this.pendingRequests = 0,
    this.waitlisted = 0,
    this.sessionsThisWeek = 0,
    this.achievementsThisYear = 0,
    this.fillPct,
    this.attendancePct,
  });
  final bool schoolWide;
  final int total;
  final int open;
  final int running;
  final int students;
  final int pendingRequests;
  final int waitlisted;
  final int sessionsThisWeek;
  final int achievementsThisYear;
  final double? fillPct;
  final double? attendancePct;

  factory ActivitiesOverview.fromJson(Json j) {
    final a = jsonMap(j['activities']);
    return ActivitiesOverview(
      schoolWide: j['scope'] == 'school',
      total: jInt(a['total']),
      open: jInt(a['open']),
      running: jInt(a['running']),
      students: jInt(j['students']),
      pendingRequests: jInt(j['pendingRequests']),
      waitlisted: jInt(j['waitlisted']),
      sessionsThisWeek: jInt(j['sessionsThisWeek']),
      achievementsThisYear: jInt(j['achievementsThisYear']),
      fillPct: jDoubleN(j['fillPct']),
      attendancePct: jDoubleN(j['attendancePct']),
    );
  }
}

/// The skipped students of a bulk add.
class AddResult {
  const AddResult({this.added = 0, this.skipped = const []});
  final int added;
  final List<({String? name, String reason})> skipped;
  factory AddResult.fromJson(Json j) => AddResult(added: jInt(j['added']), skipped: [for (final s in jsonList(j['skipped'])) (name: jStr(s['studentName']), reason: jStrOr(s['reason']))]);
}
