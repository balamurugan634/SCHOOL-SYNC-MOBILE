import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/util/format.dart';
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/attendance/attendance_screen.dart';
import 'package:schoolsync/features/dashboard/parent_home_screen.dart';
import 'package:schoolsync/features/dashboard/student_home_screen.dart';
import 'package:schoolsync/features/exams/exams_screen.dart';
import 'package:schoolsync/features/exams/report_card_screen.dart';
import 'package:schoolsync/features/exams/results_screen.dart';
import 'package:schoolsync/features/homework/homework_detail_screen.dart';
import 'package:schoolsync/features/homework/homework_list_screen.dart';
import 'package:schoolsync/features/leave/leave_form_screen.dart';
import 'package:schoolsync/features/leave/leave_screen.dart';
import 'package:schoolsync/features/learner/learner_hub_screens.dart';
import 'package:schoolsync/features/learning/materials_screen.dart';
import 'package:schoolsync/features/learning/syllabus_screen.dart';
import 'package:schoolsync/features/schedule/calendar_screen.dart';
import 'package:schoolsync/features/tasks/tasks_screen.dart';

import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

/// Renders the student / parent screens of the mobile refresh to PNG straight from widget tests (real theme, real fonts, recorded
/// demo-school responses, no emulator). It is for looking at the pictures when you change a learner screen.
///
/// Not part of the normal test run:
///
///     REDESIGN_GALLERY=1 flutter test test/redesign_learner_gallery_test.dart
///     (optional) REDESIGN_GALLERY_OUT=/some/folder     default build/redesign-learner-gallery
///
/// Every screen is 390 px wide in light and dark (`student-home-light.png`, `student-home-dark.png`); a few also at 200 % text.
final String? _skip = Platform.environment['REDESIGN_GALLERY'] == '1' ? null : 'Set REDESIGN_GALLERY=1 to render the learner gallery.';
final String _out = Platform.environment['REDESIGN_GALLERY_OUT'] ?? 'build/redesign-learner-gallery';

final double _width = double.parse(Platform.environment['GALLERY_WIDTH'] ?? '390');
final bool _fit = Platform.environment['GALLERY_FIT'] == '1';
const double _ratio = 2;

/// Friday 23 October 2026, 10:35: the first lessons and the break are over, one is on, the next is coming.
final DateTime _now = DateTime(2026, 10, 23, 10, 35);

Json _copy(Object? v) => (jsonDecode(jsonEncode(v)) as Map).cast<String, dynamic>();

void _atTen(Json timetable) {
  timetable['now'] = '10:35';
  for (final e in (timetable['entries'] as List).cast<Map<String, dynamic>>()) {
    final start = e['startTime'] as String, end = e['endTime'] as String;
    e['state'] = end.compareTo('10:35') <= 0 ? 'past' : (start.compareTo('10:35') <= 0 ? 'current' : 'upcoming');
  }
}

/// Real homework items still to do, due over the next days.
Json _homeworkSnapshot() {
  final all = ((fixture('homework_list') as Json)['data'] as List).cast<Map<String, dynamic>>();
  final due = <String, DateTime>{'Computer Science': DateTime(2026, 10, 23, 17), 'Physical Education': DateTime(2026, 10, 24, 17), 'English': DateTime(2026, 10, 27, 17)};
  final items = <Json>[];
  for (final e in due.entries) {
    final h = _copy(all.firstWhere((x) => x['subjectName'] == e.key, orElse: () => all.first));
    h['subjectName'] = e.key;
    h['dueAt'] = e.value.toUtc().toIso8601String();
    h['learner'] = {'status': 'pending', 'submission': null};
    items.add(h);
  }
  return {'pendingCount': items.length, 'overdueCount': 0, 'items': items};
}

Json _studentDashboard() {
  final d = _copy(fixture('dashboard_student'));
  _atTen(d['timetable'] as Json);
  d['homework'] = _homeworkSnapshot();
  d['attendanceToday'] = 'present';
  return d;
}

Json _parentDashboard(String? studentId) {
  final d = _copy(fixture('dashboard_parent'));
  final child = d['child'] as Json;
  _atTen(child['timetable'] as Json);
  child['homework'] = _homeworkSnapshot();
  child['attendanceToday'] = 'present';
  (d['fees'] as Json)
    ..['outstandingMinor'] = 1560000
    ..['overdueCount'] = 0;
  final first = (d['children'] as List).first as Map<String, dynamic>;
  final second = _copy(first);
  (second['student'] as Json)
    ..['id'] = 'child-2'
    ..['name'] = 'Ananya Bose'
    ..['grade'] = 'Grade 3'
    ..['section'] = 'B';
  second['attendancePercentage'] = 91.0;
  second['outstandingMinor'] = 0;
  d['children'] = [first, second];
  if (studentId == 'child-2') {
    (child['student'] as Json)
      ..['id'] = 'child-2'
      ..['name'] = 'Ananya Bose';
    d['selectedStudentId'] = 'child-2';
  }
  return d;
}

Me _parentWithTwoChildren() {
  final raw = _copy((jsonDecode(File('test/fixtures/me_parent.json').readAsStringSync()) as Map));
  final kids = ((raw['profile'] as Json)['children'] as List).cast<Map<String, dynamic>>();
  final second = _copy(kids.first)
    ..['studentId'] = 'child-2'
    ..['name'] = 'Ananya Bose'
    ..['grade'] = 'Grade 3'
    ..['section'] = 'B';
  kids.add(second);
  return Me.fromJson(raw);
}

(int, Object?) _serve(Recorded r) {
  if (r.method == 'GET') {
    if (r.path == '/dashboard/student') return (200, _studentDashboard());
    if (r.path == '/dashboard/parent') return (200, _parentDashboard(r.query['studentId'] as String?));
    if (r.path == '/leave') {
      return (
        200,
        {
          'data': [
            {
              'id': 'l1',
              'studentName': 'Ishaan Bose',
              'leaveType': 'sick',
              'fromDate': '2026-10-26',
              'toDate': '2026-10-27',
              'days': 2,
              'reason': 'Fever and a doctor visit.',
              'status': 'pending',
              'canCancel': true,
            },
            {
              'id': 'l2',
              'studentName': 'Ishaan Bose',
              'leaveType': 'family',
              'fromDate': '2026-09-12',
              'toDate': '2026-09-12',
              'days': 1,
              'reason': 'Family function out of town.',
              'status': 'approved',
              'canCancel': false,
              'decidedByName': 'Class teacher',
              'decisionNote': 'Approved. Please catch up on the notes.',
            },
          ],
          'meta': {'page': 1, 'pageSize': 30, 'total': 2, 'totalPages': 1},
        },
      );
    }
  }
  return serveFixtures(r);
}

class _Case {
  const _Case(this.name, this.build, {this.parent = false, this.height = 1500, this.textToo = false});
  final String name;
  final Widget Function() build;
  final bool parent;
  final double height;
  final bool textToo;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 18; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _render(WidgetTester tester, _Case c, String suffix, {required Brightness brightness, double textScale = 1}) async {
  final h = c.height * (textScale > 1 ? 1.6 : 1);
  tester.view.physicalSize = Size(_width * _ratio, h * _ratio);
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  final api = FakeApi()..fallback = _serve;
  final me = c.parent ? _parentWithTwoChildren() : loadMe('student');
  await tester.pumpWidget(
    await appAround(
      api,
      me,
      RepaintBoundary(
        key: key,
        child: Builder(
          builder: (context) => ColoredBox(color: context.tokens.bg, child: c.build()),
        ),
      ),
      textScale: textScale,
      brightness: brightness,
      fit: _fit,
    ),
  );
  await _settle(tester);
  expect(tester.takeException(), isNull, reason: '${c.name} $suffix');
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  Directory(_out).createSync(recursive: true);
  File('$_out/${c.name}-$suffix.png').writeAsBytesSync(bytes!);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final realNow = appNow;

  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    appNow = () => _now;
  });
  tearDownAll(() => appNow = realNow);

  final cases = <_Case>[
    _Case('student-home', () => const StudentHomeScreen(), height: 1750, textToo: true),
    _Case('parent-home', () => const ParentHomeScreen(), parent: true, height: 2100, textToo: true),
    _Case('academics-student', () => const LearningScreen(), height: 1100, textToo: true),
    _Case('academics-parent', () => const ParentAcademicsScreen(), parent: true, height: 1100),
    _Case('attendance', () => const AttendanceScreen(), height: 1500, textToo: true),
    _Case('homework', () => const HomeworkListScreen(), height: 1200, textToo: true),
    _Case('homework-detail', () => const HomeworkDetailScreen(homeworkId: 'h1'), height: 1300),
    _Case('exams', () => const ExamsScreen(), height: 900),
    _Case('results', () => const ResultsScreen(), height: 1100, textToo: true),
    _Case('report-card', () => const ReportCardScreen(examId: 'e1'), height: 1700),
    _Case('leave', () => const LeaveScreen(), height: 900),
    _Case('leave-form', () => const LeaveFormScreen(), height: 900),
    _Case('tasks', () => const TasksScreen(embedded: false), height: 900),
    _Case('materials', () => const MaterialsScreen(), height: 900),
    _Case('syllabus', () => const SyllabusScreen(), height: 1000),
    _Case('timetable', () => const CalendarScreen(initialTimetable: true), height: 1000),
    _Case('calendar', () => const CalendarScreen(), height: 1300),
  ];

  for (final c in cases) {
    testWidgets('${c.name} light', (tester) => _render(tester, c, 'light', brightness: Brightness.light), skip: _skip != null);
    testWidgets('${c.name} dark', (tester) => _render(tester, c, 'dark', brightness: Brightness.dark), skip: _skip != null);
    if (c.textToo) testWidgets('${c.name} text200', (tester) => _render(tester, c, 'text200', brightness: Brightness.light, textScale: 2), skip: _skip != null);
  }
}
