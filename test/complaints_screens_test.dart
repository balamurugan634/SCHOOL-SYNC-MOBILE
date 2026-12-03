import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/design/design.dart' show AppChip;
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/complaints/complaint_detail_screen.dart';
import 'package:schoolsync/features/complaints/complaint_form_screen.dart';
import 'package:schoolsync/features/complaints/complaint_queue_screen.dart';
import 'package:schoolsync/features/complaints/complaints_screen.dart';

import 'support/complaint_fixtures.dart';
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/routed_harness.dart';

Me _student({bool complaints = true}) {
  final j = (jsonDecode(File('test/fixtures/me_student.json').readAsStringSync()) as Map).cast<String, dynamic>();
  if (complaints) (j['permissions'] as Map<String, dynamic>).addAll({'complaints:create': 'own', 'complaints:view': 'own'});
  return Me.fromJson(j);
}

Me _staff({String manage = 'school', String experience = 'management'}) {
  final j = (jsonDecode(File('test/fixtures/me_${experience == 'teacher' ? 'teacher' : 'principal'}.json').readAsStringSync()) as Map).cast<String, dynamic>();
  final p = j['permissions'] as Map<String, dynamic>..removeWhere((k, _) => k.startsWith('complaints:'));
  p['complaints:create'] = 'own';
  p['complaints:view'] = 'own';
  if (manage.isNotEmpty) p['complaints:manage'] = manage;
  return Me.fromJson(j);
}

FakeApi _api({Map<String, dynamic>? config, Map<String, dynamic>? detail}) => FakeApi()
  ..on('GET /complaints/config', config ?? complaintConfig())
  ..on('GET /complaints/staff', staffPicker())
  ..on('GET /complaints/$complaintId', detail ?? mineDetail())
  ..on('POST /complaints', mineDetail(), status: 201);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

/// 360 x 1600: tall enough that a whole screen is built, so nothing needs scrolling.
void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 4800);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

Future<GoRouter> _open(WidgetTester tester, FakeApi api, Me me, Widget screen) async {
  late GoRouter router;
  await tester.pumpWidget(await routedApp(api, me, routes: [GoRoute(path: '/screen', builder: (_, _) => screen), stubRoute('/complaints/new'), stubRoute('/complaints/:id')], onRouter: (r) => router = r));
  unawaited(router.push<void>('/screen'));
  await _settle(tester);
  return router;
}

Map<String, dynamic> _problem(int status, String code, String detail) => {'title': detail, 'code': code, 'status': status, 'detail': detail};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  group('my complaints', () {
    FakeApi listApi({bool enabled = true, List<Map<String, dynamic>>? open}) => _api(config: complaintConfig(enabled: enabled))
      ..onFn('GET /complaints', (r) {
        final done = r.query['status'] == 'done';
        return (200, cursorOf(done ? [mineItem(id: 'c9', status: 'resolved', canReply: false, canReopen: true, canRate: true)] : (open ?? [mineItem(), mineItem(id: 'c2', priority: 'urgent', schoolReplies: 2, status: 'in_review')])));
      });

    testWidgets('a student sees open complaints with status, replies and "reply expected by"; the Resolved tab asks for the other list', (tester) async {
      _tall(tester);
      final api = listApi();
      await _open(tester, api, _student(), const ComplaintsScreen());
      expect(find.text('Help & complaints'), findsOneWidget);
      expect(find.text('Homework is too much'), findsNWidgets(2));
      expect(find.text('Open'), findsWidgets);
      expect(find.text('In review'), findsOneWidget);
      expect(find.text('Urgent'), findsOneWidget);
      expect(find.text('2 replies'), findsOneWidget);
      expect(find.textContaining('Reply expected by'), findsOneWidget, reason: 'only the one nobody has answered');
      expect(find.text('Raise a complaint'), findsOneWidget);
      expect(api.find('GET', '/complaints')!.query['status'], 'active');
      await tester.tap(find.text('Resolved'));
      await _settle(tester);
      expect(api.find('GET', '/complaints')!.query['status'], 'done');
      expect(find.text('Is it sorted?'), findsOneWidget, reason: 'a resolved complaint the person can close says so');
      expect(find.text('Resolved'), findsWidgets);
      await _leave(tester);
    });

    testWidgets('a card opens its complaint; the button opens the form', (tester) async {
      _tall(tester);
      final router = await _open(tester, listApi(), _student(), const ComplaintsScreen());
      await tester.tap(find.text('Raise a complaint'));
      await _settle(tester);
      expect(find.text('at /complaints/new'), findsOneWidget);
      router.pop();
      await _settle(tester);
      await tester.tap(find.text('In review'));
      await _settle(tester);
      expect(find.text('at /complaints/c2'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('staff get "Contact management" and "New query"', (tester) async {
      _tall(tester);
      await _open(tester, listApi(), _staff(manage: '', experience: 'teacher'), const ComplaintsScreen());
      expect(find.text('Contact management'), findsOneWidget);
      expect(find.text('New query'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('empty: an invitation to raise one; switched off: a note and no button', (tester) async {
      _tall(tester);
      await _open(tester, listApi(open: []), _student(), const ComplaintsScreen());
      expect(find.text('Nothing open right now'), findsOneWidget);
      expect(find.text('Raise a complaint'), findsWidgets);
      await _leave(tester);

      await _open(tester, listApi(enabled: false, open: []), _student(), const ComplaintsScreen());
      expect(find.text('New complaints are switched off'), findsOneWidget);
      expect(find.text('Raise a complaint'), findsNothing);
      await _leave(tester);
    });

    testWidgets('a login without the permission is told so and nothing is requested', (tester) async {
      _tall(tester);
      final api = listApi();
      await _open(tester, api, _student(complaints: false), const ComplaintsScreen());
      expect(find.text('No access'), findsOneWidget);
      expect(api.requests.where((r) => r.path == '/complaints'), isEmpty);
      await _leave(tester);
    });

    testWidgets('a failed load shows the error with a retry', (tester) async {
      _tall(tester);
      final api = _api()..on('GET /complaints', _problem(500, 'INTERNAL', 'boom'), status: 500);
      await _open(tester, api, _student(), const ComplaintsScreen());
      expect(find.text('Try again'), findsOneWidget);
      await _leave(tester);
    });
  });

  group('raise a complaint', () {
    Finder field(String label) => find.widgetWithText(TextField, label);

    testWidgets('one short form: category chips, who, title, details, files; empty is refused with plain messages and nothing is sent', (tester) async {
      _tall(tester);
      final api = _api();
      await _open(tester, api, _student(), const ComplaintFormScreen());
      expect(find.text('Raise a complaint'), findsOneWidget);
      expect(find.text('Teaching'), findsOneWidget);
      expect(find.text('Safety'), findsOneWidget);
      expect(find.text('The school in general'), findsOneWidget);
      expect(find.text('A teacher or staff member'), findsOneWidget);
      expect(find.text('The school aims to reply within 2 days.'), findsOneWidget);
      expect(find.text('Photos or a PDF (optional, up to 5)'), findsOneWidget);
      await tester.tap(find.text('Send'));
      await _settle(tester);
      expect(find.text('Choose what it is about.'), findsOneWidget);
      expect(find.text('Add a short title (at least 3 letters).'), findsOneWidget);
      expect(find.text('Tell us what happened.'), findsOneWidget);
      expect(api.count('POST', '/complaints'), 0);
      await _leave(tester);
    });

    testWidgets('a valid form is posted for "the school in general" and the person lands on the new complaint', (tester) async {
      _tall(tester);
      final api = _api();
      await _open(tester, api, _student(), const ComplaintFormScreen());
      await tester.tap(find.text('Teaching'));
      await tester.enterText(field('Title'), 'Homework is too much');
      await tester.enterText(field('What happened?'), 'Three worksheets a night.');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await _settle(tester);
      final body = api.find('POST', '/complaints')!.body as Map;
      expect(body['categoryId'], categoryTeaching);
      expect(body['subject'], 'Homework is too much');
      expect(body['details'], 'Three worksheets a night.');
      expect(body['aboutStaffId'], isNull);
      expect(body.containsKey('priority'), isFalse, reason: 'the category decides unless "urgent" is ticked');
      expect(body['attachmentFileIds'], isEmpty);
      expect(find.text('at /complaints/$complaintId'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('"urgent" can be ticked, and is not offered for a category that is urgent already', (tester) async {
      _tall(tester);
      final api = _api();
      await _open(tester, api, _student(), const ComplaintFormScreen());
      expect(find.text('This is urgent'), findsNothing, reason: 'no category chosen yet');
      await tester.tap(find.text('Safety'));
      await tester.pump();
      expect(find.text('This is urgent'), findsNothing);
      expect(find.text('This is treated as urgent: the school answers it first.'), findsOneWidget);
      await tester.tap(find.text('Teaching'));
      await tester.pump();
      await tester.tap(find.text('This is urgent'));
      await tester.enterText(field('Title'), 'Broken stairs');
      await tester.enterText(field('What happened?'), 'The railing is loose.');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await _settle(tester);
      expect((api.find('POST', '/complaints')!.body as Map)['priority'], 'urgent');
      await _leave(tester);
    });

    testWidgets('a student picks one of their class teachers; the person is sent as aboutStaffId', (tester) async {
      _tall(tester);
      final api = _api();
      await _open(tester, api, _student(), const ComplaintFormScreen());
      await tester.tap(find.text('A teacher or staff member'));
      await _settle(tester);
      expect(find.text('Who is it about?'), findsWidgets);
      expect(api.find('GET', '/complaints/staff')!.query, {'scope': 'class'});
      expect(find.text('Mrs. Rao'), findsOneWidget);
      expect(find.text('Mathematics · Class teacher'), findsOneWidget);
      await tester.tap(find.text('Mrs. Rao'));
      await _settle(tester);
      expect(find.text('Change'), findsOneWidget);
      await tester.tap(find.text('Teaching'));
      await tester.enterText(field('Title'), 'Not fair marking');
      await tester.enterText(field('What happened?'), 'My answer was right.');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await _settle(tester);
      expect((api.find('POST', '/complaints')!.body as Map)['aboutStaffId'], staffRaoId);
      await _leave(tester);
    });

    testWidgets('choosing "a staff member" and closing the picker with nobody falls back to the school in general; with nobody chosen it is not sendable', (tester) async {
      _tall(tester);
      final api = _api();
      await _open(tester, api, _student(), const ComplaintFormScreen());
      await tester.tap(find.text('A teacher or staff member'));
      await _settle(tester);
      await tester.tap(find.byTooltip('Close'));
      await _settle(tester);
      expect(find.text('Change'), findsNothing);
      await tester.tap(find.text('Teaching'));
      await tester.enterText(field('Title'), 'Canteen prices');
      await tester.enterText(field('What happened?'), 'They went up again.');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await _settle(tester);
      expect((api.find('POST', '/complaints')!.body as Map)['aboutStaffId'], isNull);
      await _leave(tester);
    });

    testWidgets('attached files go as ids; the limit comes from the config', (tester) async {
      _tall(tester);
      final api = _api(config: complaintConfig(maxAttachments: 2));
      await _open(tester, api, _student(), const ComplaintFormScreen(initialFiles: [Attachment(fileId: 'f1', name: 'a.jpg', sizeBytes: 1000), Attachment(fileId: 'f2', name: 'b.pdf', sizeBytes: 2000)]));
      expect(find.textContaining('a.jpg'), findsOneWidget);
      expect(find.textContaining('b.pdf'), findsOneWidget);
      expect(find.text('Photos or a PDF (optional, up to 2)'), findsOneWidget);
      expect(find.text('Attachment limit reached'), findsOneWidget, reason: 'two of two');
      await tester.tap(find.text('Teaching'));
      await tester.enterText(field('Title'), 'Wet classroom');
      await tester.enterText(field('What happened?'), 'The roof leaks, see photos.');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await _settle(tester);
      expect((api.find('POST', '/complaints')!.body as Map)['attachmentFileIds'], ['f1', 'f2']);
      await _leave(tester);
    });

    testWidgets('the server\'s refusal is shown on the form and the text is kept', (tester) async {
      _tall(tester);
      final api = _api()..on('POST /complaints', _problem(429, 'COMPLAINT_RATE_LIMITED', 'You can raise up to 5 complaints a day. Please add to an existing one or try again tomorrow.'), status: 429);
      await _open(tester, api, _student(), const ComplaintFormScreen());
      await tester.tap(find.text('Teaching'));
      await tester.enterText(field('Title'), 'Another one');
      await tester.enterText(field('What happened?'), 'Please look into this.');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await _settle(tester);
      expect(find.textContaining('You can raise up to 5 complaints a day'), findsOneWidget);
      expect(find.text('Please look into this.'), findsOneWidget);
      expect(find.text('at /complaints/$complaintId'), findsNothing);
      await _leave(tester);
    });

    testWidgets('a school that switched complaints off shows a note, not the form', (tester) async {
      _tall(tester);
      await _open(tester, _api(config: complaintConfig(enabled: false)), _student(), const ComplaintFormScreen());
      expect(find.text('Complaints are switched off'), findsOneWidget);
      expect(find.text('Send'), findsNothing);
      await _leave(tester);
    });

    testWidgets('staff: "Contact management", and only "a staff member" is offered', (tester) async {
      _tall(tester);
      await _open(tester, _api(), _staff(manage: '', experience: 'teacher'), const ComplaintFormScreen());
      expect(find.text('Contact management'), findsOneWidget);
      expect(find.text('A staff member'), findsOneWidget);
      expect(find.text('A teacher or staff member'), findsNothing);
      await _leave(tester);
    });
  });

  group('a complaint of mine: the buttons follow the can* flags', () {
    Future<FakeApi> openMine(WidgetTester tester, Map<String, dynamic> detail, {FakeApi? api}) async {
      _tall(tester);
      final a = api ?? _api(detail: detail);
      await _open(tester, a, _student(), const ComplaintDetailScreen(id: complaintId));
      return a;
    }

    testWidgets('open: the thread, "reply by", a reply box and withdraw; no reopen, no close', (tester) async {
      await openMine(tester, mineDetail());
      expect(find.text('C-2026-0007'), findsWidgets);
      expect(find.text('Homework is too much'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      expect(find.textContaining('The school will reply by'), findsOneWidget);
      expect(find.text('We get three worksheets a night and cannot finish them.'), findsOneWidget);
      expect(find.text('worksheet.jpg'), findsOneWidget);
      expect(find.text('Any update?'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expect(find.text('We are looking into it.'), findsOneWidget);
      expect(find.textContaining('Marked as In review'), findsOneWidget);
      expect(find.text('Message to the school'), findsOneWidget);
      expect(find.text('Withdraw this complaint'), findsOneWidget);
      expect(find.text('Reopen'), findsNothing);
      expect(find.text('Yes, close it'), findsNothing);
      expect(find.textContaining('internal', findRichText: true), findsNothing);
      await _leave(tester);
    });

    testWidgets('no canReply: no reply box; no canClose: no withdraw', (tester) async {
      await openMine(tester, mineDetail(canReply: false, canClose: false, respondBy: null));
      expect(find.text('Message to the school'), findsNothing);
      expect(find.text('Add a message'), findsNothing);
      expect(find.text('Withdraw this complaint'), findsNothing);
      expect(find.textContaining('The school will reply by'), findsNothing, reason: 'respondBy is null once the school answered');
      await _leave(tester);
    });

    testWidgets('resolved and reopenable: "Yes, close it" and "Reopen"', (tester) async {
      await openMine(tester, mineDetail(status: 'resolved', canReply: false, canReopen: true, canClose: true, canRate: true, respondBy: null));
      expect(find.text('The school marked this as resolved'), findsOneWidget);
      expect(find.text('Yes, close it'), findsOneWidget);
      expect(find.text('Reopen'), findsOneWidget);
      expect(find.text('Withdraw this complaint'), findsNothing, reason: 'a resolved complaint is closed, not withdrawn');
      await _leave(tester);
    });

    testWidgets('resolved after the window: only "close it", with the reason', (tester) async {
      await openMine(tester, mineDetail(status: 'resolved', canReply: false, canReopen: false, canClose: true, respondBy: null));
      expect(find.text('Yes, close it'), findsOneWidget);
      expect(find.text('Reopen'), findsNothing);
      expect(find.textContaining('The time to reopen this has passed'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('reopening asks what is still wrong (3+ letters), posts it and shows the new state', (tester) async {
      final api = await openMine(tester, mineDetail(status: 'resolved', canReply: false, canReopen: true, canClose: true, respondBy: null));
      api.on('POST /complaints/$complaintId/reopen', mineDetail(status: 'reopened'));
      await tester.tap(find.text('Reopen'));
      await _settle(tester);
      expect(find.text('Reopen this complaint'), findsOneWidget);
      FilledButton go() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Reopen'));
      expect(go().onPressed, isNull);
      await tester.enterText(find.widgetWithText(TextField, 'What is still wrong?'), 'ab');
      await tester.pump();
      expect(go().onPressed, isNull);
      await tester.enterText(find.widgetWithText(TextField, 'What is still wrong?'), 'It happened again today.');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Reopen'));
      await _settle(tester);
      expect(api.find('POST', '/complaints/$complaintId/reopen')!.body, {'reason': 'It happened again today.'});
      expect(find.text('Reopened'), findsOneWidget, reason: 'the answer is shown at once');
      expect(find.text('The school marked this as resolved'), findsNothing);
      await _leave(tester);
    });

    testWidgets('when the server refuses a reopen (the window passed) its own message is shown', (tester) async {
      final api = await openMine(tester, mineDetail(status: 'resolved', canReply: false, canReopen: true, canClose: true, respondBy: null));
      api.on('POST /complaints/$complaintId/reopen', _problem(409, 'REOPEN_WINDOW_PASSED', 'This complaint can no longer be reopened (14 days). Please raise a new one.'), status: 409);
      await tester.tap(find.text('Reopen'));
      await _settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'What is still wrong?'), 'Still broken.');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Reopen'));
      await _settle(tester);
      expect(find.text('This complaint can no longer be reopened (14 days). Please raise a new one.'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('closing: a rating is optional and goes with the close', (tester) async {
      final api = await openMine(tester, mineDetail(status: 'resolved', canReply: false, canReopen: true, canClose: true, canRate: true, respondBy: null));
      api.on('POST /complaints/$complaintId/close', mineDetail(status: 'closed', canReply: false, canClose: false, canReopen: true, rating: 5));
      await tester.tap(find.text('Yes, close it'));
      await _settle(tester);
      expect(find.text('Is it sorted?'), findsOneWidget);
      await tester.tap(find.byTooltip('5 stars'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Close it'));
      await _settle(tester);
      expect(api.find('POST', '/complaints/$complaintId/close')!.body, {'rating': 5});
      expect(find.text('This complaint is closed'), findsOneWidget);
      expect(find.text('Quick answer'), findsOneWidget, reason: 'the rating and its comment are shown');
      await _leave(tester);
    });

    testWidgets('closed and unrated: "Rate how it was handled" needs a star; a closed one past the window cannot be reopened', (tester) async {
      final api = await openMine(tester, mineDetail(status: 'closed', canReply: false, canReopen: false, canClose: false, canRate: true, respondBy: null));
      api.on('POST /complaints/$complaintId/rate', mineDetail(status: 'closed', canReply: false, canClose: false, rating: 4));
      expect(find.text('Reopen'), findsNothing);
      expect(find.textContaining('The time to reopen this has passed'), findsOneWidget);
      await tester.tap(find.text('Rate how it was handled'));
      await _settle(tester);
      expect(find.text('How did we do?'), findsOneWidget);
      FilledButton send() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send rating'));
      expect(send().onPressed, isNull);
      await tester.tap(find.byTooltip('4 stars'));
      await tester.pump();
      expect(send().onPressed, isNotNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Send rating'));
      await _settle(tester);
      expect(api.find('POST', '/complaints/$complaintId/rate')!.body, {'rating': 4});
      expect(find.text('Rate how it was handled'), findsNothing);
      await _leave(tester);
    });

    testWidgets('withdrawing asks first, then closes with an empty body', (tester) async {
      final api = await openMine(tester, mineDetail());
      api.on('POST /complaints/$complaintId/close', mineDetail(status: 'closed', canReply: false, canClose: false, respondBy: null));
      await tester.tap(find.text('Withdraw this complaint'));
      await _settle(tester);
      expect(find.text('Withdraw this complaint?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(api.count('POST', '/complaints/$complaintId/close'), 0);
      await tester.tap(find.text('Withdraw this complaint'));
      await _settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Withdraw'));
      await _settle(tester);
      expect(api.find('POST', '/complaints/$complaintId/close')!.body, <String, dynamic>{});
      expect(find.text('This complaint is closed'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('a reply: sent with a clientId, the same one on a retry, then the box is cleared and the thread updated', (tester) async {
      final api = await openMine(tester, mineDetail());
      var calls = 0;
      api.onFn('POST /complaints/$complaintId/replies', (r) {
        calls++;
        if (calls == 1) return (503, _problem(503, 'UNAVAILABLE', 'try later'));
        return (201, mineDetail(entries: [entry(id: 'e9', authorKind: 'family', fromMe: true, author: 'Ishaan Bose', body: 'Any update?')]));
      });
      await tester.enterText(find.widgetWithText(TextField, 'Message to the school'), 'Thank you, any news?');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await _settle(tester);
      expect(calls, 1);
      expect(find.text('Thank you, any news?'), findsOneWidget, reason: 'the text stays in the box after a failure');
      await tester.tap(find.text('Send'));
      await _settle(tester);
      expect(calls, 2);
      final bodies = api.requests.where((r) => r.method == 'POST' && r.path == '/complaints/$complaintId/replies').map((r) => r.body as Map).toList();
      expect(bodies[0]['clientId'], isNotEmpty);
      expect(bodies[1]['clientId'], bodies[0]['clientId'], reason: 'a retry must not post twice');
      expect(bodies[1]['body'], 'Thank you, any news?');
      // cleared, and the thread now holds only the answer's entries
      expect(find.text('We are looking into it.'), findsNothing);
      expect(find.text('Thank you, any news?'), findsNothing, reason: 'the box is empty again');
      expect(find.text('Any update?'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('an empty reply is refused before anything is sent', (tester) async {
      final api = await openMine(tester, mineDetail());
      await tester.tap(find.text('Send'));
      await tester.pump();
      expect(find.text('Write a message or attach a file.'), findsOneWidget);
      expect(api.count('POST', '/complaints/$complaintId/replies'), 0);
      await _leave(tester);
    });

    testWidgets('a complaint that is not available says so, without detail', (tester) async {
      _tall(tester);
      final api = _api()..on('GET /complaints/$complaintId', _problem(404, 'NOT_FOUND', 'Complaint not found'), status: 404);
      await _open(tester, api, _student(), const ComplaintDetailScreen(id: complaintId));
      expect(find.text('Complaint not available'), findsOneWidget);
      expect(find.textContaining('not available. It may have been removed'), findsOneWidget);
      await _leave(tester);
    });
  });

  group('a handler\'s complaint', () {
    Future<FakeApi> openHandler(WidgetTester tester, Map<String, dynamic> detail) async {
      _tall(tester);
      final api = _api(config: complaintConfig(canHandle: true), detail: detail)..on('GET /complaints/overview', complaintOverview());
      await _open(tester, api, _staff(), const ComplaintDetailScreen(id: complaintId));
      return api;
    }

    testWidgets('shows who raised it, the internal note and the next moves; internal notes are marked', (tester) async {
      await openHandler(tester, handlerDetail());
      expect(find.text('Ishaan Bose · Grade 6 A · GV2026001'), findsOneWidget);
      expect(find.text('The school in general'), findsOneWidget);
      expect(find.text('Normal'), findsWidgets, reason: 'the handler always sees the priority');
      expect(find.text('Internal note'), findsWidgets);
      expect(find.text('Spoke to the maths teacher.'), findsOneWidget);
      expect(find.textContaining('Assigned to Dr. Mehta'), findsOneWidget);
      expect(find.text('Acknowledge'), findsOneWidget);
      expect(find.text('Start review'), findsOneWidget);
      expect(find.text('Resolve'), findsOneWidget);
      expect(find.text('Escalate'), findsOneWidget);
      expect(find.text('Reply to the family'), findsWidgets);
      await _leave(tester);
    });

    testWidgets('a complaint about a teacher tells the handler that teacher cannot see it', (tester) async {
      await openHandler(tester, handlerDetail(about: {'staffId': staffRaoId, 'name': 'Mrs. Rao', 'designation': 'Class teacher'}));
      expect(find.text('Mrs. Rao, Class teacher'), findsOneWidget);
      expect(find.text('Mrs. Rao cannot see this complaint, its replies or notes.'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('acknowledging patches the status; resolving sends the message to the family', (tester) async {
      final api = await openHandler(tester, handlerDetail());
      api.on('PATCH /complaints/$complaintId', handlerDetail(status: 'acknowledged'));
      await tester.tap(find.text('Acknowledge'));
      await _settle(tester);
      expect(api.find('PATCH', '/complaints/$complaintId')!.body, {'status': 'acknowledged'});
      expect(find.text('Acknowledged'), findsWidgets);
      await tester.tap(find.text('Resolve'));
      await _settle(tester);
      expect(find.text('Mark as resolved'), findsWidgets);
      await tester.enterText(find.widgetWithText(TextField, 'Message to the family (optional)'), 'We have spoken to the teacher.');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Mark as resolved'));
      await _settle(tester);
      expect(api.find('PATCH', '/complaints/$complaintId')!.body, {'status': 'resolved', 'message': 'We have spoken to the teacher.'});
      await _leave(tester);
    });

    testWidgets('priority and "handled by" are changed from a chooser', (tester) async {
      final api = await openHandler(tester, handlerDetail());
      api.on('PATCH /complaints/$complaintId', handlerDetail());
      await tester.tap(find.text('Priority'));
      await _settle(tester);
      await tester.tap(find.text('Urgent'));
      await _settle(tester);
      expect(api.find('PATCH', '/complaints/$complaintId')!.body, {'priority': 'urgent'});
      await tester.tap(find.text('Handled by').last);
      await _settle(tester);
      await tester.tap(find.text('Nobody yet'));
      await _settle(tester);
      expect(api.find('PATCH', '/complaints/$complaintId')!.body, {'assigneeId': null});
      await tester.tap(find.text('Handled by').last);
      await _settle(tester);
      await tester.tap(find.text('Ms. Kapoor'));
      await _settle(tester);
      expect(api.find('PATCH', '/complaints/$complaintId')!.body, {'assigneeId': 'u-admin'});
      await _leave(tester);
    });

    testWidgets('an internal note goes to /notes and says the family cannot see it; a reply goes to /replies', (tester) async {
      final api = await openHandler(tester, handlerDetail());
      api
        ..on('POST /complaints/$complaintId/notes', handlerDetail(), status: 201)
        ..on('POST /complaints/$complaintId/replies', handlerDetail(), status: 201);
      await tester.tap(find.widgetWithText(AppChip, 'Internal note'));
      await _settle(tester);
      expect(find.text('Only handlers see internal notes. The family and the staff member concerned never do.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Internal note'), 'Call the parent tomorrow.');
      await tester.pump();
      await tester.tap(find.text('Save note'));
      await _settle(tester);
      expect((api.find('POST', '/complaints/$complaintId/notes')!.body as Map)['body'], 'Call the parent tomorrow.');
      expect(api.count('POST', '/complaints/$complaintId/replies'), 0);
      await tester.tap(find.widgetWithText(AppChip, 'Reply to the family'));
      await _settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Reply to the family'), 'We are on it.');
      await tester.pump();
      await tester.tap(find.text('Send reply'));
      await _settle(tester);
      expect((api.find('POST', '/complaints/$complaintId/replies')!.body as Map)['body'], 'We are on it.');
      await _leave(tester);
    });

    testWidgets('a closed complaint has no handling controls', (tester) async {
      await openHandler(tester, handlerDetail(status: 'closed'));
      expect(find.text('Acknowledge'), findsNothing);
      expect(find.text('Handle'), findsNothing);
      expect(find.textContaining('This complaint is closed'), findsOneWidget);
      expect(find.text('Save note'), findsNothing);
      await _leave(tester);
    });
  });

  group('the handler queue', () {
    FakeApi queueApi() => _api(config: complaintConfig(canHandle: true))
      ..on('GET /complaints/overview', complaintOverview())
      ..onFn('GET /complaints/queue', (r) => (200, cursorOf([handlerItem(overdue: r.query['overdue'] == 'true' ? 'first_response' : null), handlerItem(id: 'c2', status: 'in_review', priority: 'urgent', assigned: true, raisedBy: 'Asha Nair')])));

    testWidgets('a handler sees the counts, the filters and every complaint with its badges; Acknowledge is one tap', (tester) async {
      _tall(tester);
      final api = queueApi()..on('PATCH /complaints/$complaintId', handlerDetail(status: 'acknowledged'));
      await _open(tester, api, _staff(), const ComplaintQueueScreen());
      expect(find.text('Complaints'), findsOneWidget);
      expect(find.text('Open'), findsWidgets);
      expect(find.text('6'), findsOneWidget);
      expect(find.text('Not assigned'), findsWidgets);
      expect(find.text('Overdue'), findsWidgets);
      expect(find.text('Urgent'), findsWidgets);
      expect(find.text('Ishaan Bose · Grade 6 A  ·  C-2026-0007'), findsOneWidget);
      expect(find.text('Asha Nair · Grade 6 A  ·  C-2026-0007'), findsOneWidget);
      expect(find.text('With Dr. Mehta'), findsNothing, reason: 'it is in the second line with the category');
      expect(find.textContaining('With Dr. Mehta'), findsOneWidget);
      expect(find.textContaining('First reply in 5.5 h'), findsOneWidget);
      expect(api.find('GET', '/complaints/queue')!.query['status'], 'active');
      // only the open one can be acknowledged from the list
      expect(find.text('Acknowledge'), findsOneWidget);
      await tester.tap(find.text('Acknowledge'));
      await _settle(tester);
      expect(api.find('PATCH', '/complaints/$complaintId')!.body, {'status': 'acknowledged'});
      await _leave(tester);
    });

    testWidgets('the Overdue card filters the queue (a fresh request with overdue=true) and shows the late badge', (tester) async {
      _tall(tester);
      final api = queueApi();
      await _open(tester, api, _staff(), const ComplaintQueueScreen());
      expect(find.textContaining('Reply overdue'), findsNothing);
      await tester.tap(find.text('Overdue').first);
      await _settle(tester);
      expect(api.find('GET', '/complaints/queue')!.query['overdue'], 'true');
      expect(find.textContaining('Reply overdue'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('typing in the search box asks for it; the status chips switch the list', (tester) async {
      _tall(tester);
      final api = queueApi();
      await _open(tester, api, _staff(), const ComplaintQueueScreen());
      await tester.enterText(find.byType(TextField).first, 'C-2026-0007');
      await tester.pump(const Duration(milliseconds: 500));
      await _settle(tester);
      expect(api.find('GET', '/complaints/queue')!.query['q'], 'C-2026-0007');
      expect(find.text('C-2026-0007'), findsWidgets, reason: 'the box keeps its text while the list reloads');
      await tester.tap(find.text('Resolved and closed'));
      await _settle(tester);
      expect(api.find('GET', '/complaints/queue')!.query['status'], 'done');
      await _leave(tester);
    });

    testWidgets('without complaints:manage at school scope the queue is closed: no access and no request', (tester) async {
      for (final me in [_staff(manage: 'assigned', experience: 'teacher'), _staff(manage: '', experience: 'teacher'), _student()]) {
        _tall(tester);
        final api = queueApi();
        await _open(tester, api, me, const ComplaintQueueScreen());
        expect(find.text('No access'), findsOneWidget, reason: '${me.experience.name} ${me.scopeOf('complaints:manage')}');
        expect(api.requests.where((r) => r.path.startsWith('/complaints/queue') || r.path == '/complaints/overview'), isEmpty);
        await _leave(tester);
      }
    });

    testWidgets('an empty queue says nothing is waiting', (tester) async {
      _tall(tester);
      final api = queueApi()..on('GET /complaints/queue', cursorOf([]));
      await _open(tester, api, _staff(), const ComplaintQueueScreen());
      expect(find.text('Nothing is waiting for you'), findsOneWidget);
      await _leave(tester);
    });
  });
}
