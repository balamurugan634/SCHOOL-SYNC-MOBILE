import '../json.dart';
import 'online_meeting.dart';

class EventChildResponse {
  const EventChildResponse({required this.studentId, required this.studentName, this.response, this.note, this.respondedAt});
  final String studentId;
  final String studentName;

  /// going | not_going | consent_given | consent_denied | null
  final String? response;
  final String? note;
  final DateTime? respondedAt;

  factory EventChildResponse.fromJson(Json j) =>
      EventChildResponse(studentId: jStrOr(j['studentId']), studentName: jStrOr(j['studentName']), response: jStr(j['response']), note: jStr(j['note']), respondedAt: jDate(j['respondedAt']));
}

class SchoolEvent {
  const SchoolEvent({
    required this.id,
    required this.title,
    required this.kind,
    required this.status,
    required this.startDate,
    required this.endDate,
    required this.allDay,
    required this.registrationRequired,
    required this.consentRequired,
    required this.responseOpen,
    this.description,
    this.startTime,
    this.endTime,
    this.followsWeekday,
    this.location,
    this.consentText,
    this.registrationDeadline,
    this.children = const [],
    this.onlineMeeting,
  });

  final String id;
  final String title;
  final String? description;

  /// holiday | working_day | event | exam | ptm | sports | other (anything else shows as "Other")
  final String kind;

  /// draft | published | cancelled
  final String status;
  final DateTime startDate;
  final DateTime endDate;
  final String? startTime;
  final String? endTime;
  final bool allDay;

  /// Kind `working_day`: the ISO weekday (1 = Monday ... 7 = Sunday) whose timetable that day follows; null = no lessons.
  final int? followsWeekday;
  final String? location;
  final bool registrationRequired;
  final bool consentRequired;
  final String? consentText;
  final DateTime? registrationDeadline;
  final bool responseOpen;
  final List<EventChildResponse> children;

  /// The video call for this event; `null` when there is none (or the server is older than this field).
  final OnlineMeeting? onlineMeeting;

  bool get cancelled => status == 'cancelled';
  bool get needsResponse => (registrationRequired || consentRequired) && responseOpen && children.any((c) => c.response == null);

  /// What a working day runs on: "Follows Monday's timetable" or "No lessons". Null for every other kind (and for a weekday this app does not know).
  String? get lessonsLabel {
    if (kind != 'working_day') return null;
    final d = followsWeekday;
    if (d == null) return 'No lessons';
    if (d < 1 || d > 7) return null;
    return "Follows ${const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][d - 1]}'s timetable";
  }

  String get kindLabel => switch (kind) {
    'holiday' => 'Holiday',
    'working_day' => 'Working day',
    'event' => 'Event',
    'exam' => 'Exam',
    'ptm' => 'Meeting day',
    'sports' => 'Sports',
    _ => 'Other',
  };

  factory SchoolEvent.fromJson(Json j) {
    final start = jDay(j['startDate']) ?? DateTime.now();
    return SchoolEvent(
      id: jStrOr(j['id']),
      title: jStrOr(j['title']),
      description: jStr(j['description']),
      kind: jStrOr(j['kind'], 'other'),
      status: jStrOr(j['status'], 'published'),
      startDate: start,
      endDate: jDay(j['endDate']) ?? start,
      startTime: jStr(j['startTime']),
      endTime: jStr(j['endTime']),
      allDay: jBool(j['allDay']),
      followsWeekday: jIntN(j['followsWeekday']),
      location: jStr(j['location']),
      registrationRequired: jBool(j['registrationRequired']),
      consentRequired: jBool(j['consentRequired']),
      consentText: jStr(j['consentText']),
      registrationDeadline: jDate(j['registrationDeadline']),
      responseOpen: jBool(j['responseOpen']),
      children: jsonList(j['children']).map(EventChildResponse.fromJson).toList(growable: false),
      onlineMeeting: OnlineMeeting.tryParse(j['onlineMeeting']),
    );
  }
}
