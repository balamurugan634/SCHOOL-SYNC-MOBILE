import '../../data/models/me.dart';
import 'activity_models.dart';

/// What the signed-in person may do with activities (UI gating only: the API enforces every call).
///
/// Students hold `activities:enrol` and `view` at `own` (browse, join, leave, my activities, my achievements). Every staff role can browse
/// (`view`). Teachers hold `manage` at `assigned` (only the activities they are in charge of: participants, sessions, attendance,
/// achievements, and the requests of those). Management holds `edit` / `create` / `approve` at school scope (everything, the catalogue and
/// every request). Per activity, the card's `can` flags decide which buttons show.
class ActivitiesAccess {
  const ActivitiesAccess({this.canView = false, this.canEnrol = false, this.canManageAssigned = false, this.canEditSchool = false, this.canApproveSchool = false, this.canCreateSchool = false});

  final bool canView;
  final bool canEnrol;
  final bool canManageAssigned;
  final bool canEditSchool;
  final bool canApproveSchool;
  final bool canCreateSchool;

  static const none = ActivitiesAccess();

  bool get any => canView || canEnrol;

  /// A student's login: join, leave, my activities, my achievements.
  bool get isStudent => canEnrol;

  /// A teacher with activities in charge, or management: the roll call, participants, achievements.
  bool get canManageSome => canManageAssigned || canEditSchool;

  /// The requests queue (approve / reject).
  bool get canDecide => canApproveSchool || canManageAssigned;

  /// Management: sees drafts, every activity and every request.
  bool get isManagement => canEditSchool || canApproveSchool;

  static ActivitiesAccess of(Me? me) {
    if (me == null) return none;
    bool school(String k) => me.scopeOf(k) == PermissionScope.school;
    return ActivitiesAccess(
      canView: me.can('activities:view'),
      canEnrol: me.can('activities:enrol'),
      canManageAssigned: me.can('activities:manage'),
      canEditSchool: school('activities:edit'),
      canApproveSchool: school('activities:approve'),
      canCreateSchool: school('activities:create'),
    );
  }
}

/// The tabs of the activities screen, in the order a person gets them.
enum ActivitiesTab {
  mine('My activities'),
  inCharge('In my charge'),
  browse('All activities'),
  requests('Requests'),
  achievements('Achievements');

  const ActivitiesTab(this.label);
  final String label;

  static ActivitiesTab? parse(String? v) {
    for (final t in values) {
      if (t.name == v) return t;
    }
    return null;
  }

  /// A student's "browse" is the catalogue to join from.
  static List<ActivitiesTab> forAccess(ActivitiesAccess a) => [
    if (a.canEnrol) mine,
    if (a.canManageAssigned && !a.canEditSchool) inCharge,
    if (a.canView || a.canEnrol) browse,
    if (a.canDecide) requests,
    if (a.canEnrol) achievements,
  ];
}

/// What the join area of an activity shows, from the server's `my` flags. The server decides in the end.
enum JoinAction { join, requestToJoin, joinWaitlist, leave, withdraw, none }

class JoinView {
  const JoinView({required this.action, required this.title, this.detail, this.tone = JoinTone.neutral});
  final JoinAction action;

  /// "Joined", "Waiting for approval", "On the waiting list (number 2)", "Not open for sign-up".
  final String title;
  final String? detail;
  final JoinTone tone;

  bool get hasButton => action != JoinAction.none;

  String get buttonLabel => switch (action) {
    JoinAction.join => 'Join',
    JoinAction.requestToJoin => 'Ask to join',
    JoinAction.joinWaitlist => 'Join the waiting list',
    JoinAction.leave => 'Leave this activity',
    JoinAction.withdraw => 'Withdraw my request',
    JoinAction.none => '',
  };
}

enum JoinTone { neutral, success, warning, danger }

/// Why a student cannot join, in words a family understands.
String joinBlockText(String? reason) => switch (reason) {
  'NOT_OPEN' => 'This activity is not open for sign-up.',
  'NOT_ELIGIBLE' => 'This activity is not for your class.',
  'ALREADY_JOINED' => 'You are already in this activity.',
  'LIMIT_REACHED' => 'You are in as many activities as the school allows this year.',
  'NOT_A_STUDENT' => 'Only a student login can join.',
  'STUDENT_INACTIVE' => 'This student is no longer at the school.',
  _ => 'You cannot join this activity right now.',
};

/// The student's view of one activity: where they stand and the one thing they can do next.
JoinView joinView(ActivityCard a) {
  final my = a.my;
  if (my == null) return const JoinView(action: JoinAction.none, title: '');
  switch (my.status) {
    case ParticipantStatus.active:
      return JoinView(
        action: my.canLeave ? JoinAction.leave : JoinAction.none,
        title: 'You have joined',
        detail: my.canLeave ? null : 'Ask the teacher in charge if you need to leave.',
        tone: JoinTone.success,
      );
    case ParticipantStatus.pending:
      return JoinView(action: my.canLeave ? JoinAction.withdraw : JoinAction.none, title: 'Waiting for approval', detail: 'The teacher in charge or the school will decide.', tone: JoinTone.warning);
    case ParticipantStatus.waitlisted:
      final n = my.waitlistPosition;
      return JoinView(
        action: my.canLeave ? JoinAction.withdraw : JoinAction.none,
        title: n == null ? 'On the waiting list' : 'On the waiting list, number $n',
        detail: 'You move up when a place opens.',
        tone: JoinTone.warning,
      );
    case ParticipantStatus.rejected:
    case ParticipantStatus.left:
    case ParticipantStatus.removed:
    case null:
      break;
  }
  final past = my.status;
  final note = switch (past) {
    ParticipantStatus.rejected => 'Your last request was not accepted.',
    ParticipantStatus.removed => 'You were removed from this activity. You can ask to join again.',
    ParticipantStatus.left => 'You left this activity.',
    _ => null,
  };
  if (!my.canJoin) return JoinView(action: JoinAction.none, title: joinBlockText(my.reason), detail: note, tone: JoinTone.neutral);
  if (my.needsApproval) return JoinView(action: JoinAction.requestToJoin, title: 'Needs approval', detail: note ?? 'The teacher in charge or the school will decide.');
  if (a.full) return JoinView(action: JoinAction.joinWaitlist, title: 'Full', detail: note ?? 'You will join the waiting list and move up when a place opens.', tone: JoinTone.warning);
  return JoinView(action: JoinAction.join, title: a.spotsLeft == null ? 'Open for sign-up' : '${a.spotsLeft} place${a.spotsLeft == 1 ? '' : 's'} left', detail: note);
}

/// The chip text on a catalogue card for a student: their status, else the places left.
String cardStatusText(ActivityCard a) {
  final my = a.my;
  if (my?.status == ParticipantStatus.active) return 'Joined';
  if (my?.status == ParticipantStatus.pending) return 'Waiting for approval';
  if (my?.status == ParticipantStatus.waitlisted) return my?.waitlistPosition == null ? 'Waiting list' : 'Waiting list: ${my!.waitlistPosition}';
  if (a.status == ActivityStatus.draft) return 'Draft';
  if (a.status == ActivityStatus.closed) return 'Closed';
  if (a.status == ActivityStatus.running && !(my?.canJoin ?? false)) return 'Running';
  if (a.full) return 'Full';
  if (a.spotsLeft != null) return '${a.spotsLeft} left';
  return a.status.label;
}

// ── the roll call ──────────────────────────────────────────────────────────────────────────────────

/// The status a row shows: the person's change, else the saved mark, else "present" (the default of a roll call).
Attendance effectiveMark(RosterRow row, Map<String, Attendance> changes) => changes[row.studentId] ?? row.status ?? Attendance.present;

/// The roll call to send. Only the marks that need saying: everyone absent, and anyone who already had a saved mark (so a student changed
/// back to present is saved as present). With `fillRest` the server marks everybody else present, so a class that is all present sends
/// nothing but `fillRest`.
Map<String, Object?> attendanceBody(List<RosterRow> rows, Map<String, Attendance> changes) {
  final records = <Map<String, String>>[];
  for (final r in rows) {
    final m = effectiveMark(r, changes);
    if (m == Attendance.absent || r.status != null) records.add({'studentId': r.studentId, 'status': m.code});
  }
  return {'records': records, 'fillRest': true};
}

({int present, int absent}) rollCounts(List<RosterRow> rows, Map<String, Attendance> changes) {
  var absent = 0;
  for (final r in rows) {
    if (effectiveMark(r, changes) == Attendance.absent) absent++;
  }
  return (present: rows.length - absent, absent: absent);
}

/// Has anything changed since the sheet was loaded? A roll call that was never saved always counts as unsaved.
bool rollHasChanges(Roster roster, Map<String, Attendance> changes) {
  if (!roster.session.attendanceTaken) return true;
  for (final e in changes.entries) {
    final row = roster.students.where((r) => r.studentId == e.key).firstOrNull;
    if (row != null && (row.status ?? Attendance.present) != e.value) return true;
  }
  return false;
}

/// Attendance cannot be taken before the day of the session (the server answers 422 SESSION_IN_FUTURE).
bool canTakeAttendance(SessionBrief s, DateTime today) {
  if (s.cancelled || s.date == null) return false;
  final d = DateTime(s.date!.year, s.date!.month, s.date!.day);
  return !d.isAfter(DateTime(today.year, today.month, today.day));
}

/// `75` -> "75%"; null -> "-".
String pctText(double? v) => v == null ? '-' : '${v.round()}%';

// ── forms ──────────────────────────────────────────────────────────────────────────────────────────

/// A new session needs a date; the rest is optional. Returns the first problem or null.
String? validateSession({required DateTime? date, String? start, String? end}) {
  if (date == null) return 'Pick the date of the session.';
  if (start != null && end != null && start.compareTo(end) >= 0) return 'The session must end after it starts.';
  return null;
}

/// An achievement needs a title, a date and at least one member.
String? validateAchievement({required String title, required DateTime? date, required int participants, String position = ''}) {
  if (title.trim().length < 2) return 'Give the achievement a title.';
  if (date == null) return 'Pick the date.';
  if (participants < 1) return 'Choose at least one student.';
  if (position.trim().isNotEmpty) {
    final n = int.tryParse(position.trim());
    if (n == null || n < 1 || n > 999) return 'The position is a number like 1, 2 or 3.';
  }
  return null;
}

/// "HH:MM" from a time of day.
String hhmm(int hour, int minute) => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
