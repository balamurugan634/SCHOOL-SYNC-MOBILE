// Renders more of the app's screens (fees, bus, activities, complaints, payslip, chat, inventory, payroll, driver) to PNG
// files for the product brochure.
//
// It is skipped in a normal `flutter test` run. To (re)write the images:
//
//   BROCHURE=1 /home/bala/SCHOOL-SYNC/scripts/dev/heavy.sh -m 2G -- \
//     flutter test --concurrency=1 test/brochure_modules_screens_test.dart
//
// Output: $BROCHURE_OUT (default /home/bala/SCHOOL-SYNC/local-screens/2026-11-brochure/mobile), files 20-28 only.
// The screens are the real ones, in the real theme (Green Valley Public School, #1B6B4F, light), with the real bundled
// fonts. The data is made-up demo data in the shapes of the API (the fictional school, dates in November 2026).
import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart' show TileCoordinates, TileLayer, TileProvider;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/connectivity.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/storage/prefs.dart';
import 'package:schoolsync/core/storage/secure_store.dart';
import 'package:schoolsync/core/util/format.dart' show appNow;
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/activities/activities_screen.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/bus/live_bus_screen.dart';
import 'package:schoolsync/features/bus/live_map.dart';
import 'package:schoolsync/features/bus/live_providers.dart';
import 'package:schoolsync/features/chat/chat_thread_screen.dart';
import 'package:schoolsync/features/complaints/complaint_detail_screen.dart';
import 'package:schoolsync/features/driver/driver_home_screen.dart';
import 'package:schoolsync/features/driver/driver_providers.dart';
import 'package:schoolsync/features/fees/fees_screen.dart';
import 'package:schoolsync/features/inventory/inventory_home_screen.dart';
import 'package:schoolsync/features/management/payroll/payroll_screen.dart';
import 'package:schoolsync/features/payslips/my_payslip_screen.dart';
import 'package:schoolsync/router/role_modules.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bus_support.dart';
import 'support/complaint_fixtures.dart';
import 'support/fake_api.dart';
import 'support/feature_fixtures.dart';
import 'support/fonts.dart';
import 'support/inv_act_fixtures.dart';
import 'support/learner_harness.dart' show TestOnline;
import 'support/payroll_fixtures.dart';

final _enabled = Platform.environment['BROCHURE'] == '1';
final _outDir = Platform.environment['BROCHURE_OUT'] ?? '/home/bala/SCHOOL-SYNC/local-screens/2026-11-brochure/mobile';

const _phone = Size(390, 844);
const _ratio = 2.5;
const _statusBar = 30.0;
const _brand = Color(0xFF1B6B4F);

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

/// A plain status bar: the time on the left, signal / Wi-Fi / battery on the right.
class _StatusBar extends StatelessWidget {
  const _StatusBar(this.time);
  final String time;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        height: _statusBar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Row(
            children: [
              Text(
                time,
                style: TextStyle(fontFamily: kFontSans, fontSize: 13, fontWeight: FontWeight.w600, color: t.text, height: 1),
              ),
              const Spacer(),
              Icon(Icons.signal_cellular_alt_rounded, size: 15, color: t.text),
              const SizedBox(width: 5),
              Icon(Icons.wifi_rounded, size: 15, color: t.text),
              const SizedBox(width: 5),
              Icon(Icons.battery_full_rounded, size: 17, color: t.text),
            ],
          ),
        ),
      ),
    );
  }
}

/// Scrolls the screen's vertical list to exactly [offset] logical pixels.
Future<void> _scrollTo(WidgetTester tester, double offset) async {
  tester.state<ScrollableState>(find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical).first).position.jumpTo(offset);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.pumpAndSettle();
}

/// Renders [screen] on a 390 x 844 phone (975 x 2110 px) and writes [file] into the output folder. With [tabs] the
/// screen is a bottom-bar tab; without, it is pushed on top of another route (so it has its back arrow).
Future<void> _shoot(
  WidgetTester tester, {
  required String file,
  required Widget screen,
  required Me me,
  required FakeApi api,
  required DateTime now,
  required List<String> shows,
  Experience? tabs,
  int tab = 0,
  List<Override> overrides = const [],
  Future<void> Function(WidgetTester tester)? beforeShot,
}) async {
  final realNow = appNow;
  appNow = () => now;
  addTearDown(() => appNow = realNow);
  // The test engine draws shadows as solid black outlines; switch real shadows on while shooting and restore the
  // flag before the test ends (the test binding verifies it).
  debugDisableShadows = false;
  FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch; // no keyboard focus rings in a phone image
  tester.view.physicalSize = _phone * _ratio;
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = AppPrefs(await SharedPreferences.getInstance());
  final time = '${now.hour > 12 ? now.hour - 12 : now.hour}:${now.minute.toString().padLeft(2, '0')}';

  final key = GlobalKey();
  Widget framed(Widget body) {
    final specs = tabsFor(tabs!);
    return Scaffold(
      body: body,
      bottomNavigationBar: AppBottomNav(
        index: tab,
        destinations: [for (final t in specs) NavDestination(label: t.label, icon: t.icon, selectedIcon: t.selectedIcon)],
        onSelected: (_) {},
      ),
    );
  }

  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (c, _) => tabs == null ? const Scaffold(body: SizedBox.shrink()) : framed(screen),
      ),
      GoRoute(path: '/screen', builder: (c, _) => screen),
    ],
  );

  // still pictures: with motion on, looping "live" dots never let the screen settle
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        sessionProvider.overrideWith(() => _Session(me)),
        apiClientProvider.overrideWithValue(clientFor(api)),
        secureStoreProvider.overrideWithValue(SecureStore(MemorySecureKv())),
        prefsProvider.overrideWithValue(prefs),
        onlineProvider.overrideWith(TestOnline.new),
        ...overrides,
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: router,
        theme: buildTheme(_brand, Brightness.light),
        builder: (context, child) {
          final base = MediaQuery.of(context);
          return RepaintBoundary(
            key: key,
            child: MediaQuery(
              data: base.copyWith(
                padding: const EdgeInsets.only(top: _statusBar),
                viewPadding: const EdgeInsets.only(top: _statusBar),
              ),
              child: Stack(
                children: [
                  Positioned.fill(child: child!),
                  Positioned(top: 0, left: 0, right: 0, child: IgnorePointer(child: _StatusBar(time))),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
  await _settle(tester);
  if (tabs == null) {
    unawaited(router.push('/screen'));
    await _settle(tester);
  }
  await beforeShot?.call(tester);
  FocusManager.instance.primaryFocus?.unfocus();
  await _settle(tester);
  expect(tester.takeException(), isNull, reason: '$file must render without a framework error or overflow');

  // A brochure image never shows a loading, empty or error state.
  expect(find.byType(CircularProgressIndicator), findsNothing, reason: '$file is still loading');
  expect(find.byType(SkeletonList), findsNothing, reason: '$file is still loading');
  expect(find.byType(SkeletonCard), findsNothing, reason: '$file is still loading');
  expect(find.byType(SkeletonTile), findsNothing, reason: '$file is still loading');
  expect(find.byType(ErrorState), findsNothing, reason: '$file shows an error state: ${api.requests}');
  expect(find.byType(EmptyState), findsNothing, reason: '$file shows an empty state');
  expect(find.text('Try again'), findsNothing, reason: '$file shows an error state');
  for (final text in shows) {
    expect(find.textContaining(text), findsWidgets, reason: '$file should show "$text"');
  }

  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _ratio);
    expect((image.width, image.height), (975, 2110));
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(_outDir)..createSync(recursive: true);
    File('${dir.path}/$file').writeAsBytesSync(data!.buffer.asUint8List());
  });
  debugDisableShadows = true;
  // leave the screen so that polling timers are cancelled
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

// ───────────────────────────── who is signed in ─────────────────────────────

Json _json(String path) => jsonMap(jsonDecode(File(path).readAsStringSync()));

/// A recorded `/auth/me` with the permissions the screen under test needs.
Me _me(String file, Map<String, String> extra, {String? name}) {
  final j = _json(file);
  (j['permissions'] as Map<String, dynamic>).addAll(extra);
  if (name != null) j['displayName'] = name;
  return Me.fromJson(j);
}

/// Ishaan Bose, Grade 6 A: the one login the whole family uses (parent sign-in is retired).
Me _student() => _me('test/fixtures/brochure_learner/me_student.json', const {
  'payments:create': 'own',
  'meetings:create': 'own',
  'leave:edit': 'own',
  'activities:view': 'own',
  'activities:enrol': 'own',
  'complaints:create': 'own',
  'complaints:view': 'own',
});
String get _studentId => _student().profile.studentId!;

Me _teacher() => _me('test/fixtures/brochure/me_teacher.json', const {'payslips:view': 'own'});

// The app greets people by the first word of their name; "Dr." is a title, so the principal appears without it.
Me _principal() => _me('test/fixtures/brochure/me_principal.json', {
  ...payrollAll,
  'inventory:request': 'own',
  'inventory:view': 'school',
  'inventory:create': 'school',
  'inventory:edit': 'school',
  'inventory:approve': 'school',
}, name: 'Meenakshi Raman');

Me _driver() => _me('test/fixtures/me_driver.json', const {});

/// A local date and time in November 2026 as the API sends it.
String _nov(int day, int hour, int minute) => DateTime(2026, 11, day, hour, minute).toUtc().toIso8601String();

// ───────────────────────────── fees ─────────────────────────────

Json _invoice(String no, String title, String due, int total, {bool paid = false}) => {
  'id': no,
  'invoiceNo': no,
  'studentId': _studentId,
  'studentName': 'Ishaan Bose',
  'admissionNo': 'GV20260001',
  'gradeName': 'Grade 6',
  'sectionName': 'A',
  'title': title,
  'dueDate': due,
  'status': paid ? 'paid' : 'unpaid',
  'overdue': false,
  'daysOverdue': 0,
  'totalMinor': total,
  'discountMinor': 0,
  'paidMinor': paid ? total : 0,
  'balanceMinor': paid ? 0 : total,
  'lateFeeMinor': 0,
  'amountDueNowMinor': paid ? 0 : total,
  'notes': null,
  'issuedAt': _nov(2, 10, 0),
};

FakeApi _feesApi() => FakeApi()
  ..on(
    'GET /fees/invoices',
    pagedOf([
      _invoice('INV-2026-000412', 'Term 3 tuition and transport fees', '2026-11-30', 1560000),
      _invoice('INV-2026-000367', 'Science exhibition and activity fee', '2026-11-10', 120000, paid: true),
      _invoice('INV-2026-000214', 'Term 2 tuition and transport fees', '2026-09-11', 1560000, paid: true),
      _invoice('INV-2026-000058', 'Term 1 tuition, books and transport fees', '2026-06-13', 1710000, paid: true),
    ]),
  )
  ..on('GET /payments', pagedOf(const []));

// ───────────────────────────── school bus ─────────────────────────────

const _routeName = 'Route 1 – Whitefield & Lake View';

/// The morning of Thursday 26 November: the bus has left Varthur Kodi and the child's stop is the one after the next.
final _busTime = DateTime(2026, 11, 26, 7, 6);

Json _busLive() {
  String at(int h, int m) => DateTime(2026, 11, 26, h, m).toUtc().toIso8601String();
  return {
    ...busLiveJson(studentId: _studentId, studentName: 'Ishaan Bose', driverPhone: '9845012345'),
    'serverTime': _busTime.toUtc().toIso8601String(),
    'route': {'id': 'route-1', 'name': _routeName},
    'vehicle': {'registrationNo': 'KA-01-AB-1201', 'model': 'Tata Starbus 40-seater'},
    'driver': {'firstName': 'Ramesh', 'phone': '9845012345'},
    'trip': {'id': 'trip-1', 'direction': 'pickup', 'status': 'running', 'startedAt': at(6, 45), 'endedAt': null},
    'myStop': {'id': 's5', 'name': 'Kundalahalli Gate', 'seq': 5, 'lat': 12.9562, 'lng': 77.7150, 'scheduledTime': '07:14'},
    'position': {
      'lat': 12.9588,
      'lng': 77.7338,
      'speedKmh': 24.0,
      'heading': 280,
      'accuracyM': 7,
      'recordedAt': _busTime.subtract(const Duration(seconds: 5)).toUtc().toIso8601String(),
      'ageSeconds': 5,
      'stale': false,
    },
    'nextStop': {'id': 's4', 'name': 'Lake View Apartments', 'seq': 4},
    'stopsAway': 1,
    'eta': {'minutes': 8, 'seconds': 470, 'arrivalAt': at(7, 14), 'distanceM': 2100, 'speedKmh': 24.0, 'isEstimate': true},
    'stops': [
      liveStop('s1', 'ITPL Main Road', 1, status: 'departed', lat: 12.9857, lng: 77.7370, time: '06:45', arrivedAt: at(6, 45)),
      liveStop('s2', 'Hope Farm Junction', 2, status: 'departed', lat: 12.9838, lng: 77.7520, time: '06:53', arrivedAt: at(6, 54)),
      liveStop('s3', 'Varthur Kodi', 3, status: 'departed', lat: 12.9560, lng: 77.7455, time: '07:00', arrivedAt: at(7, 2)),
      liveStop('s4', 'Lake View Apartments', 4, status: 'next', lat: 12.9615, lng: 77.7262, time: '07:07'),
      liveStop('s5', 'Kundalahalli Gate', 5, lat: 12.9562, lng: 77.7150, time: '07:14', mine: true),
      liveStop('s6', 'School Gate', 6, lat: 12.9694, lng: 77.7002, time: '07:23'),
    ],
  };
}

/// A map layer with nothing on it: the real map asks the network and the disk cache for tiles, neither exists in a test.
class _BlankTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='));
}

BusFakeApi _busApi() {
  final mine = fixture('bus') as Map<String, dynamic>;
  (mine['data'] as List).first['studentId'] = _studentId;
  final api = BusFakeApi()
    ..on('GET /transport/live', _busLive())
    ..on('GET /transport/my-bus', mine);
  api.responseHeaders['GET /transport/live'] = {'ETag': 'W/"v1"', 'X-Server-Time': _busTime.toUtc().toIso8601String()};
  return api;
}

// ───────────────────────────── activities ─────────────────────────────

Json _myActivity(
  String id,
  String name,
  String category,
  String schedule, {
  String status = 'active',
  int attended = 0,
  int marked = 0,
  int awards = 0,
  String? date,
  String? from,
  String? to,
  String? venue,
}) => {
  'participantId': 'p-$id',
  'status': status,
  'joinedAt': status == 'active' ? _nov(2, 9, 0) : null,
  'leftAt': null,
  'requestedAt': _nov(2, 9, 0),
  'waitlistPosition': null,
  'sessionsAttended': attended,
  'sessionsMarked': marked,
  'attendancePct': marked == 0 ? null : attended * 100 / marked,
  'achievementCount': awards,
  'nextSession': date == null ? null : {'id': 'se-$id', 'date': date, 'startTime': from, 'endTime': to, 'topic': null, 'venue': venue, 'cancelled': false},
  'activity': {
    'id': id,
    'name': name,
    'categoryName': category,
    'status': 'running',
    'coverUrl': null,
    'venue': venue,
    'scheduleText': schedule,
    'academicYearId': 'y1',
    'academicYearName': '2026-27',
    'feeMinor': 0,
    'inCharge': <Object>[],
  },
};

FakeApi _activitiesApi() => FakeApi()
  ..on('GET /activities/my', {
    'data': [
      _myActivity('ac1', 'Football team', 'Sports', 'Tue, Thu 16:00-17:00', attended: 11, marked: 12, awards: 1, date: '2026-11-26', from: '16:00', to: '17:00', venue: 'Main ground'),
      _myActivity('ac2', 'Science club', 'Science', 'Fri 15:30-16:30', attended: 7, marked: 8, date: '2026-11-27', from: '15:30', to: '16:30', venue: 'Science lab'),
      _myActivity('ac3', 'Chess club', 'Indoor games', 'Wed 16:00-17:00', attended: 9, marked: 10, awards: 2, date: '2026-12-02', from: '16:00', to: '17:00', venue: 'Library'),
      _myActivity('ac4', 'School choir', 'Music', 'Mon 15:30-16:30', status: 'pending'),
    ],
    'years': [
      {'id': 'y1', 'name': '2026-27', 'isCurrent': true},
    ],
  });

// ───────────────────────────── complaint ─────────────────────────────

Json _complaintEvent(String id, String body, String event, int day, int hour, int minute) => {
  ...entry(id: id, kind: 'event', authorKind: 'system', author: null, body: body, event: event),
  'createdAt': _nov(day, hour, minute),
};

Json _complaintReply(String id, String body, int day, int hour, int minute, {bool family = false}) => {
  ...entry(id: id, authorKind: family ? 'family' : 'school', fromMe: family, author: family ? 'Ishaan Bose' : 'Meenakshi Raman', body: body),
  'createdAt': _nov(day, hour, minute),
};

FakeApi _complaintApi() {
  final detail = {
    ...mineDetail(
      status: 'resolved',
      canReply: false,
      canReopen: true,
      canClose: true,
      respondBy: null,
      entries: [
        _complaintEvent('e1', 'Marked as Acknowledged', 'status:acknowledged', 17, 9, 5),
        _complaintReply('e2', 'Thank you for telling us. We are checking the trip records with the transport in-charge.', 17, 9, 8),
        _complaintEvent('e3', 'Marked as In review', 'status:in_review', 17, 11, 30),
        _complaintReply('e4', 'Road work was delaying the run. From Monday the bus starts 10 minutes earlier.', 20, 15, 40),
        _complaintEvent('e5', 'Marked as Resolved', 'status:resolved', 25, 10, 15),
      ],
    ),
    'number': 'C-2026-0014',
    'subject': 'Morning bus is reaching our stop late',
    'categoryName': 'Transport',
    'details': 'For the last week the bus has reached Kundalahalli Gate 15 minutes late.',
    'attachments': <Object>[],
    'createdAt': _nov(16, 18, 20),
    'lastActivityAt': _nov(25, 10, 15),
    'resolvedAt': _nov(25, 10, 15),
  };
  return FakeApi()
    ..on('GET /complaints/config', complaintConfig())
    ..on('GET /complaints/$complaintId', detail);
}

// ───────────────────────────── payslip ─────────────────────────────

FakeApi _payslipApi() {
  Json line(String name, int amount, {bool deduction = false}) => {'name': name, 'kind': deduction ? 'deduction' : 'earning', 'amountMinor': amount * 100, 'source': 'structure'};
  final detail = {
    ...myPayslipDetail(lop: 0, lopSummary: null),
    'employeeId': 'GV-T001',
    'name': 'Sunita Verma',
    'designation': 'English Teacher',
    'department': null,
    'grossMinor': 4200000,
    'deductionsMinor': 380000,
    'netMinor': 3820000,
    'workingDays': 24,
    'monthWorkingDays': 24,
    'paidDays': 24,
    'lopAbsent': 0,
    'lopUnpaidLeave': 0,
    'reference': 'UTR2611308847',
    'lines': [
      line('Basic', 24000),
      line('House rent allowance', 9600),
      line('Dearness allowance', 6000),
      line('Conveyance allowance', 2400),
      line('Provident fund', 2880, deduction: true),
      line('Professional tax', 200, deduction: true),
      line('Income tax (TDS)', 720, deduction: true),
    ],
  };
  return FakeApi()..on('GET /payroll/me/payslips/ps-nov-2026', detail);
}

// ───────────────────────────── chat ─────────────────────────────

FakeApi _chatApi() {
  Json msg(int seq, String body, int day, int hour, int minute, {bool family = false, List<Json> files = const []}) => {
    ...message(seq, mine: family, body: body, at: _nov(day, hour, minute), attachments: files),
    'sender': {'userId': family ? 'u-me' : 'u-teacher', 'name': family ? 'Ishaan Bose' : 'Sunita Verma', 'role': family ? 'student' : 'teacher', 'relationship': null},
  };
  final detail = {
    ...threadDetail(myLastReadSeq: 5, lastSeq: 5, includesStudent: true),
    'student': {'id': _studentId, 'name': 'Ishaan Bose', 'sectionId': 's1', 'sectionLabel': 'Grade 6 · A'},
    'teacher': {'staffId': 't1', 'name': 'Sunita Verma', 'designation': 'English Teacher'},
    'subject': {'id': 'sub-en', 'name': 'English'},
    'topic': 'English',
  };
  return FakeApi()
    ..on('GET /chat/config', chatConfig(role: 'student'))
    ..on('GET /chat/threads/$threadId', detail)
    ..on(
      'GET /chat/threads/$threadId/messages',
      messagesPage([
        msg(1, 'Good afternoon. Ishaan read his story to the class today and did it very confidently.', 25, 16, 10),
        msg(2, 'Thank you, ma\'am. This is his mother. He practised it with us all week.', 25, 18, 2, family: true),
        msg(3, 'Is there anything he should work on before the term exam?', 25, 18, 3, family: true),
        msg(
          4,
          'His spellings need a little more practice. Here is the word list for chapters 6 to 8.',
          26,
          8,
          40,
          files: [
            {'fileId': 'f1', 'name': 'Word list - chapters 6 to 8.pdf', 'mimeType': 'application/pdf', 'sizeBytes': 86016},
          ],
        ),
        msg(5, 'Received, thank you. We will start this evening.', 26, 17, 32, family: true),
      ], serverTime: _nov(26, 17, 45)),
    )
    ..on('POST /chat/threads/$threadId/read', {'lastReadSeq': 5, 'unread': 0})
    ..on('GET /chat/unread-count', {'unread': 0, 'threads': 0});
}

// ───────────────────────────── inventory ─────────────────────────────

FakeApi _inventoryApi() => FakeApi()
  ..on('GET /inventory/overview', {
    ...overviewJson(),
    'assets': {
      'count': 186,
      'totalCostMinor': 485000000,
      'totalBookValueMinor': 342000000,
      'byStatus': {'in_use': 142, 'in_store': 38, 'under_repair': 5, 'lost': 1},
    },
    'stock': {'items': 64, 'valueMinor': 21500000, 'lowStock': 3},
    'attention': {'maintenanceDue': 5, 'maintenanceOverdue': 2, 'warrantyEnding': 4},
    'requests': {'pending': 4, 'problems': 1},
    'openStocktakes': 1,
  });

// ───────────────────────────── payroll ─────────────────────────────

const _gross = 98450000, _deductions = 8624000, _net = _gross - _deductions;

FakeApi _payrollApi() {
  final run = {
    ...runDetail(
      headcount: 23,
      draft: 23,
      held: 0,
      issues: [
        {'code': 'lop', 'severity': 'info', 'count': 1, 'message': '1 staff member has loss of pay days'},
      ],
    ),
    'workingDays': 24,
    'grossMinor': _gross,
    'deductionsMinor': _deductions,
    'netMinor': _net,
    'cards': {
      'headcount': 23,
      'grossMinor': _gross,
      'deductionsMinor': _deductions,
      'netMinor': _net,
      'byStatus': {'draft': 23, 'approved': 0, 'paid': 0, 'held': 0},
      'lopStaff': 1,
      'lopDays': 1,
    },
  };
  Json slip(String no, String name, String designation, int net, {num lop = 0}) => {
    ...runPayslip(id: 'slip-$no', name: name, lop: lop, working: 24, net: net),
    'employeeId': 'GV-T$no',
    'designation': designation,
  };
  return FakeApi()
    ..on('GET /payroll/overview', {
      ...overviewFor(run),
      'staffCount': 23,
      'nextAction': {'code': 'review', 'label': 'Review payroll for November'},
    })
    ..on('GET /payroll/runs/run-nov-2026', run)
    ..on(
      'GET /payroll/runs/run-nov-2026/payslips',
      cursorPage([
        slip('001', 'Sunita Verma', 'English Teacher', 3820000),
        slip('002', 'Rajesh Kulkarni', 'Mathematics Teacher', 4150000),
        slip('003', 'Fatima Sheikh', 'Hindi Teacher', 3645000, lop: 1),
      ]),
    );
}

// ───────────────────────────── driver ─────────────────────────────

final _driverTime = DateTime(2026, 11, 26, 6, 36);

BusFakeApi _driverApi() {
  const names = ['ITPL Main Road', 'Hope Farm Junction', 'Varthur Kodi', 'Lake View Apartments', 'Kundalahalli Gate', 'School Gate'];
  const riders = [7, 6, 5, 8, 6, 0];
  Json trip(String direction, List<String> times) => {
    ...driverTripJson(
      routeName: _routeName,
      direction: direction,
      nextSeq: 1,
      stops: [for (final (i, n) in names.indexed) driverStopJson('s${i + 1}', n, i + 1, students: riders[i], time: times[i], status: i == 0 ? 'next' : 'upcoming')],
    ),
    'tripDate': '2026-11-26',
    'scheduledStart': times.first,
    'studentCount': 32,
  };
  return BusFakeApi()
    ..on('GET /transport/driver/today', {
      ...driverTodayJson(
        trips: [
          trip('pickup', const ['06:45', '06:53', '07:00', '07:07', '07:14', '07:23']),
          trip('drop', const ['15:40', '15:48', '15:55', '16:02', '16:09', '16:18']),
        ],
      ),
      'date': '2026-11-26',
      'serverTime': _driverTime.toUtc().toIso8601String(),
    })
    ..on('GET /notifications/unread-count', {'unread': 0});
}

// ───────────────────────────── the pictures ─────────────────────────────

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
  });

  group('brochure images (modules)', () {
    testWidgets('20-student-fees.png', skip: !_enabled, (tester) async {
      await _shoot(
        tester,
        file: '20-student-fees.png',
        screen: const FeesScreen(),
        me: _student(),
        api: _feesApi(),
        now: DateTime(2026, 11, 26, 10, 35),
        shows: ['Pending amount', 'Needs payment', 'Settled'],
      );
      expect(find.textContaining('Online payment'), findsNothing);
    });

    testWidgets('21-student-bus.png', skip: !_enabled, (tester) async {
      final clock = ManualClock(_busTime);
      await _shoot(
        tester,
        file: '21-student-bus.png',
        screen: const LiveBusScreen(),
        me: _student(),
        api: _busApi(),
        now: _busTime,
        shows: ['Next stop: ', 'Kundalahalli Gate', 'Your stop', 'About 8 min'],
        overrides: [
          busClockProvider.overrideWithValue(() => _busTime),
          busScheduleProvider.overrideWithValue(clock.schedule),
          busMapBuilderProvider.overrideWithValue((context, data) => BusMap(data: data, tileProvider: _BlankTiles())),
        ],
        // Map tiles cannot be loaded in a test, so the picture starts below the map: arrival estimate and stops.
        beforeShot: (t) => _scrollTo(t, 366),
      );
    });

    testWidgets('22-student-activities.png', skip: !_enabled, (tester) async {
      await _shoot(
        tester,
        file: '22-student-activities.png',
        screen: const ActivitiesScreen(),
        me: _student(),
        api: _activitiesApi(),
        now: DateTime(2026, 11, 26, 10, 35),
        shows: ['Activities and clubs', 'Football team', 'Science club', 'Chess club'],
      );
    });

    testWidgets('23-student-complaint.png', skip: !_enabled, (tester) async {
      await _shoot(
        tester,
        file: '23-student-complaint.png',
        screen: const ComplaintDetailScreen(id: complaintId),
        me: _student(),
        api: _complaintApi(),
        now: DateTime(2026, 11, 26, 10, 35),
        shows: ['C-2026-0014', 'Marked as Resolved', 'Reopen'],
        beforeShot: (t) => _scrollTo(t, 34), // the whole "is it sorted?" card, below the number the app bar already shows
      );
    });

    testWidgets('24-staff-payslip.png', skip: !_enabled, (tester) async {
      await _shoot(
        tester,
        file: '24-staff-payslip.png',
        screen: const MyPayslipScreen(payslipId: 'ps-nov-2026'),
        me: _teacher(),
        api: _payslipApi(),
        now: DateTime(2026, 11, 30, 17, 15),
        shows: ['Earnings', 'Deductions', 'Total deductions', 'Net pay'],
        beforeShot: (t) => _scrollTo(t, 184), // earnings, deductions and net pay in one picture
      );
    });

    testWidgets('25-chat.png', skip: !_enabled, (tester) async {
      await _shoot(
        tester,
        file: '25-chat.png',
        screen: const ChatThreadScreen(threadId: threadId),
        me: _student(),
        api: _chatApi(),
        now: DateTime(2026, 11, 26, 17, 45),
        shows: ['Sunita Verma', 'Today', 'Yesterday'],
      );
    });

    testWidgets('26-management-inventory.png', skip: !_enabled, (tester) async {
      await _shoot(
        tester,
        file: '26-management-inventory.png',
        screen: const InventoryHomeScreen(),
        me: _principal(),
        api: _inventoryApi(),
        now: DateTime(2026, 11, 26, 9, 41),
        shows: ['Inventory and assets', 'Needs attention', 'Store requests'],
      );
    });

    testWidgets('27-management-payroll.png', skip: !_enabled, (tester) async {
      await _shoot(
        tester,
        file: '27-management-payroll.png',
        screen: const PayrollScreen(),
        me: _principal(),
        api: _payrollApi(),
        now: DateTime(2026, 11, 27, 11, 20),
        shows: ['November 2026', 'Approve 23 payslips', 'Net pay'],
      );
    });

    testWidgets('28-driver-home.png', skip: !_enabled, (tester) async {
      final clock = ManualClock(_driverTime);
      await _shoot(
        tester,
        file: '28-driver-home.png',
        screen: const DriverHomeScreen(),
        me: _driver(),
        api: _driverApi(),
        now: _driverTime,
        tabs: Experience.driver,
        shows: ['Your route today', 'Pick-up', 'Start trip'],
        overrides: [
          locationGatewayProvider.overrideWithValue(FakeGateway()),
          pointStoreProvider.overrideWithValue(MemoryPointStore()),
          busClockProvider.overrideWithValue(() => _driverTime),
          busScheduleProvider.overrideWithValue(clock.schedule),
        ],
      );
    });
  });
}
