import 'complaint_models.dart';

/// What the person has filled in so far on the "raise" form, and the checks that decide whether it can be sent. Pure, so the rules
/// (the same ones the API applies: 3+ letters of title, 5+ of details, the file limit) are tested without a screen.
class ComplaintDraft {
  const ComplaintDraft({this.categoryId, this.subject = '', this.details = '', this.aboutStaff = false, this.aboutStaffId, this.attachmentCount = 0});
  final String? categoryId;
  final String subject;
  final String details;

  /// "A staff member" was chosen (as opposed to "the school in general"): then [aboutStaffId] is required.
  final bool aboutStaff;
  final String? aboutStaffId;
  final int attachmentCount;
}

class ComplaintDraftErrors {
  const ComplaintDraftErrors({this.category, this.subject, this.details, this.about, this.attachments});
  final String? category;
  final String? subject;
  final String? details;
  final String? about;
  final String? attachments;

  bool get any => category != null || subject != null || details != null || about != null || attachments != null;

  /// The first problem in reading order, for a banner or an announcement to screen readers.
  String? get first => category ?? subject ?? details ?? about ?? attachments;
}

ComplaintDraftErrors validateComplaintDraft(ComplaintDraft d, ComplaintLimits limits) {
  final subject = d.subject.trim();
  final details = d.details.trim();
  return ComplaintDraftErrors(
    category: d.categoryId == null || d.categoryId!.isEmpty ? 'Choose what it is about.' : null,
    subject: subject.length < 3
        ? 'Add a short title (at least 3 letters).'
        : subject.length > limits.subjectMax
        ? 'Keep the title under ${limits.subjectMax} letters.'
        : null,
    details: details.length < 5
        ? 'Tell us what happened.'
        : details.length > limits.detailsMax
        ? 'That is too long. Keep it under ${limits.detailsMax} letters.'
        : null,
    about: d.aboutStaff && (d.aboutStaffId == null || d.aboutStaffId!.isEmpty) ? 'Choose who it is about, or pick "The school in general".' : null,
    attachments: d.attachmentCount > limits.maxAttachments ? 'You can attach up to ${limits.maxAttachments} files.' : null,
  );
}
