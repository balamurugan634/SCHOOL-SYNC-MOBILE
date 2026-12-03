import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/attendance.dart';
import 'package:schoolsync/data/models/events.dart';
import 'package:schoolsync/data/models/schedule.dart';
import 'package:schoolsync/features/attendance/attendance_screen.dart';
import 'package:schoolsync/features/dashboard/dashboard_widgets.dart' show CalendarRow;
import 'package:schoolsync/features/events/events_screen.dart';
import 'package:schoolsync/features/schedule/calendar_screen.dart';

import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

/// The halves-mode attendance records of a student or parent, and the new `working_day` calendar / event kind
/// (plus kinds this app version has never heard of).

Json _record(String id, String date, String status, {Object? halves, String? remarks}) => {
  'id': id,
  'date': date,
  'status': status,
  'remarks': remarks,
  'sectionId': 'sec',
  'periodId': null,
  'periodName': null,
  'subjectName': null,
  'markedAt': '${date}T03:50:00.000Z',
  'correctionPending': false,
  'halves': halves,
};

Json _event(String kind, {int? follows, String id = 'e1', String title = 'Saturday classes'}) => {
  'id': id,
  'title': title,
  'description': null,
  'kind': kind,
  'status': 'published',
  'startDate': '2026-11-14',
  'endDate': '2026-11-14',
  'startTime': null,
  'endTime': null,
  'allDay': true,
  'followsWeekday': follows,
  'location': null,
  'registrationRequired': false,
  'consentRequired': false,
  'consentText': null,
  'registrationDeadline': null,
  'responseOpen': false,
  'children': <Object>[],
};

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

/// A 360 x 800 dp phone.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360 * 3, 800 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  group('attendance records in halves mode', () {
    test('halves parse per half; a half that is not marked, and a status this app does not know, read as not marked', () {
      final r = AttendanceRecord.fromJson(_record('r1', '2026-10-21', 'late', halves: {'first': 'present', 'second': 'late'}));
      expect(r.halves, (first: AttendanceStatus.present, second: AttendanceStatus.late));
      expect(r.halvesLabel, 'First half: Present · Second half: Late');

      final partly = AttendanceRecord.fromJson(_record('r2', '2026-10-21', 'present', halves: {'first': 'leave', 'second': null}));
      expect(partly.halvesLabel, 'First half: On leave · Second half: Not marked');
      final odd = AttendanceRecord.fromJson(_record('r3', '2026-10-21', 'present', halves: {'first': 'present', 'second': 'brand_new_status'}));
      expect(odd.halvesLabel, 'First half: Present · Second half: Not marked');
    });

    test('outside halves mode there are no halves (null, a missing field, or something that is not an object)', () {
      expect(AttendanceRecord.fromJson(_record('r1', '2026-10-21', 'present')).halves, isNull);
      expect(AttendanceRecord.fromJson(_record('r1', '2026-10-21', 'present')).halvesLabel, isNull);
      expect(AttendanceRecord.fromJson(Map<String, dynamic>.of(_record('r1', '2026-10-21', 'present'))..remove('halves')).halves, isNull);
      expect(AttendanceRecord.fromJson(_record('r1', '2026-10-21', 'present', halves: 'first')).halves, isNull);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('the history list shows a second line with both halves, and fits 360 dp at $scale text scale', (tester) async {
        _phone(tester);
        final api = FakeApi()
          ..fallback = (r) {
            if (r.method == 'GET' && RegExp(r'^/attendance/students/[^/]+/records$').hasMatch(r.path)) {
              return (
                200,
                {
                  'data': [
                    _record('r1', '2026-10-21', 'late', halves: {'first': 'present', 'second': 'late'}),
                    _record('r2', '2026-10-20', 'absent', halves: {'first': 'absent', 'second': 'absent'}, remarks: 'Fever and a very long remark that keeps going and going'),
                    _record('r3', '2026-10-19', 'present'),
                  ],
                  'nextCursor': null,
                },
              );
            }
            return serveFixtures(r);
          };
        await tester.pumpWidget(await appAround(api, loadMe('student'), const AttendanceScreen(), textScale: scale));
        await _settle(tester);
        await tester.tap(find.text('History'));
        await _settle(tester);

        expect(find.text('First half: Present · Second half: Late'), findsOneWidget);
        expect(find.text('First half: Absent · Second half: Absent'), findsOneWidget);
        expect(find.byKey(const ValueKey('record-halves')), findsNWidgets(2), reason: 'the record without halves has no second line');
        expect(tester.takeException(), isNull);
        await _leave(tester);
      });
    }
  });

  group('working_day: a school day on a normally-off weekday', () {
    test('the calendar feed knows it, and still falls back to Other for kinds it does not know', () {
      expect(CalendarKind.parse('working_day'), CalendarKind.workingDay);
      expect(CalendarKind.workingDay.label, 'Working day');
      final c = CalendarItem.fromJson({'id': 'e1', 'kind': 'working_day', 'title': 'Saturday classes', 'date': '2026-11-14', 'endDate': '2026-11-14', 'allDay': true, 'entityId': 'e1'});
      expect(c.kind, CalendarKind.workingDay);
      expect(CalendarItem.fromJson({'kind': 'a_kind_from_the_future', 'date': '2026-11-14'}).kind, CalendarKind.other);
      expect(CalendarKind.values.every((k) => k.label.isNotEmpty), isTrue);
    });

    test('an event parses followsWeekday (null = no lessons) and labels the lessons', () {
      final monday = SchoolEvent.fromJson(_event('working_day', follows: 1));
      expect((monday.kind, monday.kindLabel, monday.followsWeekday), ('working_day', 'Working day', 1));
      expect(monday.lessonsLabel, "Follows Monday's timetable");
      expect(SchoolEvent.fromJson(_event('working_day', follows: 7)).lessonsLabel, "Follows Sunday's timetable");
      expect(SchoolEvent.fromJson(_event('working_day')).lessonsLabel, 'No lessons');
      expect(SchoolEvent.fromJson(_event('working_day', follows: 9)).lessonsLabel, isNull, reason: 'a weekday this app does not know says nothing');
      expect(SchoolEvent.fromJson(_event('holiday', follows: 1)).lessonsLabel, isNull, reason: 'only a working day has lessons to describe');
      expect(SchoolEvent.fromJson({..._event('event'), 'followsWeekday': null}).followsWeekday, isNull);
      expect(SchoolEvent.fromJson(Map<String, dynamic>.of(_event('event'))..remove('followsWeekday')).followsWeekday, isNull, reason: 'an older server sends no such field');
    });

    test('an event kind this version has never heard of reads as Other', () {
      final e = SchoolEvent.fromJson(_event('a_kind_from_the_future'));
      expect(e.kindLabel, 'Other');
      expect(e.lessonsLabel, isNull);
    });

    testWidgets('an event card for a working day and for an unknown kind both render with their label', (tester) async {
      _phone(tester);
      final working = SchoolEvent.fromJson(_event('working_day', follows: 1));
      final unknown = SchoolEvent.fromJson(_event('a_kind_from_the_future', id: 'e2', title: 'Something new'));
      await tester.pumpWidget(await appAround(FakeApi(), loadMe('student'), Scaffold(body: ListView(children: [EventRow(working), EventRow(unknown)]))));
      await _settle(tester);
      expect(find.text('Working day'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      expect(find.text('Saturday classes'), findsOneWidget);
      expect(find.text('Something new'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _leave(tester);
    });

    testWidgets('the "Coming up" row says Working day, and a working day shows up in the calendar with its own filter', (tester) async {
      _phone(tester);
      final today = isoDay(DateTime.now());
      final item = CalendarItem.fromJson({'id': 'e1', 'kind': 'working_day', 'title': 'Saturday classes', 'date': today, 'endDate': today, 'allDay': true, 'entityId': 'e1'});
      await tester.pumpWidget(await appAround(FakeApi(), loadMe('student'), Scaffold(body: CalendarRow(item))));
      await _settle(tester);
      expect(find.text('Saturday classes'), findsOneWidget);
      expect(find.text('Working day'), findsOneWidget);
      await _leave(tester);

      final api = FakeApi()
        ..on('GET /calendar', {
          'data': [
            {'id': 'e1', 'kind': 'working_day', 'title': 'Saturday classes', 'date': today, 'endDate': today, 'allDay': true, 'entityId': 'e1'},
            {'id': 'e2', 'kind': 'event', 'title': 'Sports day', 'date': today, 'endDate': today, 'allDay': true},
            {'id': 'e3', 'kind': 'a_kind_from_the_future', 'title': 'Something new', 'date': today, 'endDate': today, 'allDay': true},
          ],
        });
      await tester.pumpWidget(await appAround(api, loadMe('student'), const CalendarScreen(agendaOnly: true)));
      await _settle(tester);
      expect(find.text('Saturday classes'), findsOneWidget);
      expect(find.text('Something new'), findsOneWidget, reason: 'an unknown kind is listed, as Other');
      expect(find.widgetWithText(AppChip, 'Working days'), findsOneWidget);
      await tester.tap(find.widgetWithText(AppChip, 'Working days'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Sports day'), findsNothing);
      expect(find.text('Something new'), findsNothing);
      expect(find.text('Saturday classes'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _leave(tester);
    });
  });
}
