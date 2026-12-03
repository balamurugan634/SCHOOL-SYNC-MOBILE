import '../json.dart';

class StudyMaterial {
  const StudyMaterial({
    required this.id,
    required this.title,
    required this.subjectName,
    this.description,
    this.fileId,
    this.url,
    this.createdByName,
    this.createdAt,
    this.audience,
    this.sharedWithMe = false,
    this.recipientCount = 0,
    this.gradeName,
    this.sectionName,
  });
  final String id;
  final String title;
  final String subjectName;
  final String? description;
  final String? fileId;
  final String? url;
  final String? createdByName;
  final DateTime? createdAt;

  /// `grade` | `section` | `students`; null for a server that predates targeted sharing.
  final String? audience;

  /// Shared with this student by name (not just with the class). Learners only.
  final bool sharedWithMe;

  /// Staff only: how many students a `students` material went to.
  final int recipientCount;
  final String? gradeName;
  final String? sectionName;

  bool get forSelectedStudents => audience == 'students';

  /// Who it is for, in words: "Shared with you", "Class Grade 6 A", "Whole grade: Grade 6".
  String? audienceLabel({String? firstName}) {
    if (sharedWithMe || forSelectedStudents) return firstName == null ? 'Shared with you' : 'Shared with $firstName';
    return switch (audience) {
      'section' => sectionName == null ? 'Whole class' : 'Class ${[gradeName, sectionName].whereType<String>().join(' ')}',
      'grade' => gradeName == null ? 'Whole grade' : 'Whole grade: $gradeName',
      _ => null,
    };
  }

  factory StudyMaterial.fromJson(Json j) => StudyMaterial(
    id: jStrOr(j['id']),
    title: jStrOr(j['title']),
    subjectName: jStrOr(j['subjectName']),
    description: jStr(j['description']),
    fileId: jStr(j['fileId']),
    url: jStr(j['url']),
    createdByName: jStr(j['createdByName']),
    createdAt: jDate(j['createdAt']),
    audience: jStr(j['audience']),
    sharedWithMe: jBool(j['sharedWithMe']),
    recipientCount: jInt(j['recipientCount']),
    gradeName: jStr(j['gradeName']),
    sectionName: jStr(j['sectionName']),
  );
}

class SyllabusTopic {
  const SyllabusTopic({required this.id, required this.title, required this.subjectName, required this.ordinal, this.termName, this.status = 'not_started', this.plannedHours});
  final String id;
  final String title;
  final String subjectName;
  final int ordinal;
  final String? termName;

  /// not_started | in_progress | completed
  final String status;
  final int? plannedHours;

  factory SyllabusTopic.fromJson(Json j) => SyllabusTopic(
    id: jStrOr(j['id']),
    title: jStrOr(j['title']),
    subjectName: jStrOr(j['subjectName']),
    ordinal: jInt(j['ordinal']),
    termName: jStr(j['termName']),
    status: jStrOr(jsonMap(j['progress'])['status'], 'not_started'),
    plannedHours: jIntN(j['plannedHours']),
  );
}
