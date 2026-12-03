import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/util/external_launcher.dart';
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/birthdays.dart';
import 'package:schoolsync/data/models/materials.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/notifications.dart';
import 'package:schoolsync/data/models/schedule.dart';
import 'package:schoolsync/data/models/staff/teaching.dart';
import 'package:schoolsync/data/repositories/files_repository.dart';
import 'package:schoolsync/data/repositories/materials_repository.dart';
import 'package:schoolsync/features/birthdays/birthdays_card.dart';
import 'package:schoolsync/features/chat/chat_thread_screen.dart';
import 'package:schoolsync/features/documents/documents_screen.dart';
import 'package:schoolsync/features/events/event_detail_screen.dart';
import 'package:schoolsync/features/learning/material_detail_screen.dart';
import 'package:schoolsync/features/learning/materials_screen.dart';
import 'package:schoolsync/features/management/home/management_home_screen.dart';
import 'package:schoolsync/features/meetings/meetings_screen.dart' as family;
import 'package:schoolsync/features/notifications/notifications_providers.dart';
import 'package:schoolsync/features/notifications/notifications_screen.dart';
import 'package:schoolsync/features/schedule/calendar_screen.dart';
import 'package:schoolsync/features/teacher/home/teacher_home_screen.dart';
import 'package:schoolsync/features/teacher/more/timetable_screen.dart';
import 'package:schoolsync/features/workspace/meetings/meetings_screen.dart' as staff;
import 'package:schoolsync/router/routes_shared_list.dart';

import 'support/fake_api.dart';
import 'support/feature_fixtures.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';
import 'support/routed_harness.dart';

class _Launcher implements ExternalLauncher {
  final opened = <Uri>[];
  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}

class _Files extends FilesRepository {
  _Files(super.api);
  final opened = <String>[];
  @override
  Future<void> openFileId(String fileId, {String name = 'file'}) async => opened.add('$fileId:$name');
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

Object? _file(String path) => jsonDecode(File(path).readAsStringSync());

Me _parentWithTwoChildren() {
  final raw = jsonDecode(File('test/fixtures/me_parent.json').readAsStringSync()) as Map<String, dynamic>;
  final kids = (raw['profile'] as Map)['children'] as List;
  kids.add({...(kids.first as Map).cast<String, dynamic>(), 'studentId': 'child-2', 'name': 'Diya Bose'});
  return Me.fromJson(raw);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  group('study materials shared with selected students', () {
    test('new fields: audience, shared with me, recipient count', () {
      final m = StudyMaterial.fromJson(material());
      expect(m.audience, 'students');
      expect(m.forSelectedStudents, isTrue);
      expect(m.sharedWithMe, isTrue);
      expect(m.audienceLabel(), 'Shared with you');
      expect(m.audienceLabel(firstName: 'Ishaan'), 'Shared with Ishaan');
      final section = StudyMaterial.fromJson(material(audience: 'section', sharedWithMe: false));
      expect(section.audienceLabel(), 'Class Grade 6 A');
      final grade = StudyMaterial.fromJson({...material(audience: 'grade', sharedWithMe: false), 'sectionName': null});
      expect(grade.audienceLabel(), 'Whole grade: Grade 6');
      expect(StudyMaterial.fromJson(material(recipientCount: 3)).recipientCount, 3);
    });

    test('an older server without the new fields still parses and shows no audience', () {
      final m = StudyMaterial.fromJson({'id': 'x', 'title': 'Notes', 'subjectName': 'Maths', 'audience': 7, 'sharedWithMe': 'yes', 'recipientCount': null});
      expect(m.sharedWithMe, isFalse);
      expect(m.recipientCount, 0);
      expect(m.audienceLabel(), isNull);
      for (final j in <Object?>[<String, dynamic>{}, {'recipients': 'nope'}]) {
        expect(StudyMaterial.fromJson(jsonMap(j)).forSelectedStudents, isFalse);
      }
    });

    test('the detail request names the child for a parent', () async {
      final api = FakeApi()..on('GET /materials/mat1', material());
      final repo = MaterialsRepository(clientFor(api));
      expect((await repo.material('mat1', studentId: childId)).id, 'mat1');
      expect(api.requests.last.query, {'studentId': childId});
      await repo.material('mat1');
      expect(api.requests.last.query, isEmpty);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('the list shows the "Shared with you" badge and who a material is for at ${(scale * 100).round()}% text', (tester) async {
        _phone(tester);
        final api = FakeApi()
          ..on('GET /materials', {
            'data': [material(), {...material(id: 'mat2', audience: 'section', sharedWithMe: false, fileId: null, url: 'https://example.org/notes'), 'title': 'Class notes'}],
            'meta': {'page': 1, 'pageSize': 30, 'total': 2, 'totalPages': 1},
          });
        await tester.pumpWidget(await appAround(api, loadMe('student'), const MaterialsScreen(), textScale: scale));
        await _settle(tester);
        expect(find.text('Shared with you'), findsOneWidget);
        expect(find.textContaining('Class Grade 6 A'), findsOneWidget);
        expect(find.text('Fractions practice sheet'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _leave(tester);
      });
    }

    testWidgets('tapping a material shared with the student opens its file through the authenticated download', (tester) async {
      _phone(tester);
      final api = FakeApi()..on('GET /materials', {'data': [material()], 'meta': {'page': 1, 'pageSize': 30, 'total': 1, 'totalPages': 1}});
      late _Files files;
      await tester.pumpWidget(await appAround(api, loadMe('student'), const MaterialsScreen(), overrides: [filesRepositoryProvider.overrideWith((ref) => files = _Files(ref.watch(apiClientProvider)))]));
      await _settle(tester);
      await tester.tap(find.text('Fractions practice sheet'));
      await _settle(tester);
      expect(files.opened, ['f1:Fractions practice sheet']);
      await _leave(tester);
    });

    testWidgets('a parent\'s list names the child ("Shared with Ishaan")', (tester) async {
      _phone(tester);
      final api = FakeApi()..on('GET /materials', {'data': [material()], 'meta': {'page': 1, 'pageSize': 30, 'total': 1, 'totalPages': 1}});
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const MaterialsScreen()));
      await _settle(tester);
      expect(find.text('Shared with Ishaan'), findsOneWidget);
      expect(api.find('GET', '/materials')!.query['studentId'], childId);
      await _leave(tester);
    });

    testWidgets('the detail screen (notification target) shows the badge and opens the file; a link opens as a link', (tester) async {
      _phone(tester);
      final api = FakeApi()..on('GET /materials/mat1', material());
      late _Files files;
      await tester.pumpWidget(await appAround(api, loadMe('student'), const MaterialDetailScreen(materialId: 'mat1'), overrides: [filesRepositoryProvider.overrideWith((ref) => files = _Files(ref.watch(apiClientProvider)))]));
      await _settle(tester);
      expect(find.text('Fractions practice sheet'), findsOneWidget);
      expect(find.text('Shared with you'), findsWidgets);
      expect(find.text('Do questions 1 to 10.'), findsOneWidget);
      expect(find.textContaining('Rajesh Kulkarni'), findsOneWidget, reason: 'author, in the line under the title');
      await tester.tap(find.text('Open file'));
      await _settle(tester);
      expect(files.opened, ['f1:Fractions practice sheet']);
      await _leave(tester);
    });

    testWidgets('a parent with two children: the material is found for whichever child it was shared with', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..onFn('GET /materials/mat1', (r) => r.query['studentId'] == 'child-2' ? (200, material()) : (404, {'title': 'Not found', 'code': 'NOT_FOUND', 'status': 404}));
      await tester.pumpWidget(await appAround(api, _parentWithTwoChildren(), const MaterialDetailScreen(materialId: 'mat1')));
      await _settle(tester);
      expect(api.requests.map((r) => r.query['studentId']), [childId, 'child-2'], reason: 'the selected child first, then the other');
      expect(find.text('Fractions practice sheet'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('a material that was not shared with this family is "not found"', (tester) async {
      _phone(tester);
      final api = FakeApi()..on('GET /materials/mat1', {'title': 'Not found', 'code': 'NOT_FOUND', 'status': 404}, status: 404);
      await tester.pumpWidget(await appAround(api, loadMe('student'), const MaterialDetailScreen(materialId: 'mat1')));
      await _settle(tester);
      expect(find.text('Not found'), findsOneWidget);
      await _leave(tester);
    });
  });

  group('birthdays', () {
    test('month and day only; no year of birth is read even if one is sent', () {
      final r = BirthdaysResponse.fromJson({
        ...birthdays(),
        'data': [
          {'id': 'student:1', 'kind': 'student', 'name': 'Aarav Sharma', 'date': '2026-11-06', 'month': 11, 'day': 6, 'isToday': true, 'label': 'Grade 6 A', 'dob': '2012-03-12', 'age': 14},
        ],
      });
      expect(r.enabled, isTrue);
      expect(r.items.single.month, 11);
      expect(r.items.single.day, 6);
      expect(r.items.single.isToday, isTrue);
      expect(r.items.single.isStudent, isTrue);
      expect(r.items.single.label, 'Grade 6 A');
      expect(r.from, DateTime(2026, 11, 6));
    });

    test('junk and disabled responses parse to an empty, disabled list', () {
      for (final j in <Object?>[null, 'x', <Object>[], <String, dynamic>{}, {'enabled': false, 'data': 'no'}]) {
        final r = BirthdaysResponse.fromJson(j);
        expect(r.enabled, isFalse);
        expect(r.items, isEmpty);
      }
      expect(Birthday.fromJson({'name': 'A', 'month': 2, 'day': 29}).day, 29, reason: 'a Feb 29 birthday without a date still reads');
    });

    testWidgets('the card lists this week\'s birthdays, with Today marked, at 100% and 200% text', (tester) async {
      _phone(tester);
      for (final scale in [1.0, 2.0]) {
        final api = FakeApi()..on('GET /birthdays', birthdays());
        await tester.pumpWidget(await appAround(api, loadMe('teacher'), const SingleChildScrollView(child: BirthdaysCard()), textScale: scale));
        await _settle(tester);
        expect(find.text('Birthdays this week'), findsOneWidget);
        expect(find.text('Aarav Sharma'), findsOneWidget);
        expect(find.text('Today'), findsOneWidget);
        expect(find.text('Rajesh Kulkarni'), findsOneWidget);
        expect(find.text('Mathematics Teacher'), findsOneWidget);
        expect(api.find('GET', '/birthdays')!.query, {'days': 7});
        expect(tester.takeException(), isNull);
        await _leave(tester);
      }
    });

    testWidgets('more than five: the rest is behind "Show more"', (tester) async {
      _phone(tester);
      final many = [for (var i = 0; i < 8; i++) {'id': 'student:$i', 'kind': 'student', 'name': 'Student $i', 'date': '2026-11-0${i + 1}', 'month': 11, 'day': i + 1, 'isToday': false, 'label': 'Grade 6 A', 'sectionId': null}];
      final api = FakeApi()..on('GET /birthdays', birthdays(items: many));
      await tester.pumpWidget(await appAround(api, loadMe('teacher'), const SingleChildScrollView(child: BirthdaysCard())));
      await _settle(tester);
      expect(find.text('Student 4'), findsOneWidget);
      expect(find.text('Student 5'), findsNothing);
      await tester.tap(find.text('Show 3 more'));
      await tester.pump();
      expect(find.text('Student 7'), findsOneWidget);
      expect(find.text('Show fewer'), findsOneWidget);
      await _leave(tester);
    });

    for (final c in <(String, int, Object?)>[('empty', 200, {'from': '2026-11-06', 'to': '2026-11-12', 'enabled': true, 'data': <Object>[]}), ('switched off by the school', 200, {'from': '2026-11-06', 'to': '2026-11-12', 'enabled': false, 'data': <Object>[]}), ('forbidden', 403, {'title': 'Forbidden', 'code': 'FORBIDDEN', 'status': 403}), ('server error', 500, {'title': 'x', 'code': 'INTERNAL', 'status': 500})]) {
      testWidgets('the card is simply not there when ${c.$1}', (tester) async {
        _phone(tester);
        final api = FakeApi()..on('GET /birthdays', c.$3, status: c.$2);
        await tester.pumpWidget(await appAround(api, loadMe('teacher'), const SingleChildScrollView(child: BirthdaysCard())));
        await _settle(tester);
        expect(find.text('Birthdays this week'), findsNothing);
        expect(find.byType(ErrorState), findsNothing);
        expect(tester.takeException(), isNull);
        await _leave(tester);
      });
    }

    testWidgets('teacher home shows the card after the dashboard, and stays whole without it', (tester) async {
      _phone(tester);
      final dash = _file('test/fixtures/staff/teacher_dashboard.json');
      final api = FakeApi()
        ..on('GET /dashboard/teacher', dash)
        ..on('GET /birthdays', birthdays());
      await tester.pumpWidget(await appAround(api, loadMe('teacher'), const TeacherHomeScreen()));
      await _settle(tester);
      await tester.scrollUntilVisible(find.text('Birthdays this week'), 400, scrollable: find.byType(Scrollable).first);
      expect(find.text('Birthdays this week'), findsOneWidget);
      await _leave(tester);

      final noBirthdays = FakeApi()..on('GET /dashboard/teacher', dash);
      await tester.pumpWidget(await appAround(noBirthdays, loadMe('teacher'), const TeacherHomeScreen()));
      await _settle(tester);
      expect(find.text('Birthdays this week'), findsNothing);
      expect(find.byType(ErrorState), findsNothing, reason: 'a 404 on /birthdays never breaks the home');
      await _leave(tester);
    });

    testWidgets('management home shows it too', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /dashboard/management', _file('test/fixtures/staff/mgmt_dashboard_principal.json'))
        ..on('GET /birthdays', birthdays());
      await tester.pumpWidget(await appAround(api, loadMe('principal'), const ManagementHomeScreen()));
      await _settle(tester);
      await tester.scrollUntilVisible(find.text('Birthdays this week'), 400, scrollable: find.byType(Scrollable).first);
      expect(find.text('Birthdays this week'), findsOneWidget);
      await _leave(tester);
    });
  });

  group('calendar and timetable', () {
    test('a staff calendar item of kind birthday has its own kind (no crash on kinds we do not know)', () {
      final c = CalendarItem.fromJson({'id': 'birthday:student:1:2026-11-06', 'kind': 'birthday', 'title': 'Aarav’s birthday', 'subtitle': 'Grade 6 A', 'date': '2026-11-06', 'endDate': '2026-11-06', 'allDay': true, 'entityId': '1', 'studentId': null});
      expect(c.kind, CalendarKind.birthday);
      expect(c.kind.label, 'Birthday');
      expect(CalendarItem.fromJson({'kind': 'something_new', 'date': '2026-11-06'}).kind, CalendarKind.other);
    });

    testWidgets('a teacher\'s calendar has no Timetable switch and filters birthdays', (tester) async {
      _phone(tester);
      final api = FakeApi()
        ..on('GET /calendar', {
          'data': [
            {'id': 'b1', 'kind': 'birthday', 'title': 'Aarav’s birthday', 'subtitle': 'Grade 6 A', 'date': _today(), 'endDate': _today(), 'allDay': true},
            {'id': 'e1', 'kind': 'event', 'title': 'Sports day', 'date': _today(), 'endDate': _today(), 'allDay': true},
          ],
        });
      await tester.pumpWidget(await appAround(api, loadMe('teacher'), const CalendarScreen(agendaOnly: true)));
      await _settle(tester);
      expect(find.text('Timetable'), findsNothing);
      // the filter strip scrolls sideways; the Birthdays chip is the last one
      await tester.drag(find.byType(FilterChips<CalendarKind?>), const Offset(-600, 0));
      await _settle(tester);
      expect(find.text('Birthdays'), findsOneWidget);
      await tester.tap(find.text('Birthdays'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // the list cross-fades to the filtered rows
      expect(find.text('Sports day'), findsNothing);
      expect(find.text('Aarav’s birthday'), findsOneWidget);
      await _leave(tester);
    });

    test('the teacher\'s day still parses (own, covering, covered) and ignores fields it does not know', () {
      final j = jsonMap(_file('test/fixtures/staff/timetable_me.json'));
      final entries = (j['entries'] as List).map((e) => {...(e as Map).cast<String, dynamic>(), 'someNewField': {'x': 1}}).toList();
      final day = TeacherDay.fromJson({...j, 'entries': entries, 'coverPlan': {'batch': 'b1'}});
      expect(day.entries.length, 3);
      final covered = day.entries.first;
      expect(covered.substituted, isTrue);
      expect(covered.originalTeacherName, 'Sunita Verma');
      expect(covered.substituteTeacherName, 'Rajesh Kulkarni');
      expect(covered.relation, 'covered');
      expect(covered.isFree, isTrue);
      expect(day.entries.last.relation, 'own');
      final covering = TeacherPeriod.fromJson({...entries.first, 'relation': 'covering'});
      expect(covering.isCovering, isTrue);
    });

    testWidgets('a cover notification opens the teacher\'s timetable on that date', (tester) async {
      _phone(tester);
      final api = FakeApi()..on('GET /timetable/me', _file('test/fixtures/staff/timetable_me.json'));
      await tester.pumpWidget(await appAround(api, loadMe('teacher'), TeacherTimetableScreen(initialDate: DateTime(2026, 11, 10))));
      await _settle(tester);
      expect(api.find('GET', '/timetable/me')!.query['date'], '2026-11-10');
      await _leave(tester);
    });
  });

  group('notification routes', () {
    test('every new notification type maps to a screen of the app', () {
      // chat.message, chat.report_resolved
      expect(mapServerRoute('/chat/threads/0198f6a0-aaaa'), '/chat/threads/0198f6a0-aaaa');
      // document.*
      expect(mapServerRoute('/documents'), '/documents');
      expect(mapServerRoute('/documents/requests'), '/documents/requests');
      // timetable.substitution
      expect(mapServerRoute('/timetable?date=2026-11-10'), '/timetable?date=2026-11-10');
      expect(mapServerRoute('/timetable'), '/timetable');
      // event.birthday, event.birthdays_today
      expect(mapServerRoute('/calendar'), '/calendar');
      // event.reminder, meeting.reminder, material.shared
      expect(mapServerRoute('/events/e-1'), '/events/e-1');
      expect(mapServerRoute('/meetings/m-1'), '/meetings/m-1');
      expect(mapServerRoute('/materials/mat-1'), '/materials/mat-1');
    });

    test('routes the app cannot show are ignored: the office queue, a bare chat path, a bad date', () {
      expect(mapServerRoute('/chat/reports'), isNull, reason: 'moderation is on the web');
      expect(mapServerRoute('/chat'), isNull);
      expect(mapServerRoute('/chat/threads/'), isNull);
      expect(mapServerRoute('/timetable?date=tomorrow'), '/timetable');
      expect(mapServerRoute('/timetable?date=2026-13-45'), '/timetable');
      expect(mapServerRoute('/timetable?date=2026-11-10&x=1'), '/timetable?date=2026-11-10');
      expect(mapServerRoute('https://evil.example/chat/threads/1'), isNull);
      expect(mapServerRoute('/admin/documents?tab=requests'), isNull);
    });

    test('the existing mapping is unchanged', () {
      expect(mapServerRoute('/homework/abc'), '/homework/abc');
      expect(mapServerRoute('/announcements/x?y=1'), '/announcements/x');
      expect(mapServerRoute('/tasks'), '/tab/1');
    });

    Future<GoRouter> mount(WidgetTester tester, Me me, FakeApi api) async {
      _phone(tester);
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, me, routes: sharedRoutes, onRouter: (r) => router = r));
      return router;
    }

    for (final role in ['parent', 'student']) {
      testWidgets('as a $role the deep links open the right screens', (tester) async {
        final api = FakeApi()
          ..on('GET /documents', pagedOf([]))
          ..on('GET /documents/requests', pagedOf([]))
          ..fallback = serveFixtures;
        final router = await mount(tester, loadMe(role), api);
        Future<void> go(String path) async {
          router.go(path);
          await _settle(tester);
        }

        await go('/chat/threads/$threadId');
        expect(find.byType(ChatThreadScreen), findsOneWidget);
        await go('/documents');
        expect(find.byType(DocumentsScreen), findsOneWidget);
        await go('/documents/requests');
        expect(find.byType(DocumentsScreen), findsOneWidget);
        expect(find.text('No requests yet'), findsOneWidget, reason: 'the requests tab is the one showing');
        await go('/materials/mat1');
        expect(find.byType(MaterialDetailScreen), findsOneWidget);
        await go('/events/e1');
        expect(find.byType(EventDetailScreen), findsOneWidget);
        await go('/calendar');
        expect(find.byType(CalendarScreen), findsOneWidget);
        expect(find.text('Timetable'), findsWidgets);
        await go('/timetable?date=2026-11-10');
        expect(find.byType(CalendarScreen), findsOneWidget);
        if (role == 'parent') {
          await go('/meetings/m1');
          expect(find.byType(family.MeetingsScreen), findsOneWidget);
        }
        await _leave(tester);
      });
    }

    testWidgets('as a teacher: cover opens the teacher timetable on the date, birthdays open the calendar, meetings the staff list', (tester) async {
      final api = FakeApi()
        ..on('GET /timetable/me', _file('test/fixtures/staff/timetable_me.json'))
        ..on('GET /calendar', {'data': <Object>[]});
      final router = await mount(tester, loadMe('teacher'), api);
      router.go('/timetable?date=2026-11-10');
      await _settle(tester);
      expect(find.byType(TeacherTimetableScreen), findsOneWidget);
      expect(api.requests.where((r) => r.path == '/timetable/me').last.query['date'], '2026-11-10');
      router.go('/calendar');
      await _settle(tester);
      expect(find.byType(CalendarScreen), findsOneWidget);
      expect(find.text('Timetable'), findsNothing, reason: 'staff do not get the learner timetable switch');
      router.go('/meetings/m1');
      await _settle(tester);
      expect(find.byType(staff.MeetingsScreen), findsOneWidget);
      await _leave(tester);
    });
  });

  group('reminders in the notification inbox', () {
    Map<String, dynamic> n(String id, String type, {String? joinUrl, String category = 'event', String route = '/events/e1'}) => {
      'id': id,
      'type': type,
      'category': category,
      'title': 'Tomorrow: Sports day',
      'body': 'Join online',
      'read': false,
      'data': {'route': route, 'eventId': 'e1', 'joinUrl': ?joinUrl},
      'createdAt': '2026-11-06T09:00:00.000Z',
    };

    test('the join link is read from data.joinUrl', () {
      expect(AppNotification.fromJson(n('1', 'event.reminder', joinUrl: 'https://meet.google.com/abc-defg-hij')).joinUrl, 'https://meet.google.com/abc-defg-hij');
      expect(AppNotification.fromJson(n('1', 'event.reminder')).joinUrl, isNull);
    });

    testWidgets('an event reminder with an https link offers Join online, which opens it outside the app', (tester) async {
      _phone(tester);
      final launcher = _Launcher();
      final api = FakeApi()
        ..on('GET /notifications', {
          'data': [
            n('1', 'event.reminder', joinUrl: 'https://meet.google.com/abc-defg-hij'),
            n('2', 'event.reminder', joinUrl: 'http://insecure.example/join'),
            n('3', 'meeting.reminder', joinUrl: 'javascript:alert(1)', category: 'meeting', route: '/meetings/m1'),
            n('4', 'chat.message', joinUrl: 'https://example.org/x', category: 'chat', route: '/chat/threads/t1'),
            n('5', 'event.birthday', category: 'event', route: '/calendar'),
          ],
          'nextCursor': null,
        })
        ..on('GET /notifications/unread-count', {'unread': 5});
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const NotificationsScreen(), textScale: 2, overrides: [externalLauncherProvider.overrideWithValue(launcher)]));
      await _settle(tester);
      expect(find.text('Join online'), findsOneWidget, reason: 'only the https link of a reminder');
      await tester.ensureVisible(find.text('Join online'));
      await _settle(tester);
      await tester.tap(find.text('Join online'));
      await _settle(tester);
      expect(launcher.opened.single.toString(), 'https://meet.google.com/abc-defg-hij');
      expect(tester.takeException(), isNull);
      await _leave(tester);
    });
  });
}

String _today() {
  final d = DateTime.now();
  return isoDay(d);
}
