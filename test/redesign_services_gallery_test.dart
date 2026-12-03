import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/util/format.dart';
import 'package:schoolsync/data/models/site_info.dart';
import 'package:schoolsync/features/announcements/announcement_detail_screen.dart';
import 'package:schoolsync/features/announcements/announcements_screen.dart';
import 'package:schoolsync/features/bus/live_bus_screen.dart';
import 'package:schoolsync/features/bus/live_map.dart';
import 'package:schoolsync/features/bus/live_providers.dart';
import 'package:schoolsync/features/chat/chat_inbox_screen.dart';
import 'package:schoolsync/features/chat/chat_new_screen.dart';
import 'package:schoolsync/features/chat/chat_thread_screen.dart';
import 'package:schoolsync/features/documents/documents_screen.dart';
import 'package:schoolsync/features/events/event_detail_screen.dart';
import 'package:schoolsync/features/events/events_screen.dart';
import 'package:schoolsync/features/fees/fees_screen.dart';
import 'package:schoolsync/features/fees/invoice_screen.dart';
import 'package:schoolsync/features/fees/pay_screen.dart';
import 'package:schoolsync/features/fees/receipt_screen.dart';
import 'package:schoolsync/features/learning/library_screen.dart';
import 'package:schoolsync/features/meetings/meetings_screen.dart';

import 'support/bus_support.dart';
import 'support/fake_api.dart';
import 'support/feature_fixtures.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

/// Renders the fees, communication and services screens of the mobile refresh to PNG straight from widget tests (real theme, real
/// fonts, recorded demo-school responses, no emulator; the bus map is replaced by a plain box as tiles cannot load in a test).
///
/// Not part of the normal test run:
///
///     REDESIGN_GALLERY=1 flutter test test/redesign_services_gallery_test.dart
///     (optional) REDESIGN_GALLERY_OUT=/some/folder     default build/redesign-services-gallery
///
/// Every screen is 390 px wide in light and dark (`fees-light.png`, `fees-dark.png`); the main ones also at 200 % text.
final String? _skip = Platform.environment['REDESIGN_GALLERY'] == '1' ? null : 'Set REDESIGN_GALLERY=1 to render the services gallery.';
final String _out = Platform.environment['REDESIGN_GALLERY_OUT'] ?? 'build/redesign-services-gallery';

final double _width = double.parse(Platform.environment['GALLERY_WIDTH'] ?? '390');
final bool _fit = Platform.environment['GALLERY_FIT'] == '1';
const double _ratio = 2;

class _Case {
  const _Case(this.name, this.build, {this.height = 1500, this.textToo = false, this.api});
  final String name;
  final Widget Function() build;
  final double height;
  final bool textToo;
  final FakeApi Function()? api;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 18; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Widget _fakeMap(BuildContext context, BusMapData d) {
  final t = context.tokens;
  return Container(
    height: busMapHeight,
    decoration: BoxDecoration(
      color: t.sunken,
      borderRadius: Radii.card,
      border: Border.all(color: t.border),
    ),
    alignment: Alignment.center,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.map_rounded, size: 48, color: t.textTertiary),
        Text('Map (${d.drawableStops.length} stops)', style: context.text.bodySmall),
      ],
    ),
  );
}

Future<void> _render(WidgetTester tester, _Case c, String suffix, {required Brightness brightness, double textScale = 1}) async {
  final h = c.height * (textScale > 1 ? 1.7 : 1);
  tester.view.physicalSize = Size(_width * _ratio, h * _ratio);
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  final api = (c.api?.call() ?? (FakeApi()..fallback = serveFixtures));
  final me = loadMe('parent');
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
      features: const SiteFeatures(onlinePayments: true),
      overrides: [busMapBuilderProvider.overrideWithValue(_fakeMap), busClockProvider.overrideWithValue(() => busNow)],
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

FakeApi _chatInbox() => FakeApi()
  ..on('GET /chat/config', chatConfig())
  ..on('GET /chat/unread-count', {'unread': 3, 'threads': 2})
  ..on(
    'GET /chat/threads',
    threadList([
      threadItem(),
      threadItem(id: 'th2', unread: 1, topic: 'Class teacher', teacher: 'Sunita Verma', preview: 'Field trip details have been shared with the class.'),
      threadItem(id: 'th3', unread: 0, topic: 'English', teacher: 'Meera Nair', preview: 'Thank you, see you on Friday.'),
    ]),
  );

FakeApi _chatThread() => FakeApi()
  ..on('GET /chat/config', chatConfig())
  ..on('GET /chat/threads/$threadId', threadDetail(myLastReadSeq: 3, lastSeq: 6))
  ..on(
    'GET /chat/threads/$threadId/messages',
    messagesPage([
      message(1, at: '2026-11-05T08:00:00.000Z', body: 'Good morning! Aarav did very well in the algebra test.'),
      message(2, mine: true, body: 'Thank you, Ma\'am. Could you share the worksheet for practice?', at: '2026-11-05T08:10:00.000Z', name: 'Priya Kumar', role: 'guardian'),
      message(
        3,
        at: '2026-11-06T08:30:00.000Z',
        body: 'Here is the worksheet for Algebra.',
        attachments: [
          {'fileId': 'f1', 'name': 'Algebra_Worksheet.pdf', 'mimeType': 'application/pdf', 'sizeBytes': 2516582, 'url': '/api/v1/files/f1'},
        ],
      ),
      message(4, at: '2026-11-06T08:31:00.000Z', body: 'Please have him finish it by Monday.'),
      message(5, mine: true, body: 'Will do. Thank you!', at: '2026-11-06T08:40:00.000Z', name: 'Priya Kumar', role: 'guardian'),
    ], next: 'n5'),
  )
  ..on('POST /chat/threads/$threadId/read', {'lastReadSeq': 5, 'unread': 0})
  ..on('GET /chat/unread-count', {'unread': 0, 'threads': 0});

FakeApi _chatNew() => FakeApi()
  ..on('GET /chat/config', chatConfig())
  ..on('GET /chat/unread-count', {'unread': 0, 'threads': 0})
  ..on('GET /chat/contacts', learnerContacts())
  ..fallback = serveFixtures;

FakeApi _docs() => FakeApi()
  ..on(
    'GET /documents',
    pagedOf([
      document(),
      document(id: 'd2', type: 'transfer_certificate', label: 'Transfer certificate', serial: 'GVS/TC/2026/000007', status: 'revoked', revokedAt: '2026-11-06T09:00:00.000Z', purpose: null),
      document(id: 'd3', type: 'character_certificate', label: 'Character certificate', serial: 'GVS/CC/2026/000044'),
    ]),
  )
  ..on(
    'GET /documents/requests',
    pagedOf([docRequest(), docRequest(id: 'r2', status: 'rejected', note: 'Please bring the fee receipt.'), docRequest(id: 'r3', status: 'issued', issuedId: 'd9', serial: 'GVS/BF/2026/000033')]),
  )
  ..on('GET /documents/types', documentTypes())
  ..fallback = serveFixtures;

FakeApi _bus() {
  final api = BusFakeApi()..fallback = serveFixtures;
  api.on('GET /transport/live', busLiveJson(studentId: childId, studentName: 'Ishaan Bose'));
  api.responseHeaders['GET /transport/live'] = {'ETag': 'W/"v1"', 'X-Server-Time': busNow.toIso8601String()};
  return api;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final realNow = appNow;

  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    appNow = () => DateTime(2026, 11, 6, 12);
  });
  tearDownAll(() => appNow = realNow);

  final cases = <_Case>[
    _Case('fees', () => const FeesScreen(), height: 1100, textToo: true),
    _Case('fee-invoice', () => const InvoiceScreen(invoiceId: 'i1'), height: 1100, textToo: true),
    _Case('fee-pay', () => const PayScreen(invoiceId: 'i1'), height: 700),
    _Case('fee-receipt', () => const ReceiptScreen(paymentId: 'p1'), height: 1200),
    _Case('events', () => const EventsScreen(), height: 1400, textToo: true),
    _Case('event-detail', () => const EventDetailScreen(id: 'e1'), height: 1500),
    _Case('announcements', () => const AnnouncementsScreen(), height: 1300, textToo: true),
    _Case('announcement-detail', () => const AnnouncementDetailScreen(id: 'a1'), height: 800),
    _Case('meetings', () => const MeetingsScreen(), height: 1500),
    _Case('chat-inbox', () => const ChatInboxScreen(), height: 900, api: _chatInbox, textToo: true),
    _Case('chat-conversation', () => const ChatThreadScreen(threadId: threadId), height: 1000, api: _chatThread, textToo: true),
    _Case('chat-new', () => const ChatNewScreen(), height: 900, api: _chatNew),
    _Case('documents', () => const DocumentsScreen(), height: 1500, api: _docs, textToo: true),
    _Case('live-bus', () => const LiveBusScreen(), height: 1900, api: _bus, textToo: true),
    _Case('library', () => const LibraryScreen(), height: 800),
  ];

  for (final c in cases) {
    testWidgets('${c.name} light', (tester) => _render(tester, c, 'light', brightness: Brightness.light), skip: _skip != null);
    testWidgets('${c.name} dark', (tester) => _render(tester, c, 'dark', brightness: Brightness.dark), skip: _skip != null);
    if (c.textToo) testWidgets('${c.name} text200', (tester) => _render(tester, c, 'text200', brightness: Brightness.light, textScale: 2), skip: _skip != null);
  }
}
