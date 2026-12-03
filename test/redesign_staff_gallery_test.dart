import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/storage/secure_store.dart';
import 'package:schoolsync/core/util/format.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/management/home/management_home_screen.dart';
import 'package:schoolsync/features/teacher/attendance/roll_call_screen.dart';
import 'package:schoolsync/features/teacher/home/teacher_home_screen.dart';
import 'package:schoolsync/features/workspace/me/check_in_screen.dart';

import 'support/bus_app.dart';
import 'support/bus_support.dart';
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart' show loadMe;

/// The pictures of the teacher, management and driver screens (teacher home, roll call, management home, check in / out, driver trips,
/// the running trip): real theme, real fonts, no emulator.
///
/// Not part of the normal test run. Render with:
///
///     REDESIGN_GALLERY=1 flutter test test/redesign_staff_gallery_test.dart
///     (optional) REDESIGN_GALLERY_OUT=/some/folder     default build/redesign-staff-gallery
///
/// Every screen is written three times at 390 px wide: `<name>-light.png`, `<name>-dark.png` and `<name>-text200.png` (light, 200 % text).
final String? _skip = Platform.environment['REDESIGN_GALLERY'] == '1' ? null : 'Set REDESIGN_GALLERY=1 to render the staff gallery.';
final String _out = Platform.environment['REDESIGN_GALLERY_OUT'] ?? 'build/redesign-staff-gallery';

final double _width = double.parse(Platform.environment['GALLERY_WIDTH'] ?? '390');
final bool _fit = Platform.environment['GALLERY_FIT'] == '1';
const double _ratio = 2;
const _brand = Color(0xFF1B6B4F);

dynamic _fx(String path) => jsonDecode(File('test/fixtures/$path.json').readAsStringSync());
Map<String, dynamic> _map(String path) => (_fx(path) as Map).cast<String, dynamic>();

Me _me(String name) => Me.fromJson(_map('brochure/me_$name'));

class _Session extends SessionController {
  _Session(this.me);
  final Me me;

  @override
  AppSession build() => AppSession(
    ready: true,
    introSeen: true,
    auth: AuthStatus.signedIn,
    me: me,
    tourSeen: true,
    primerStage: primerStageDone,
    siteInfo: const SiteInfo(code: 'demo', name: 'Green Valley Public School', shortName: 'Green Valley', primaryColor: '#1B6B4F', currency: 'INR'),
  );
}

// ───────────────────────────── scenario data (the same moments as the brochure) ─────────────────────────────

Map<String, dynamic> _teacherDashboard() {
  final d = _map('brochure/teacher_dashboard');
  final att = d['attendance'] as Map<String, dynamic>;
  (att['items'] as List).first['marked'] = false;
  (att['items'] as List).first['counts'] = null;
  att['pendingCount'] = 1;
  final tt = d['timetable'] as Map<String, dynamic>;
  final all = (tt['entries'] as List).cast<Map<String, dynamic>>();
  tt['entries'] = all;
  final entries = (tt['entries'] as List).cast<Map<String, dynamic>>();
  for (final (i, e) in entries.indexed) {
    e['state'] = i < 2 ? 'past' : (i == 2 ? 'current' : 'upcoming');
  }
  tt['now'] = entries[2]['startTime'];
  tt['current'] = entries[2];
  tt['next'] = entries[3];
  return d;
}

Map<String, dynamic> _rollCall() {
  final r = _map('brochure/roster');
  const unmarked = {4, 11, 17, 19, 21, 23};
  const marks = {1: 'late', 3: 'absent', 5: 'half_day', 8: 'leave', 14: 'absent'};
  final students = (r['students'] as List).cast<Map<String, dynamic>>();
  for (final (i, s) in students.indexed) {
    if (unmarked.contains(i)) {
      s
        ..['status'] = null
        ..['recordId'] = null
        ..['source'] = null
        ..['markedAt'] = null
        ..['remarks'] = null;
    } else {
      s['status'] = marks[i] ?? 'present';
      s['remarks'] = marks[i] == 'absent' && i == 3 ? 'Fever, informed by parent' : null;
    }
    s['onApprovedLeave'] = i == 8;
    if (i == 8) s['source'] = 'leave';
  }
  r
    ..['session'] = null
    ..['canSubmit'] = true
    ..['blockedReason'] = null
    ..['canRequestCorrection'] = false
    ..['warnings'] = <Object?>[];
  return r;
}

Map<String, dynamic> _managementDashboard() {
  final d = _map('brochure/management_dashboard');
  final snap = _map('brochure/attendance_snapshot')['attendance'] as Map<String, dynamic>;
  final totals = snap['totals'] as Map<String, dynamic>;
  totals['activeStudents'] = (d['kpis'] as Map)['students'];
  totals['unmarkedStudents'] = (totals['activeStudents'] as int) - (totals['markedStudents'] as int);
  d['attendance'] = snap;
  final list = (d['alerts'] as List).cast<Map<String, dynamic>>();
  if (list.isNotEmpty) {
    list.first
      ..['message'] = '2 classes have not marked attendance today'
      ..['count'] = 2;
  }
  return d;
}

Map<String, dynamic> _checkedIn() {
  final j = _map('staff/staff_attendance_me');
  j['today'] = {'id': 'r1', 'staffId': 'st', 'date': '2026-11-06', 'status': 'present', 'checkIn': '08:05', 'checkOut': null, 'note': null};
  return j;
}

// ───────────────────────────── rendering ─────────────────────────────

class _Shot {
  const _Shot(this.name, this.height, this.me, this.screen, this.routes);
  final String name;
  final double height;
  final Me Function() me;
  final Widget Function() screen;
  final Map<String, Object?> Function() routes;
}

Future<void> _save(WidgetTester tester, Future<ui.Image> Function() grab, String name, String suffix) async {
  final bytes = await tester.runAsync(() async {
    final image = await grab();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  Directory(_out).createSync(recursive: true);
  File('$_out/$name-$suffix.png').writeAsBytesSync(bytes!);
}

Future<void> _render(WidgetTester tester, _Shot shot, String suffix, Brightness brightness, double textScale) async {
  debugDisableShadows = false;
  FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
  tester.view.physicalSize = Size(_width * _ratio, shot.height * _ratio);
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  PlayOnce.reset();
  final api = FakeApi();
  shot.routes().forEach((route, body) => api.on(route, body));
  final key = GlobalKey();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [sessionProvider.overrideWith(() => _Session(shot.me())), apiClientProvider.overrideWithValue(clientFor(api)), secureStoreProvider.overrideWithValue(SecureStore(MemorySecureKv()))],
      child: RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(_brand, brightness),
          builder: (context, child) {
            const bar = EdgeInsets.only(top: 28, bottom: 12);
            final mq = MediaQuery.of(context);
            final inner = MediaQuery(
              data: mq.copyWith(padding: bar, viewPadding: bar, textScaler: TextScaler.linear(textScale)),
              child: child!,
            );
            return _fit ? Builder(builder: (c) => ViewportFit(child: inner)) : inner;
          },
          home: Scaffold(body: shot.screen()),
        ),
      ),
    ),
  );
  // Looping animations (the live dot) never settle: pump by the clock instead of pumpAndSettle.
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(tester.takeException(), isNull, reason: '${shot.name} $suffix threw');
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await _save(tester, () => boundary.toImage(pixelRatio: _ratio), shot.name, suffix);
  debugDisableShadows = true;
}

void _gallery(_Shot shot) {
  testWidgets('${shot.name} light', skip: _skip != null, (t) => _render(t, shot, 'light', Brightness.light, 1));
  testWidgets('${shot.name} dark', skip: _skip != null, (t) => _render(t, shot, 'dark', Brightness.dark, 1));
  testWidgets('${shot.name} text200', skip: _skip != null, (t) => _render(t, shot, 'text200', Brightness.light, 2));
}

/// The driver screens go through the real router (shell, tabs, banner): the picture is the whole render view.
Future<void> _renderDriver(WidgetTester tester, String name, String suffix, Brightness brightness, double textScale, {required bool running, double height = 1400}) async {
  debugDisableShadows = false;
  PlayOnce.reset();
  final gw = FakeGateway();
  final clock = ManualClock(null, () => tester.pump());
  final api = BusFakeApi();
  final trips = running ? [driverTripJson(tripId: 'trip-1', state: 'running', reached: 1, nextSeq: 2, canStart: false)] : [driverTripJson(), driverTripJson(direction: 'drop', canStart: true)];
  api.on('GET /transport/driver/today', driverTodayJson(trips: trips));
  api.on('GET /notifications/unread-count', {'unread': 0});
  await pumpRealApp(tester, api: api, me: loadMe('driver'), gateway: gw, clock: clock, textScale: textScale, brightness: brightness, size: Size(_width * 3, height * 3));
  await settle(tester);
  if (running) {
    await tester.tap(find.text('Continue trip'));
    await settle(tester, 12);
  }
  expect(tester.takeException(), isNull, reason: '$name $suffix threw');
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  await _save(tester, () => layer.toImage(Offset.zero & Size(_width * 3, height * 3), pixelRatio: 1), name, suffix);
  await leaveApp(tester);
  debugDisableShadows = true;
}

void _driverGallery(String name, {required bool running, double height = 1400}) {
  testWidgets(
    '$name light',
    skip: _skip != null,
    (t) => _renderDriver(t, name, 'light', Brightness.light, 1, running: running, height: height),
  );
  testWidgets(
    '$name dark',
    skip: _skip != null,
    (t) => _renderDriver(t, name, 'dark', Brightness.dark, 1, running: running, height: height),
  );
  testWidgets(
    '$name text200',
    skip: _skip != null,
    (t) => _renderDriver(t, name, 'text200', Brightness.light, 2, running: running, height: height),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('teacher, management and driver gallery', () {
    final realNow = appNow;
    setUpAll(() async {
      await loadAppFonts();
      await loadIconFont();
      appNow = () => DateTime(2026, 11, 6, 10, 20);
    });
    tearDownAll(() => appNow = realNow);

    _gallery(_Shot('teacher-home', 1900, () => _me('teacher'), () => const TeacherHomeScreen(), () => {'GET /dashboard/teacher': _teacherDashboard()}));
    _gallery(
      _Shot(
        'teacher-rollcall',
        1500,
        () => _me('teacher'),
        () => RollCallScreen(sectionId: _rollCall()['sectionId'] as String),
        () => {'GET /attendance/sections/${_rollCall()['sectionId']}': _rollCall()},
      ),
    );
    _gallery(_Shot('management-home', 2200, () => _me('principal'), () => const ManagementHomeScreen(), () => {'GET /dashboard/management': _managementDashboard()}));
    _gallery(_Shot('check-in', 1000, () => _me('teacher'), () => const CheckInScreen(), () => {'GET /staff-attendance/me': _checkedIn()}));
    _driverGallery('driver-home', running: false, height: 1100);
    _driverGallery('driver-running', running: true, height: 1500);
  });
}
