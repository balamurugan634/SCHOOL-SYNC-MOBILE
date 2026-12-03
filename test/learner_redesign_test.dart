import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/util/format.dart';
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/attendance.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/features/attendance/attendance_screen.dart';
import 'package:schoolsync/features/dashboard/dashboard_widgets.dart' show HomeworkTile;
import 'package:schoolsync/features/dashboard/home_frame.dart';
import 'package:schoolsync/features/dashboard/parent_home_screen.dart';
import 'package:schoolsync/features/dashboard/student_home_screen.dart';
import 'package:schoolsync/features/dashboard/student_home_widgets.dart';
import 'package:schoolsync/features/homework/homework_list_screen.dart';
import 'package:schoolsync/features/learner/segmented.dart';

import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

/// The student / parent redesign: ring and counter values, the hero's now / next, the child switch cross-fade, the gliding segmented
/// switch and the tinted homework rows.

Json _copy(Object? v) => (jsonDecode(jsonEncode(v)) as Map).cast<String, dynamic>();

/// 10:35: the first lessons and the break are over, Hindi is on.
void _atTen(Json timetable) {
  timetable['now'] = '10:35';
  for (final e in (timetable['entries'] as List).cast<Map<String, dynamic>>()) {
    final start = e['startTime'] as String, end = e['endTime'] as String;
    e['state'] = end.compareTo('10:35') <= 0 ? 'past' : (start.compareTo('10:35') <= 0 ? 'current' : 'upcoming');
  }
}

Me _parentWithTwoChildren() {
  final raw = (jsonDecode(File('test/fixtures/me_parent.json').readAsStringSync()) as Map).cast<String, dynamic>();
  final kids = ((raw['profile'] as Json)['children'] as List).cast<Map<String, dynamic>>();
  kids.add(_copy(kids.first)
    ..['studentId'] = 'child-2'
    ..['name'] = 'Ananya Bose'
    ..['grade'] = 'Grade 3'
    ..['section'] = 'B');
  return Me.fromJson(raw);
}

(int, Object?) _serve(Recorded r) {
  if (r.method == 'GET' && r.path == '/dashboard/student') {
    final d = _copy(fixture('dashboard_student'));
    _atTen(d['timetable'] as Json);
    return (200, d);
  }
  if (r.method == 'GET' && r.path == '/dashboard/parent') {
    final d = _copy(fixture('dashboard_parent'));
    final child = d['child'] as Json;
    _atTen(child['timetable'] as Json);
    final first = (d['children'] as List).first as Map<String, dynamic>;
    final second = _copy(first);
    (second['student'] as Json)
      ..['id'] = 'child-2'
      ..['name'] = 'Ananya Bose';
    d['children'] = [first, second];
    if (r.query['studentId'] == 'child-2') {
      (child['student'] as Json)
        ..['id'] = 'child-2'
        ..['name'] = 'Ananya Bose';
      d['selectedStudentId'] = 'child-2';
    }
    return (200, d);
  }
  return serveFixtures(r);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  final realNow = appNow;
  setUp(() {
    appNow = () => DateTime(2026, 10, 23, 10, 35);
    PlayOnce.reset();
  });
  tearDown(() => appNow = realNow);

  void phone(WidgetTester tester, {double height = 2400}) {
    tester.view.physicalSize = Size(1080, height);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('the attendance ring sweeps to the percentage and its number counts up to it', (tester) async {
    phone(tester);
    const counts = AttendanceCounts(present: 33, absent: 2, late: 0, leave: 0, halfDay: 0, total: 35, percentage: 94.4);
    const summary = AttendanceSummary(studentId: 's', studentName: 'A', from: null, to: null, totals: counts, months: [], thresholdPercent: 75, isShort: false);
    await tester.pumpWidget(await appAround(FakeApi(), loadMe('student'), const AttendanceRingTile(summary: summary, today: AttendanceStatus.present)));
    await tester.pump();
    final ring = tester.widget<AnimatedRing>(find.byType(AnimatedRing));
    expect(ring.value, closeTo(.944, .001));
    expect(find.text('0%'), findsOneWidget, reason: 'the counter starts at zero');
    await tester.pump(const Duration(milliseconds: 1000));
    expect(find.text('94%'), findsOneWidget);
    expect(find.text('Present today'), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('the student home leads with the lesson in progress, its live bar, today\'s schedule and the stat tiles', (tester) async {
    phone(tester, height: 3000);
    final api = FakeApi()..fallback = _serve;
    await tester.pumpWidget(await appAround(api, loadMe('student'), const StudentHomeScreen()));
    expect(find.byType(HomeSkeleton), findsOneWidget, reason: 'the skeleton shows while the dashboard loads');
    await _settle(tester);
    expect(find.byType(HomeSkeleton), findsNothing);
    expect(find.byType(HeroCard), findsOneWidget);
    expect(find.text('Happening now'), findsOneWidget);
    expect(find.text('In progress'), findsOneWidget);
    expect(find.byType(PulseDot), findsWidgets);
    expect(find.text('Today’s schedule'), findsOneWidget);
    expect(find.byType(AttendanceRingTile), findsOneWidget);
    expect(find.text('Homework'), findsWidgets);
    await _leave(tester);
  });

  testWidgets('switching child fades to a skeleton for the new child, never showing the old child\'s day under the new name', (tester) async {
    phone(tester, height: 3200);
    final api = FakeApi()..fallback = _serve;
    await tester.pumpWidget(await appAround(api, _parentWithTwoChildren(), const ParentHomeScreen()));
    await _settle(tester);
    expect(find.text('Ishaan is in class'), findsOneWidget);
    expect(find.text('Ananya is in class'), findsNothing);

    await tester.tap(find.bySemanticsLabel(RegExp('Switch child')));
    await _settle(tester);
    expect(find.text('Ananya Bose'), findsWidgets, reason: 'the child sheet lists both children');
    await tester.tap(find.text('Ananya Bose').last);
    await tester.pump(); // the sheet closes, the new dashboard starts loading
    await tester.pump(const Duration(milliseconds: 60));
    final old = find.text('Ishaan is in class');
    if (old.evaluate().isNotEmpty) {
      // the previous child's content is only fading out, never shown at full strength under the new child
      final fade = tester.widget<FadeTransition>(find.ancestor(of: old, matching: find.byType(FadeTransition)).first);
      expect(fade.opacity.value, lessThan(1));
    }
    await _settle(tester);
    expect(find.text('Ananya is in class'), findsOneWidget);
    expect(find.text('Ishaan is in class'), findsNothing);
    expect(find.byType(HomeSkeleton), findsNothing);
    expect(tester.takeException(), isNull);
    await _leave(tester);
  });

  testWidgets('the segmented switch glides: the pill moves and the callback fires once per change', (tester) async {
    final picked = <int>[];
    var sel = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(kDefaultBrand, Brightness.light),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => SegmentedTabs<int>(options: const [0, 1], selected: sel, onChanged: (v) => set(() {
              sel = v;
              picked.add(v);
            }), labelOf: (v) => v == 0 ? 'Overview' : 'History'),
          ),
        ),
      ),
    );
    final before = tester.getTopLeft(find.byType(AnimatedPositioned)).dx;
    await tester.tap(find.text('History'));
    await tester.pump(); // the glide starts on the next frame
    await tester.pump(const Duration(milliseconds: 60));
    final mid = tester.getTopLeft(find.byType(AnimatedPositioned)).dx;
    await tester.pump(const Duration(milliseconds: 400));
    final after = tester.getTopLeft(find.byType(AnimatedPositioned)).dx;
    expect(before, lessThan(mid));
    expect(mid, lessThan(after));
    await tester.tap(find.text('History')); // already selected: no second callback
    await tester.pump();
    expect(picked, [1]);
  });

  testWidgets('attendance: Overview shows the ring legend, History shows the filters and records', (tester) async {
    phone(tester);
    final api = FakeApi()..fallback = _serve;
    await tester.pumpWidget(await appAround(api, loadMe('student'), const AttendanceScreen()));
    await _settle(tester);
    expect(find.byType(AnimatedRing), findsOneWidget);
    expect(find.text('Monthly attendance'), findsOneWidget);
    expect(find.text('Absent'), findsOneWidget);
    await tester.tap(find.text('History'));
    await _settle(tester);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Monthly attendance'), findsNothing);
    await _leave(tester);
  });

  testWidgets('homework rows are tinted tiles with a status chip, and the filter chips switch the list', (tester) async {
    phone(tester);
    final api = FakeApi()..fallback = _serve;
    await tester.pumpWidget(await appAround(api, loadMe('student'), const HomeworkListScreen()));
    await _settle(tester);
    expect(find.byType(HomeworkTile), findsWidgets);
    expect(find.byType(StatusChip), findsWidgets);
    await tester.tap(find.widgetWithText(AppChip, 'Submitted'));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    await _leave(tester);
  });
}
