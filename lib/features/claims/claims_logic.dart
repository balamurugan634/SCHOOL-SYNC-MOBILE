import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../core/util/format.dart';
import '../../data/models/claims.dart';
import '../workspace/error_copy.dart';

/// The rules of the claim screens, kept free of widgets so they can be tested on their own.

// ── money ────────────────────────────────────────────────────────────────────────────────────────

/// The most one amount may be (minor units), as the server allows.
const maxClaimMinor = 100000000000;

/// What a person types in an amount field ("1250", "1,250.50", "₹ 80") as minor units, or null when it is not a positive amount with at
/// most two decimals.
int? parseAmountMinor(String raw) {
  final s = raw.replaceAll(RegExp(r'[\s,₹]'), '');
  final m = RegExp(r'^(\d{1,12})(?:\.(\d{0,2}))?$').firstMatch(s);
  if (m == null) return null;
  final whole = int.parse(m.group(1)!);
  final frac = (m.group(2) ?? '').padRight(2, '0');
  final minor = whole * 100 + int.parse(frac.isEmpty ? '0' : frac);
  return minor < 1 || minor > maxClaimMinor ? null : minor;
}

/// The reverse, for an amount field: `125050` -> `1250.50`, `125000` -> `1250`.
String amountFieldText(int minor) {
  final whole = minor ~/ 100, cents = minor % 100;
  return cents == 0 ? '$whole' : '$whole.${cents.toString().padLeft(2, '0')}';
}

/// `2026-03` -> `March 2026`.
String monthLabel(String? yyyyMm) {
  final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(yyyyMm ?? '');
  if (m == null) return yyyyMm ?? '';
  return DateFormat('MMMM y').format(DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!)));
}

String monthKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

/// The payroll months offered when a claim is added to a salary: last month to three months ahead.
List<String> payMonthChoices(DateTime now) => [for (var i = -1; i <= 3; i++) monthKey(DateTime(now.year, now.month + i))];

// ── status ───────────────────────────────────────────────────────────────────────────────────────

/// What the status chip of [c] says: a claim added to a salary month reads "On salary" until that payroll is paid.
String claimStatusLabel(ClaimSummary c) => switch (c.status) {
  ClaimStatus.approved when c.onSalary => 'On salary',
  ClaimStatus.submitted => 'Waiting',
  _ => c.status.label,
};

StatusTone claimStatusTone(ClaimSummary c) => switch (c.status) {
  ClaimStatus.draft => StatusTone.neutral,
  ClaimStatus.submitted => StatusTone.warning,
  ClaimStatus.returned => StatusTone.warning,
  ClaimStatus.rejected => StatusTone.danger,
  ClaimStatus.approved => c.onSalary ? StatusTone.info : StatusTone.success,
  ClaimStatus.paid => StatusTone.brand,
};

IconData claimStatusIcon(ClaimSummary c) => switch (c.status) {
  ClaimStatus.draft => Icons.edit_outlined,
  ClaimStatus.submitted => Icons.hourglass_empty_rounded,
  ClaimStatus.returned => Icons.undo_rounded,
  ClaimStatus.rejected => Icons.close_rounded,
  ClaimStatus.approved => c.onSalary ? Icons.event_available_outlined : Icons.check_rounded,
  ClaimStatus.paid => Icons.payments_outlined,
};

/// The word and icon of a timeline entry (`ClaimEvent.kind`).
(String, IconData) claimEventStyle(String kind) => switch (kind) {
  'created' => ('Created', Icons.add_circle_outline_rounded),
  'edited' => ('Edited', Icons.edit_outlined),
  'submitted' => ('Sent for approval', Icons.send_outlined),
  'withdrawn' => ('Taken back', Icons.undo_rounded),
  'approved' => ('Approved', Icons.check_circle_outline_rounded),
  'rejected' => ('Rejected', Icons.cancel_outlined),
  'returned' => ('Sent back for changes', Icons.reply_rounded),
  'scheduled' => ('Added to salary', Icons.event_available_outlined),
  'unscheduled' => ('Taken off salary', Icons.event_busy_outlined),
  'paid' => ('Paid', Icons.payments_outlined),
  _ => (kind.isEmpty ? 'Update' : '${kind[0].toUpperCase()}${kind.substring(1)}', Icons.circle_outlined),
};

/// One line about the payment of a decided claim ("Paid on 12 Mar 2026 by bank transfer", "Added to March 2026 salary"), or null.
String? claimPaymentLine(ClaimSummary c, {String? reference}) {
  if (c.status == ClaimStatus.paid) {
    final how = c.payMode == null ? '' : (c.payMode == ClaimPayMode.withSalary ? ' with salary' : ' by ${c.payMode!.label.toLowerCase()}');
    final on = c.paidOn == null ? '' : ' on ${fmtFull(c.paidOn!)}';
    final ref = reference == null || reference.isEmpty ? '' : '. Reference $reference';
    return 'Paid$on$how$ref';
  }
  if (c.onSalary) return 'Added to the ${monthLabel(c.salaryMonth)} salary. It is paid when that payroll is paid.';
  return null;
}

// ── what the buttons are ─────────────────────────────────────────────────────────────────────────

/// Everything a person may do to a claim (`ClaimDetail.can`).
enum ClaimAction { submit, edit, withdraw, delete, approve, returnClaim, reject, pay, unschedule }

String claimActionLabel(ClaimAction a) => switch (a) {
  ClaimAction.submit => 'Send for approval',
  ClaimAction.edit => 'Edit',
  ClaimAction.withdraw => 'Take back',
  ClaimAction.delete => 'Delete draft',
  ClaimAction.approve => 'Approve',
  ClaimAction.returnClaim => 'Send back',
  ClaimAction.reject => 'Reject',
  ClaimAction.pay => 'Pay',
  ClaimAction.unschedule => 'Take off salary',
};

IconData claimActionIcon(ClaimAction a) => switch (a) {
  ClaimAction.submit => Icons.send_rounded,
  ClaimAction.edit => Icons.edit_outlined,
  ClaimAction.withdraw => Icons.undo_rounded,
  ClaimAction.delete => Icons.delete_outline_rounded,
  ClaimAction.approve => Icons.check_rounded,
  ClaimAction.returnClaim => Icons.reply_rounded,
  ClaimAction.reject => Icons.close_rounded,
  ClaimAction.pay => Icons.payments_outlined,
  ClaimAction.unschedule => Icons.event_busy_outlined,
};

/// The buttons of a claim screen, decided only by `can`: one primary button and the rest as secondary ones, in the order they are shown.
class ClaimActionBar {
  const ClaimActionBar({this.primary, this.secondary = const []});
  final ClaimAction? primary;
  final List<ClaimAction> secondary;

  bool get isEmpty => primary == null && secondary.isEmpty;
  List<ClaimAction> get all => [?primary, ...secondary];

  factory ClaimActionBar.from(ClaimCan can) {
    final primary = can.approve
        ? ClaimAction.approve
        : can.pay
        ? ClaimAction.pay
        : can.submit
        ? ClaimAction.submit
        : can.edit
        ? ClaimAction.edit
        : null;
    final secondary = <ClaimAction>[
      if (can.edit && primary != ClaimAction.edit) ClaimAction.edit,
      if (can.returnClaim) ClaimAction.returnClaim,
      if (can.reject) ClaimAction.reject,
      if (can.withdraw) ClaimAction.withdraw,
      if (can.unschedule) ClaimAction.unschedule,
      if (can.delete) ClaimAction.delete,
    ];
    return ClaimActionBar(primary: primary, secondary: secondary);
  }
}

// ── the new-claim form ───────────────────────────────────────────────────────────────────────────

/// A receipt on a line of the form: uploaded already ([fileId] is what is sent), with the local file kept for a thumbnail when it was
/// just picked.
class ReceiptDraft {
  const ReceiptDraft({required this.fileId, required this.name, this.mimeType = '', this.sizeBytes = 0, this.localPath});
  final String fileId;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final String? localPath;

  bool get isImage => mimeType.startsWith('image/') || RegExp(r'\.(jpe?g|png|webp|gif|heic)$', caseSensitive: false).hasMatch(name);
  bool get isPdf => mimeType == 'application/pdf' || name.toLowerCase().endsWith('.pdf');

  ClaimReceipt toReceipt() => ClaimReceipt(fileId: fileId, name: name, mimeType: mimeType, sizeBytes: sizeBytes);

  factory ReceiptDraft.fromReceipt(ClaimReceipt r) => ReceiptDraft(fileId: r.fileId, name: r.name, mimeType: r.mimeType, sizeBytes: r.sizeBytes);
}

/// One expense line as typed (everything is text until it is validated).
class LineDraft {
  const LineDraft({this.date, this.categoryId, this.description = '', this.amount = '', this.vendor = '', this.billNo = '', this.receipts = const []});
  final DateTime? date;
  final String? categoryId;
  final String description;
  final String amount;
  final String vendor;
  final String billNo;
  final List<ReceiptDraft> receipts;

  LineDraft copyWith({DateTime? date, String? categoryId, String? description, String? amount, String? vendor, String? billNo, List<ReceiptDraft>? receipts}) => LineDraft(
    date: date ?? this.date,
    categoryId: categoryId ?? this.categoryId,
    description: description ?? this.description,
    amount: amount ?? this.amount,
    vendor: vendor ?? this.vendor,
    billNo: billNo ?? this.billNo,
    receipts: receipts ?? this.receipts,
  );

  int? get amountMinor => parseAmountMinor(amount);

  factory LineDraft.fromLine(ClaimLine l) => LineDraft(
    date: l.date,
    categoryId: l.categoryId,
    description: l.description,
    amount: amountFieldText(l.amountMinor),
    vendor: l.vendor ?? '',
    billNo: l.billNo ?? '',
    receipts: [for (final r in l.receipts) ReceiptDraft.fromReceipt(r)],
  );
}

class ClaimDraft {
  const ClaimDraft({this.title = '', this.claimDate, this.event = '', this.lines = const []});
  final String title;
  final DateTime? claimDate;
  final String event;
  final List<LineDraft> lines;

  ClaimDraft copyWith({String? title, DateTime? claimDate, String? event, List<LineDraft>? lines}) => ClaimDraft(title: title ?? this.title, claimDate: claimDate ?? this.claimDate, event: event ?? this.event, lines: lines ?? this.lines);

  /// The sum of the lines whose amount is valid so far.
  int get totalMinor => lines.fold(0, (a, l) => a + (l.amountMinor ?? 0));

  factory ClaimDraft.fromDetail(ClaimDetail d) => ClaimDraft(title: d.title, claimDate: d.claimDate, event: d.event ?? '', lines: [for (final l in d.lines) LineDraft.fromLine(l)]);
}

/// The problems of a form, by field: [fields] for the claim itself (`title`, `claimDate`, `event`, `lines`), [lines] by line index (`date`,
/// `category`, `description`, `amount`, `vendor`, `billNo`, `receipts`).
class ClaimErrors {
  const ClaimErrors({this.fields = const {}, this.lines = const {}});
  final Map<String, String> fields;
  final Map<int, Map<String, String>> lines;

  bool get isEmpty => fields.isEmpty && lines.isEmpty;
  int get count => fields.length + lines.values.fold(0, (a, m) => a + m.length);
  int? get firstLine => lines.isEmpty ? null : (lines.keys.toList()..sort()).first;
}

/// Checks a claim before it is saved or sent. A DRAFT must be complete enough for the server to keep it (title, at least one line with a
/// category, description and amount); SENDING also needs a receipt where the category asks for one, dates within the school's limit, and
/// (only when the school makes limits a hard stop) lines within each category's limit.
ClaimErrors validateClaim(ClaimDraft d, {required List<ClaimCategory> categories, required ClaimsSettings settings, required bool submit, DateTime? today, String currency = 'INR'}) {
  final now = today ?? appNow();
  final day = DateTime(now.year, now.month, now.day);
  final fields = <String, String>{};
  final lines = <int, Map<String, String>>{};
  final byId = {for (final c in categories) c.id: c};

  final title = d.title.trim();
  if (title.length < 3) fields['title'] = 'Give the claim a short title, at least 3 letters (for example "Science fair travel").';
  if (title.length > 120) fields['title'] = 'Keep the title under 120 characters.';
  final cd = d.claimDate;
  if (cd != null && DateTime(cd.year, cd.month, cd.day).isAfter(day)) fields['claimDate'] = 'The claim date cannot be in the future.';
  if (d.event.trim().length > 200) fields['event'] = 'Keep this under 200 characters.';
  if (d.lines.isEmpty) fields['lines'] = 'Add at least one expense.';
  if (d.lines.length > 40) fields['lines'] = 'A claim can have at most 40 lines. Split it into two claims.';

  final oldest = day.subtract(Duration(days: settings.maxClaimAgeDays));
  for (final (i, l) in d.lines.indexed) {
    final e = <String, String>{};
    final date = l.date;
    if (date == null) {
      e['date'] = 'Pick the date of the expense.';
    } else {
      final dd = DateTime(date.year, date.month, date.day);
      if (dd.isAfter(day)) {
        e['date'] = 'The date cannot be in the future.';
      } else if (submit && dd.isBefore(oldest)) {
        e['date'] = 'Too old. Claims must be raised within ${settings.maxClaimAgeDays} days of the expense.';
      }
    }
    final cat = l.categoryId == null ? null : byId[l.categoryId];
    if (l.categoryId == null) {
      e['category'] = 'Choose a category.';
    } else if (cat != null && !cat.isActive) {
      e['category'] = '"${cat.name}" is no longer used. Pick another.';
    }
    final desc = l.description.trim();
    if (desc.length < 2) e['description'] = 'Say what it was for.';
    if (desc.length > 300) e['description'] = 'Keep this under 300 characters.';
    if (l.amount.trim().isEmpty) {
      e['amount'] = 'Enter the amount.';
    } else if (l.amountMinor == null) {
      e['amount'] = 'Enter an amount like 450 or 1250.50.';
    }
    if (l.vendor.trim().length > 120) e['vendor'] = 'Keep this under 120 characters.';
    if (l.billNo.trim().length > 60) e['billNo'] = 'Keep this under 60 characters.';
    if (l.receipts.length > 5) e['receipts'] = 'At most 5 receipts per line.';
    if (submit && cat != null && cat.requiresReceipt && l.receipts.isEmpty) e['receipts'] = '${cat.name} needs a receipt. Add a photo or PDF of the bill.';
    if (e.isNotEmpty) lines[i] = e;
  }

  if (submit && settings.enforceLimits) {
    for (final entry in limitOverruns(d, categories).entries) {
      final c = byId[entry.key]!;
      final first = d.lines.indexWhere((l) => l.categoryId == c.id);
      if (first >= 0) (lines[first] ??= {})['amount'] = '${c.name} is limited to ${formatMinor(c.limitMinor!, currency: currency)} per claim; this claim has ${formatMinor(entry.value, currency: currency)}. Reduce it or split the claim.';
    }
  }
  return ClaimErrors(fields: fields, lines: lines);
}

/// Categories whose lines add up to more than the category's limit: category id -> the sum claimed.
Map<String, int> limitOverruns(ClaimDraft d, List<ClaimCategory> categories) {
  final sums = <String, int>{};
  for (final l in d.lines) {
    final id = l.categoryId, a = l.amountMinor;
    if (id != null && a != null) sums[id] = (sums[id] ?? 0) + a;
  }
  final out = <String, int>{};
  for (final c in categories) {
    final limit = c.limitMinor, sum = sums[c.id];
    if (limit != null && sum != null && sum > limit) out[c.id] = sum;
  }
  return out;
}

/// The wire form of a VALID draft (call [validateClaim] first).
ClaimInput buildClaimInput(ClaimDraft d, {required bool submit}) => ClaimInput(
  title: d.title,
  claimDate: d.claimDate,
  event: d.event,
  submit: submit,
  lines: [
    for (final l in d.lines)
      ClaimLineInput(date: l.date!, categoryId: l.categoryId!, description: l.description, amountMinor: l.amountMinor!, vendor: l.vendor, billNo: l.billNo, receiptFileIds: [for (final r in l.receipts) r.fileId]),
  ],
);

// ── approving ────────────────────────────────────────────────────────────────────────────────────

/// One line of the approval sheet as typed.
class ApprovalLineDraft {
  const ApprovalLineDraft({required this.lineId, required this.claimedMinor, required this.amount, this.reason = ''});
  final String lineId;
  final int claimedMinor;

  /// The amount field (rupees as text); empty or "0" means the line is rejected.
  final String amount;
  final String reason;

  /// The allowed amount in minor units; `0` for an empty / zero field; null when the text is not an amount.
  int? get approvedMinor {
    final t = amount.trim();
    if (t.isEmpty) return 0;
    final m = parseAmountMinor(t);
    if (m != null) return m;
    return RegExp(r'^0+(\.0{0,2})?$').hasMatch(t.replaceAll(',', '')) ? 0 : null;
  }

  bool get changed => approvedMinor != claimedMinor;

  ApprovalLineDraft copyWith({String? amount, String? reason}) => ApprovalLineDraft(lineId: lineId, claimedMinor: claimedMinor, amount: amount ?? this.amount, reason: reason ?? this.reason);

  factory ApprovalLineDraft.of(ClaimLine l) => ApprovalLineDraft(lineId: l.id, claimedMinor: l.amountMinor, amount: amountFieldText(l.amountMinor));
}

class ApprovalCheck {
  const ApprovalCheck({this.decisions = const [], this.errors = const {}, this.totalMinor = 0, this.general});

  /// Only the lines that differ from the claim: the rest are approved in full.
  final List<ClaimLineDecision> decisions;

  /// By line index: `amount` or `reason`.
  final Map<int, Map<String, String>> errors;
  final int totalMinor;
  final String? general;

  bool get ok => errors.isEmpty && general == null;
}

/// Checks an approval: no line above what was claimed, a reason for every line that is reduced or rejected, something left to approve.
ApprovalCheck checkApproval(List<ApprovalLineDraft> lines, {String currency = 'INR'}) {
  final errors = <int, Map<String, String>>{};
  final decisions = <ClaimLineDecision>[];
  var total = 0;
  for (final (i, l) in lines.indexed) {
    final a = l.approvedMinor;
    if (a == null) {
      errors[i] = {'amount': 'Enter an amount like 450 or 1250.50, or 0 to reject the line.'};
      continue;
    }
    if (a > l.claimedMinor) {
      errors[i] = {'amount': 'It cannot be more than the ${formatMinor(l.claimedMinor, currency: currency)} claimed.'};
      continue;
    }
    total += a;
    if (a != l.claimedMinor) {
      if (l.reason.trim().length < 2) {
        errors[i] = {'reason': a == 0 ? 'Say why this line is rejected.' : 'Say why the amount is reduced.'};
        continue;
      }
      decisions.add(ClaimLineDecision(lineId: l.lineId, approvedMinor: a, reason: l.reason));
    }
  }
  final nothing = errors.isEmpty && total == 0;
  return ApprovalCheck(decisions: decisions, errors: errors, totalMinor: total, general: nothing ? 'Nothing is left to approve. Use Reject instead.' : null);
}

// ── paying ───────────────────────────────────────────────────────────────────────────────────────

/// A problem with a payment form, or null. Paying with salary takes no date; the others cannot be dated in the future.
String? validatePayment({required ClaimPayMode mode, DateTime? paidOn, String reference = '', DateTime? today}) {
  if (reference.trim().length > 120) return 'Keep the reference under 120 characters.';
  if (mode == ClaimPayMode.withSalary) return null;
  if (paidOn == null) return 'Pick the day it was paid.';
  final now = today ?? appNow();
  if (DateTime(paidOn.year, paidOn.month, paidOn.day).isAfter(DateTime(now.year, now.month, now.day))) return 'The payment date cannot be in the future.';
  return null;
}

// ── words for the codes ──────────────────────────────────────────────────────────────────────────

/// Codes whose server sentence names the line or the person, and is better than any fixed text.
const _keepServerText = {'RECEIPT_REQUIRED', 'OVER_LIMIT', 'CLAIM_TOO_OLD', 'CATEGORY_INACTIVE', 'REASON_REQUIRED', 'NO_SALARY'};

const _claimCopy = <String, String>{
  'RECEIPT_REQUIRED': 'A line needs a receipt. Add a photo or PDF of the bill.',
  'OVER_LIMIT': 'This claim is over the limit for a category. Reduce it or split it into two claims.',
  'CLAIM_TOO_OLD': 'A line is too old to claim. Claims must be raised soon after the expense.',
  'CATEGORY_INACTIVE': 'A category on this claim is no longer used. Pick another one.',
  'OWN_CLAIM': 'You cannot approve or pay your own claim. Someone else has to do it.',
  'NOT_YOUR_CLAIM': 'This is not your claim.',
  'ALREADY_PAID': 'This claim has already been paid. Pull to refresh to see it.',
  'ALREADY_SCHEDULED': 'This claim is already added to a salary. Take it off the salary first to pay it another way.',
  'RUN_LOCKED': 'That month\'s payroll is already approved or paid, so the claim cannot be added to it or taken off it. Choose a later month, or pay it another way.',
  'NO_SALARY': 'This person has no salary set up yet, so the claim cannot go with the salary. Pay it another way.',
  'NO_STAFF_PROFILE': 'Your login is not linked to a staff record, so you cannot raise claims. Ask the school office to link it.',
  'STAFF_LEFT': 'Former staff cannot raise claims.',
  'NO_LINES': 'Add at least one expense before sending.',
  'DUPLICATE_LINE': 'The same expense is listed twice. Remove one of them.',
  'DATE_IN_FUTURE': 'The claim date cannot be in the future.',
  'PAID_ON_FUTURE': 'The payment date cannot be in the future.',
  'RECEIPT_NOT_FOUND': 'A receipt could not be found. Remove it and add it again.',
  'RECEIPT_IN_USE': 'A receipt is already attached to another claim. Add a fresh photo of the bill.',
  'REASON_REQUIRED': 'Give a reason for every line you reduce or reject.',
  'NOTHING_APPROVED': 'Nothing is left to approve. Use Reject instead.',
  'NOTHING_TO_PAY': 'There is nothing to pay on this claim.',
  'NOT_EDITABLE': 'This claim can no longer be edited. Pull to refresh to see where it is now.',
  'NOT_DRAFT': 'Only a draft can be changed this way. Pull to refresh to see where the claim is now.',
  'NOT_SUBMITTED': 'This claim is not waiting for a decision any more. Pull to refresh to see where it is now.',
  'NOT_APPROVED': 'Only an approved claim can be paid. Pull to refresh to see where it is now.',
  'NOT_SCHEDULED': 'This claim is not added to a salary. Pull to refresh to see where it is now.',
};

/// A sentence for [e] on the claim screens: our wording for the claim codes (the server's own when it names the line), else the app-wide one.
String claimsError(Object e) {
  final x = AppException.from(e);
  if (_keepServerText.contains(x.code) && (x.detail ?? '').isNotEmpty) return x.detail!;
  return _claimCopy[x.code] ?? friendlyError(e);
}

/// Did somebody else already move the claim (so the screen should refresh instead of retrying)?
bool isStaleClaimError(Object e) => const {'NOT_EDITABLE', 'NOT_DRAFT', 'NOT_SUBMITTED', 'NOT_APPROVED', 'NOT_SCHEDULED', 'ALREADY_PAID', 'ALREADY_SCHEDULED', 'ALREADY_DECIDED', 'NOT_PENDING'}.contains(AppException.from(e).code);
