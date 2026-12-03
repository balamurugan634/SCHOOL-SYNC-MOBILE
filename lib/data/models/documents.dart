import '../json.dart';

/// Issued documents and requests (`docs/FEATURE-DOCUMENTS.md`, sections 3.1 and 3.2). Tolerant of missing fields.

const _fallbackLabels = {
  'bonafide': 'Bonafide certificate',
  'transfer_certificate': 'Transfer certificate',
  'character': 'Character certificate',
  'study_conduct': 'Study and conduct certificate',
  'fee_paid': 'Fee paid certificate',
  'report_card': 'Report card',
};

/// The label for a document type code, used when the server did not send one.
String documentTypeLabel(String docType, [String? label]) {
  final l = label?.trim();
  if (l != null && l.isNotEmpty) return l;
  return _fallbackLabels[docType] ?? (docType.isEmpty ? 'Document' : docType.replaceAll('_', ' '));
}

class IssuedDocument {
  const IssuedDocument({
    required this.id,
    this.serial = '',
    this.docType = '',
    this.docTypeLabel = 'Document',
    this.studentId = '',
    this.studentName = '',
    this.admissionNo = '',
    this.classLabel,
    this.academicYear,
    this.issuedAt,
    this.issuedOn,
    this.validUntil,
    this.status = 'issued',
    this.revokedAt,
    this.purpose,
    this.isDuplicate = false,
    this.copyOfSerial,
    this.sizeBytes,
    this.verifyUrl,
    this.verifyCode,
  });

  final String id;
  final String serial;
  final String docType;
  final String docTypeLabel;
  final String studentId;
  final String studentName;
  final String admissionNo;
  final String? classLabel;
  final String? academicYear;
  final DateTime? issuedAt;

  /// The date printed on the document (school-local day).
  final DateTime? issuedOn;
  final DateTime? validUntil;

  /// issued | revoked
  final String status;
  final DateTime? revokedAt;
  final String? purpose;
  final bool isDuplicate;
  final String? copyOfSerial;
  final int? sizeBytes;

  /// The public verification page (`https://<school>/verify/<code>`).
  final String? verifyUrl;

  /// The same code grouped for reading aloud (`K7M2-Q9XW-4P8T-B3NA`).
  final String? verifyCode;

  bool get revoked => status == 'revoked';
  DateTime? get date => issuedOn ?? issuedAt;

  factory IssuedDocument.fromJson(Json j) {
    final type = jStrOr(j['docType']);
    return IssuedDocument(
      id: jStrOr(j['id']),
      serial: jStrOr(j['serial']),
      docType: type,
      docTypeLabel: documentTypeLabel(type, jStr(j['docTypeLabel'])),
      studentId: jStrOr(j['studentId']),
      studentName: jStrOr(j['studentName']),
      admissionNo: jStrOr(j['admissionNo']),
      classLabel: jStr(j['classLabel']),
      academicYear: jStr(j['academicYear']),
      issuedAt: jDate(j['issuedAt']),
      issuedOn: jDay(j['issuedOn']),
      validUntil: jDay(j['validUntil']),
      status: jStrOr(j['status'], 'issued'),
      revokedAt: jDate(j['revokedAt']),
      purpose: _text(j['purpose']),
      isDuplicate: jBool(j['isDuplicate']),
      copyOfSerial: jStr(j['copyOfSerial']),
      sizeBytes: jIntN(j['sizeBytes']),
      verifyUrl: _text(j['verifyUrl']),
      verifyCode: _text(j['verifyCode']),
    );
  }
}

String? _text(Object? v) {
  final s = jStr(v)?.trim();
  return s == null || s.isEmpty ? null : s;
}

/// pending | approved | rejected | issued
class DocumentRequest {
  const DocumentRequest({
    required this.id,
    this.studentId = '',
    this.studentName = '',
    this.classLabel,
    this.docType = '',
    this.docTypeLabel = 'Document',
    this.purpose = '',
    this.note,
    this.status = 'pending',
    this.requestedByName,
    this.requestedAt,
    this.decidedAt,
    this.decisionNote,
    this.issuedDocumentId,
    this.issuedSerial,
  });

  final String id;
  final String studentId;
  final String studentName;
  final String? classLabel;
  final String docType;
  final String docTypeLabel;
  final String purpose;
  final String? note;
  final String status;
  final String? requestedByName;
  final DateTime? requestedAt;
  final DateTime? decidedAt;
  final String? decisionNote;
  final String? issuedDocumentId;
  final String? issuedSerial;

  bool get pending => status == 'pending';
  bool get issued => status == 'issued' && issuedDocumentId != null;

  factory DocumentRequest.fromJson(Json j) {
    final type = jStrOr(j['docType']);
    return DocumentRequest(
      id: jStrOr(j['id']),
      studentId: jStrOr(j['studentId']),
      studentName: jStrOr(j['studentName']),
      classLabel: jStr(j['classLabel']),
      docType: type,
      docTypeLabel: documentTypeLabel(type, jStr(j['docTypeLabel'])),
      purpose: jStrOr(j['purpose']),
      note: _text(j['note']),
      status: jStrOr(j['status'], 'pending'),
      requestedByName: jStr(j['requestedByName']),
      requestedAt: jDate(j['requestedAt']),
      decidedAt: jDate(j['decidedAt']),
      decisionNote: _text(j['decisionNote']),
      issuedDocumentId: _text(j['issuedDocumentId']),
      issuedSerial: _text(j['issuedSerial']),
    );
  }
}

/// One entry of `GET /documents/types`. Families may only request types where [requestable] is true.
class DocumentTypeInfo {
  const DocumentTypeInfo({required this.docType, required this.label, this.requestable = true});
  final String docType;
  final String label;
  final bool requestable;

  factory DocumentTypeInfo.fromJson(Json j) {
    final type = jStrOr(j['docType']);
    return DocumentTypeInfo(docType: type, label: documentTypeLabel(type, jStr(j['label'])), requestable: jBool(j['requestable'], true));
  }
}

/// The six types, used when the catalogue cannot be loaded.
const fallbackDocumentTypes = [
  DocumentTypeInfo(docType: 'bonafide', label: 'Bonafide certificate'),
  DocumentTypeInfo(docType: 'transfer_certificate', label: 'Transfer certificate'),
  DocumentTypeInfo(docType: 'character', label: 'Character certificate'),
  DocumentTypeInfo(docType: 'study_conduct', label: 'Study and conduct certificate'),
  DocumentTypeInfo(docType: 'fee_paid', label: 'Fee paid certificate'),
];
