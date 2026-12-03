import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/complaints/complaint_draft.dart';
import 'package:schoolsync/features/complaints/complaint_models.dart';
import 'package:schoolsync/features/complaints/complaint_providers.dart';
import 'package:schoolsync/features/complaints/complaint_repository.dart';
import 'package:schoolsync/features/complaints/complaint_widgets.dart';

import 'support/complaint_fixtures.dart';
import 'support/fake_api.dart';

Me _me(Map<String, String> permissions, {String experience = 'student'}) => Me.fromJson({
  'id': 'u1',
  'userType': experience == 'student' ? 'student' : 'staff',
  'displayName': 'Test Person',
  'username': 'test',
  'experience': experience,
  'permissions': permissions,
});

void main() {
  group('models', () {
    test('config: categories, limits, service level and the picker extensions', () {
      final c = ComplaintConfig.fromJson(complaintConfig(canHandle: true, maxAttachments: 3));
      expect(c.enabled, isTrue);
      expect(c.canRaise, isTrue);
      expect(c.canHandle, isTrue);
      expect(c.categories.map((e) => e.name), ['Teaching', 'Safety']);
      expect(c.categories[1].defaultPriority, ComplaintPriority.urgent);
      expect(c.limits.maxAttachments, 3);
      expect(c.limits.pickerExtensions, containsAll(['jpg', 'jpeg', 'png', 'pdf']));
      expect(c.slaText, 'The school aims to reply within 2 days.');
      expect(ComplaintConfig.fromJson(complaintConfig(firstResponseHours: 4)).slaText, 'The school aims to reply within 4 hours.');
    });

    test('config: an empty or odd answer gives safe defaults (the form stays usable)', () {
      final c = ComplaintConfig.fromJson({'categories': 'nope', 'limits': 7, 'enabled': 'yes'});
      expect(c.enabled, isTrue, reason: 'a non-bool keeps the default');
      expect(c.canRaise, isFalse);
      expect(c.categories, isEmpty);
      expect(c.limits.maxAttachments, 5);
      expect(c.limits.pickerExtensions, contains('pdf'));
    });

    test('my item: every can* flag, the status and the label come from the server', () {
      final i = ComplaintMineItem.fromJson(mineItem(status: 'resolved', schoolReplies: 2, canReply: false, canReopen: true, canClose: true, canRate: true, about: {'staffId': staffRaoId, 'name': 'Mrs. Rao', 'designation': 'Class teacher'}));
      expect(i.number, 'C-2026-0007');
      expect(i.status, ComplaintStatus.resolved);
      expect(i.statusLabel, 'Resolved');
      expect(i.schoolReplies, 2);
      expect([i.canReply, i.canReopen, i.canClose, i.canRate], [false, true, true, true]);
      expect(i.about!.label, 'Mrs. Rao, Class teacher');
      expect(i.resolvedAt, isNotNull);
      expect(i.priority, ComplaintPriority.normal);
    });

    test('an unknown status or priority and missing fields never throw', () {
      final i = ComplaintMineItem.fromJson({'id': 5, 'status': 'something_new', 'priority': 'huge', 'about': {'name': 'no id'}, 'canReply': 'yes'});
      expect(i.id, '5');
      expect(i.status, ComplaintStatus.open);
      expect(i.statusLabel, 'Open');
      expect(i.priority, ComplaintPriority.normal);
      expect(i.about, isNull, reason: 'an about without a staff id is "the school in general"');
      expect(i.canReply, isFalse, reason: 'a flag that is not a bool is off: the button stays hidden');
      expect(ComplaintMineItem.fromJson(<String, dynamic>{}).subject, '');
    });

    test('detail: `view` decides the shape; the family never gets notes or assignees', () {
      final mine = parseComplaintDetail(mineDetail());
      expect(mine, isA<ComplaintMineDetail>());
      mine as ComplaintMineDetail;
      expect(mine.respondBy, isNotNull);
      expect(mine.entries.map((e) => e.kind), [ComplaintEntryKind.reply, ComplaintEntryKind.reply, ComplaintEntryKind.event]);
      expect(mine.entries.first.fromMe, isTrue);
      expect(mine.attachments.single.name, 'worksheet.jpg');
      expect(mine.attachments.single.fileId, 'f1');

      final handler = parseComplaintDetail(handlerDetail());
      expect(handler, isA<ComplaintHandlerDetail>());
      handler as ComplaintHandlerDetail;
      expect(handler.entries.where((e) => e.isNote).length, 1);
      expect(handler.entries.last.isEvent, isTrue);
      expect(handler.assignable.map((a) => a.name), ['Dr. Mehta', 'Ms. Kapoor']);
      expect(handler.raisedBy.label, 'Ishaan Bose · Grade 6 A');
      expect(handler.assignedTo!.name, 'Dr. Mehta');

      expect(parseComplaintDetail(<String, dynamic>{}), isA<ComplaintMineDetail>(), reason: 'no view = the safer (family) shape');
    });

    test('handler item: the overdue marker and the status moves', () {
      expect(ComplaintHandlerItem.fromJson(handlerItem(overdue: 'first_response')).overdue, ComplaintOverdue.firstResponse);
      expect(ComplaintHandlerItem.fromJson(handlerItem(overdue: 'resolution')).overdue, ComplaintOverdue.resolution);
      expect(ComplaintHandlerItem.fromJson(handlerItem()).overdue, isNull);
      expect(ComplaintHandlerItem.fromJson(handlerItem(status: 'reopened')).needsAcknowledge, isTrue);
      expect(ComplaintHandlerItem.fromJson(handlerItem(status: 'in_review')).needsAcknowledge, isFalse);

      expect(ComplaintStatus.open.primaryMove, ComplaintStatus.acknowledged);
      expect(ComplaintStatus.open.handlerMoves, [ComplaintStatus.acknowledged, ComplaintStatus.inReview, ComplaintStatus.resolved, ComplaintStatus.escalated]);
      expect(ComplaintStatus.resolved.handlerMoves, [ComplaintStatus.inReview, ComplaintStatus.closed]);
      expect(ComplaintStatus.closed.handlerMoves, isEmpty);
      expect(ComplaintStatus.closed.primaryMove, isNull);
    });

    test('overview cards', () {
      final o = ComplaintOverview.fromJson(complaintOverview());
      expect([o.active, o.unassigned, o.mine, o.urgent, o.overdue], [6, 3, 1, 1, 2]);
      expect(o.avgFirstResponseHours, 5.5);
      expect(o.satisfactionAverage, 4.2);
      expect(o.satisfactionCount, 9);
      expect(ComplaintOverview.fromJson(<String, dynamic>{}).avgFirstResponseHours, isNull);
    });

    test('queue filter: the query string, equality (a provider key) and copyWith that can clear', () {
      expect(ComplaintQueueFilter.initial.toQuery(), {'status': 'active'});
      const f = ComplaintQueueFilter(status: 'all', categoryId: 'c1', priority: ComplaintPriority.urgent, overdue: true, assignee: 'me', q: '  C-2026  ', sortOldest: true);
      expect(f.toQuery(), {'status': 'all', 'categoryId': 'c1', 'priority': 'urgent', 'overdue': 'true', 'assignee': 'me', 'q': 'C-2026', 'sort': 'oldest'});
      expect(f, const ComplaintQueueFilter(status: 'all', categoryId: 'c1', priority: ComplaintPriority.urgent, overdue: true, assignee: 'me', q: '  C-2026  ', sortOldest: true));
      expect(f.hashCode, const ComplaintQueueFilter(status: 'all', categoryId: 'c1', priority: ComplaintPriority.urgent, overdue: true, assignee: 'me', q: '  C-2026  ', sortOldest: true).hashCode);
      expect(f.narrowed, isTrue);
      final cleared = f.copyWith(priority: null, assignee: null, categoryId: null, overdue: false, q: '');
      expect(cleared.narrowed, isFalse);
      expect(cleared.status, 'all');
    });
  });

  group('the raise form rules', () {
    final limits = ComplaintConfig.fromJson(complaintConfig(maxAttachments: 2)).limits;

    test('a complete draft is sendable', () {
      final e = validateComplaintDraft(const ComplaintDraft(categoryId: categoryTeaching, subject: 'Too much homework', details: 'Three worksheets a night.'), limits);
      expect(e.any, isFalse);
    });

    test('category, title, details come first, in reading order', () {
      expect(validateComplaintDraft(const ComplaintDraft(), limits).first, 'Choose what it is about.');
      expect(validateComplaintDraft(const ComplaintDraft(categoryId: 'c', subject: 'ab', details: 'long enough'), limits).subject, 'Add a short title (at least 3 letters).');
      expect(validateComplaintDraft(const ComplaintDraft(categoryId: 'c', subject: 'Title', details: ' hey '), limits).details, 'Tell us what happened.');
      expect(validateComplaintDraft(ComplaintDraft(categoryId: 'c', subject: 'x' * 121, details: 'long enough'), limits).subject, contains('120'));
      expect(validateComplaintDraft(ComplaintDraft(categoryId: 'c', subject: 'Title', details: 'x' * 4001), limits).details, contains('4000'));
    });

    test('"a staff member" needs a person; "the school in general" does not', () {
      const base = ComplaintDraft(categoryId: 'c', subject: 'Title', details: 'long enough');
      expect(validateComplaintDraft(ComplaintDraft(categoryId: base.categoryId, subject: base.subject, details: base.details, aboutStaff: true), limits).about, isNotNull);
      expect(validateComplaintDraft(ComplaintDraft(categoryId: base.categoryId, subject: base.subject, details: base.details, aboutStaff: true, aboutStaffId: staffRaoId), limits).about, isNull);
      expect(validateComplaintDraft(base, limits).about, isNull);
    });

    test('attachment limit comes from the config', () {
      const base = ComplaintDraft(categoryId: 'c', subject: 'Title', details: 'long enough', attachmentCount: 2);
      expect(validateComplaintDraft(base, limits).attachments, isNull);
      expect(validateComplaintDraft(const ComplaintDraft(categoryId: 'c', subject: 'Title', details: 'long enough', attachmentCount: 3), limits).attachments, 'You can attach up to 2 files.');
      expect(validateComplaintDraft(const ComplaintDraft(categoryId: 'c', subject: 'Title', details: 'long enough', attachmentCount: 5), ComplaintLimits.fromJson(null)).any, isFalse);
    });
  });

  group('permissions', () {
    test('raise, follow and handle come from the permission map; handling needs SCHOOL scope', () {
      final student = _me({'complaints:create': 'own', 'complaints:view': 'own'});
      expect(ComplaintAccess.canRaise(student), isTrue);
      expect(ComplaintAccess.canFollow(student), isTrue);
      expect(ComplaintAccess.canHandle(student), isFalse);
      expect(ComplaintAccess.isFamily(student), isTrue);
      expect(ComplaintAccess.screenTitle(student), 'Help & complaints');

      final principal = _me({'complaints:create': 'own', 'complaints:view': 'own', 'complaints:manage': 'school'}, experience: 'management');
      expect(ComplaintAccess.canHandle(principal), isTrue);
      expect(ComplaintAccess.isFamily(principal), isFalse);
      expect(ComplaintAccess.screenTitle(principal), 'Contact management');

      expect(ComplaintAccess.canHandle(_me({'complaints:manage': 'assigned'}, experience: 'teacher')), isFalse, reason: 'only school scope handles the queue');
      expect(ComplaintAccess.canHandle(_me({'complaints:view': 'own'}, experience: 'teacher')), isFalse);
      expect(ComplaintAccess.canFollow(_me(const {})), isFalse);
      expect(ComplaintAccess.canFollow(null), isFalse);
    });
  });

  group('small helpers', () {
    test('dueText', () {
      final now = DateTime(2026, 11, 22, 10);
      expect(dueText(now.add(const Duration(hours: 3)), now), 'in 3 h');
      expect(dueText(now.subtract(const Duration(days: 3)), now), '3 days late');
      expect(dueText(now.subtract(const Duration(minutes: 10)), now), '10 min late');
    });

    test('"reply expected by" only for a complaint nobody has answered', () {
      final config = ComplaintConfig.fromJson(complaintConfig());
      final fresh = ComplaintMineItem.fromJson(mineItem());
      expect(respondByHint(fresh, config), startsWith('Reply expected by '));
      expect(respondByHint(fresh, null), isNull);
      expect(respondByHint(ComplaintMineItem.fromJson(mineItem(schoolReplies: 1)), config), isNull);
      expect(respondByHint(ComplaintMineItem.fromJson(mineItem(status: 'in_review')), config), isNull);
      expect(respondByHint(ComplaintMineItem.fromJson(mineItem(priority: 'urgent')), config), isNull, reason: 'urgent has a shorter promise that only the detail knows');
    });

    test('error copy: the API sentence is kept unless a plainer one is listed', () {
      expect(complaintError(const AppException(kind: ErrorKind.forbidden, code: 'COMPLAINTS_DISABLED', message: 'x')), contains('not taking new complaints'));
      expect(complaintError(const AppException(kind: ErrorKind.notFound, code: 'NOT_FOUND', message: 'Complaint not found')), contains('not available'));
      expect(complaintError(const AppException(kind: ErrorKind.conflict, code: 'REOPEN_WINDOW_PASSED', message: 'Too late', detail: 'This complaint can no longer be reopened (14 days).')), 'This complaint can no longer be reopened (14 days).');
    });
  });

  group('repository (the wire format)', () {
    late FakeApi api;
    late ComplaintsRepository repo;

    setUp(() {
      api = FakeApi();
      repo = ComplaintsRepository(clientFor(api));
    });

    test('config, staff picker and my list', () async {
      api
        ..on('GET /complaints/config', complaintConfig())
        ..on('GET /complaints/staff', staffPicker())
        ..on('GET /complaints', cursorOf([mineItem(), mineItem(id: 'c2', status: 'resolved')], next: 'cur2'));
      expect((await repo.config()).categories, hasLength(2));
      final staff = await repo.staff(scope: 'all', q: ' rao ');
      expect(staff.first.name, 'Mrs. Rao');
      expect(staff.first.detail, 'Mathematics · Class teacher');
      expect(api.find('GET', '/complaints/staff')!.query, {'scope': 'all', 'q': 'rao'});
      await repo.staff();
      expect(api.find('GET', '/complaints/staff')!.query, {'scope': 'class'});

      final page = await repo.mine(status: 'active', cursor: 'cur1');
      expect(page.items.length, 2);
      expect(page.nextCursor, 'cur2');
      expect(api.find('GET', '/complaints')!.query, {'status': 'active', 'cursor': 'cur1', 'limit': 20});
    });

    test('the queue sends its filters; the overview parses', () async {
      api
        ..on('GET /complaints/queue', cursorOf([handlerItem(overdue: 'first_response')]))
        ..on('GET /complaints/overview', complaintOverview());
      final page = await repo.queue(const ComplaintQueueFilter(priority: ComplaintPriority.high, overdue: true, assignee: 'unassigned'), cursor: 'x');
      expect(page.items.single.overdue, ComplaintOverdue.firstResponse);
      expect(api.find('GET', '/complaints/queue')!.query, {'status': 'active', 'priority': 'high', 'overdue': 'true', 'assignee': 'unassigned', 'cursor': 'x', 'limit': 30});
      expect((await repo.overview()).urgent, 1);
    });

    test('raise: ids of the uploaded files, a null "about" for the school, priority only when asked', () async {
      api.on('POST /complaints', mineDetail(), status: 201);
      final d = await repo.create(categoryId: categoryTeaching, subject: '  Too much  ', details: ' Three a night ', attachmentFileIds: ['f1', 'f2']);
      expect(d, isA<ComplaintMineDetail>());
      expect(api.find('POST', '/complaints')!.body, {'categoryId': categoryTeaching, 'subject': 'Too much', 'details': 'Three a night', 'aboutStaffId': null, 'attachmentFileIds': ['f1', 'f2']});
      await repo.create(categoryId: categorySafety, subject: 'Fight', details: 'Someone got hurt', aboutStaffId: staffRaoId, priority: ComplaintPriority.urgent);
      final b = api.find('POST', '/complaints')!.body as Map;
      expect(b['aboutStaffId'], staffRaoId);
      expect(b['priority'], 'urgent');
      expect(b['attachmentFileIds'], isEmpty);
    });

    test('reply and note carry the clientId (a retry cannot post twice)', () async {
      api
        ..on('POST /complaints/$complaintId/replies', mineDetail(), status: 201)
        ..on('POST /complaints/$complaintId/notes', handlerDetail(), status: 201);
      await repo.reply(complaintId, body: ' hello ', attachmentFileIds: ['f9'], clientId: 'cid-1');
      expect(api.find('POST', '/complaints/$complaintId/replies')!.body, {'body': 'hello', 'attachmentFileIds': ['f9'], 'clientId': 'cid-1'});
      final n = await repo.note(complaintId, body: 'internal', clientId: 'cid-2');
      expect(n, isA<ComplaintHandlerDetail>());
      expect(api.find('POST', '/complaints/$complaintId/notes')!.body, {'body': 'internal', 'attachmentFileIds': <String>[], 'clientId': 'cid-2'});
    });

    test('the handler patch: unassign sends a null, a status sends its code, an empty message is left out', () async {
      api.on('PATCH /complaints/$complaintId', handlerDetail(status: 'in_review'));
      await repo.patch(complaintId, status: ComplaintStatus.inReview, message: '  ');
      expect(api.find('PATCH', '/complaints/$complaintId')!.body, {'status': 'in_review'});
      await repo.patch(complaintId, unassign: true);
      expect(api.find('PATCH', '/complaints/$complaintId')!.body, {'assigneeId': null});
      await repo.patch(complaintId, assigneeId: 'u-admin', priority: ComplaintPriority.high, categoryId: categorySafety, status: ComplaintStatus.resolved, message: 'Spoken to the teacher.');
      expect(api.find('PATCH', '/complaints/$complaintId')!.body, {'assigneeId': 'u-admin', 'status': 'resolved', 'priority': 'high', 'categoryId': categorySafety, 'message': 'Spoken to the teacher.'});
    });

    test('reopen, close (withdraw has an empty body), rate', () async {
      api
        ..on('POST /complaints/$complaintId/reopen', mineDetail())
        ..on('POST /complaints/$complaintId/close', mineDetail(status: 'closed', canClose: false))
        ..on('POST /complaints/$complaintId/rate', mineDetail(status: 'closed', canClose: false, rating: 4));
      await repo.reopen(complaintId, '  Still wrong ');
      expect(api.find('POST', '/complaints/$complaintId/reopen')!.body, {'reason': 'Still wrong'});
      await repo.close(complaintId);
      expect(api.find('POST', '/complaints/$complaintId/close')!.body, <String, dynamic>{});
      await repo.close(complaintId, rating: 5, comment: 'Thanks');
      expect(api.find('POST', '/complaints/$complaintId/close')!.body, {'rating': 5, 'comment': 'Thanks'});
      final r = await repo.rate(complaintId, 4, comment: '  ') as ComplaintMineDetail;
      expect(api.find('POST', '/complaints/$complaintId/rate')!.body, {'rating': 4});
      expect(r.rating, 4);
    });

    test('a problem answer becomes an AppException with the server message', () async {
      api.on('POST /complaints/$complaintId/reopen', {'title': 'Too late', 'code': 'REOPEN_WINDOW_PASSED', 'status': 409, 'detail': 'This complaint can no longer be reopened (14 days).'}, status: 409);
      await expectLater(
        repo.reopen(complaintId, 'still broken'),
        throwsA(isA<AppException>().having((e) => e.displayMessage, 'message', 'This complaint can no longer be reopened (14 days).')),
      );
    });
  });
}
