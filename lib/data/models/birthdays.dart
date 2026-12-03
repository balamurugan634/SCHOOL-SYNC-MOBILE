import '../json.dart';

/// One birthday in `GET /birthdays` (staff accounts only). Month and day only: the year of birth is never sent.
class Birthday {
  const Birthday({required this.id, required this.kind, required this.name, required this.date, this.month = 0, this.day = 0, this.isToday = false, this.label, this.sectionId});
  final String id;

  /// student | staff
  final String kind;
  final String name;
  final DateTime date;
  final int month;
  final int day;
  final bool isToday;

  /// "Grade 6 A" for a student, the designation for staff.
  final String? label;
  final String? sectionId;

  bool get isStudent => kind == 'student';

  factory Birthday.fromJson(Json j) {
    final d = jDay(j['date']);
    final month = jInt(j['month']);
    final day = jInt(j['day']);
    return Birthday(
      id: jStrOr(j['id']),
      kind: jStrOr(j['kind'], 'student'),
      name: jStrOr(j['name']),
      date: d ?? (month > 0 && day > 0 ? DateTime(DateTime.now().year, month, day) : DateTime.now()),
      month: d?.month ?? month,
      day: d?.day ?? day,
      isToday: jBool(j['isToday']),
      label: jStr(j['label']),
      sectionId: jStr(j['sectionId']),
    );
  }
}

class BirthdaysResponse {
  const BirthdaysResponse({this.from, this.to, this.enabled = false, this.items = const []});
  final DateTime? from;
  final DateTime? to;

  /// False when the school switched birthdays (or their display) off.
  final bool enabled;
  final List<Birthday> items;

  factory BirthdaysResponse.fromJson(Object? v) {
    final j = jsonMap(v);
    return BirthdaysResponse(
      from: jDay(j['from']),
      to: jDay(j['to']),
      enabled: jBool(j['enabled']),
      items: [for (final b in jsonList(j['data'])) Birthday.fromJson(b)].where((b) => b.name.isNotEmpty).toList(growable: false),
    );
  }
}
