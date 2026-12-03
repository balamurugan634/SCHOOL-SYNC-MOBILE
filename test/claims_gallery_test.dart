import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/storage/secure_store.dart';
import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/features/auth/session.dart';
import 'package:schoolsync/features/claims/claim_detail_screen.dart';
import 'package:schoolsync/features/claims/claim_form_screen.dart';
import 'package:schoolsync/features/claims/claims_access.dart';
import 'package:schoolsync/features/claims/claims_screen.dart';

import 'claims_support.dart';
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart' show FixedSession;

/// Pictures of the expense claim screens (real theme, real fonts, no emulator): the list, the approvers' queue, accounts' payments, a claim
/// with its lines and receipts, the approval and payment sheets, and the claim form.
///
/// Not part of the normal test run. Render with:
///
///     CLAIMS_GALLERY=1 flutter test test/claims_gallery_test.dart
///     (optional) CLAIMS_GALLERY_OUT=/some/folder     default build/claims-gallery
///     (optional) GALLERY_WIDTH=360
///
/// Every screen is written three times: `<name>-light.png`, `<name>-dark.png` and `<name>-text130.png` (light, 130 % text, the app's cap).
final String? _skip = Platform.environment['CLAIMS_GALLERY'] == '1' ? null : 'Set CLAIMS_GALLERY=1 to render the claims gallery.';
final String _out = Platform.environment['CLAIMS_GALLERY_OUT'] ?? 'build/claims-gallery';
final double _width = double.parse(Platform.environment['GALLERY_WIDTH'] ?? '390');
const double _ratio = 2;
const _brand = Color(0xFF1B6B4F);

class _Shot {
  const _Shot(this.name, this.height, this.role, this.screen, this.api, {this.after});
  final String name;
  final double height;
  final String role;
  final Widget Function() screen;
  final FakeApi Function() api;
  final Future<void> Function(WidgetTester tester)? after;
}

List<Json> _mineRows() => [
  claimRow(id: 'c1', no: 'EC-2026-0014', title: 'Science fair travel, Chennai', status: 'returned', mine: true, total: 185000, lines: 3),
  claimRow(id: 'c2', no: 'EC-2026-0013', title: 'Lab stationery', status: 'submitted', mine: true, total: 64050, lines: 2),
  claimRow(id: 'c3', no: 'EC-2026-0012', title: 'Annual day decoration', status: 'approved', mine: true, total: 420000, approved: 395000, lines: 5, salaryMonth: '2026-12'),
  claimRow(id: 'c4', no: 'EC-2026-0011', title: 'Printing of worksheets', status: 'paid', mine: true, total: 98000, approved: 98000, lines: 1, payMode: 'bank', paidOn: '2026-11-05'),
  claimRow(id: 'c5', no: 'EC-2026-0010', title: 'Taxi to the district meet', status: 'rejected', mine: true, total: 30000, lines: 1),
  claimRow(id: 'c6', no: 'EC-2026-0009', title: 'Refreshments for the PTA meeting', status: 'draft', mine: true, total: 52000, lines: 2),
];

List<Json> _queueRows() => [
  claimRow(id: 'c1', no: 'EC-2026-0016', title: 'Science fair travel, Chennai', total: 185000, lines: 3, warnings: 1, who: 'Ravi Kumar'),
  claimRow(id: 'c2', no: 'EC-2026-0015', title: 'Sports day refreshments', total: 124000, lines: 4, who: 'Asha Rao'),
  claimRow(id: 'c3', no: 'EC-2026-0014', title: 'Chemicals for the lab', total: 76500, lines: 2, who: 'Meena Iyer'),
];

List<Json> _payRows() => [
  claimRow(id: 'c1', no: 'EC-2026-0012', title: 'Annual day decoration', status: 'approved', total: 420000, approved: 395000, lines: 5, who: 'Ravi Kumar'),
  claimRow(id: 'c2', no: 'EC-2026-0011', title: 'Printing of worksheets', status: 'approved', total: 98000, approved: 98000, lines: 1, who: 'Asha Rao'),
  claimRow(id: 'c3', no: 'EC-2026-0010', title: 'Taxi to the district meet', status: 'approved', total: 30000, approved: 30000, lines: 1, who: 'Meena Iyer'),
];

FakeApi _api({bool approver = false, bool accounts = false, List<Json>? mine, List<Json>? queue, Json? detail}) => claimsApi(approver: approver, accounts: accounts, mine: mine ?? _mineRows(), queue: queue, detail: detail);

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
  final api = shot.api();
  final key = GlobalKey();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [sessionProvider.overrideWith(() => FixedSession(claimsMe(shot.role))), apiClientProvider.overrideWithValue(clientFor(api)), secureStoreProvider.overrideWithValue(SecureStore(MemorySecureKv()))],
      child: RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(_brand, brightness),
          builder: (context, child) {
            const bar = EdgeInsets.only(top: 28, bottom: 12);
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(padding: bar, viewPadding: bar, textScaler: TextScaler.linear(textScale)),
              child: child!,
            );
          },
          home: shot.screen(),
        ),
      ),
    ),
  );
  await settle(tester);
  if (shot.after != null) {
    await shot.after!(tester);
    await settle(tester);
  }
  expect(tester.takeException(), isNull, reason: '${shot.name} $suffix threw');
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await _save(tester, () => boundary.toImage(pixelRatio: _ratio), shot.name, suffix);
  debugDisableShadows = true;
}

void _gallery(_Shot shot) {
  testWidgets('${shot.name} light', skip: _skip != null, (t) => _render(t, shot, 'light', Brightness.light, 1));
  testWidgets('${shot.name} dark', skip: _skip != null, (t) => _render(t, shot, 'dark', Brightness.dark, 1));
  testWidgets('${shot.name} text130', skip: _skip != null, (t) => _render(t, shot, 'text130', Brightness.light, 1.3));
}

Json _detail({String status = 'submitted', bool mine = false, Json can = const {}, int? approved, String? note, List<Json> warnings = const []}) => claimDetailJson(status: status, mine: mine, can: can, approved: approved, decisionNote: note, warnings: warnings);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  _gallery(_Shot('claims-mine', 1000, 'teacher', () => const ClaimsScreen(), () => _api()));
  _gallery(_Shot('claims-queue', 1000, 'principal', () => const ClaimsScreen(initialTab: ClaimsTab.approve), () => _api(approver: true, queue: _queueRows())));
  _gallery(_Shot('claims-pay', 1000, 'accountant', () => const ClaimsScreen(initialTab: ClaimsTab.pay), () => _api(accounts: true, queue: _payRows()), after: (t) async {
    await t.tap(find.byType(Checkbox).first);
  }));
  _gallery(_Shot('claims-empty', 700, 'teacher', () => const ClaimsScreen(), () => _api(mine: [])));
  _gallery(_Shot(
    'claim-detail-returned',
    1900,
    'teacher',
    () => const ClaimDetailScreen(claimId: 'c1'),
    () => _api(
      detail: _detail(status: 'returned', mine: true, note: 'Please add the bill for the lunch and split the taxi fare.', can: {'edit': true, 'submit': true, 'delete': false}, warnings: [
        {'code': 'DUPLICATE', 'message': 'Line 2 looks like a line already claimed on 12 Nov (same date, amount and vendor)', 'lineIndex': 1},
      ]),
    ),
  ));
  _gallery(_Shot('claim-detail-approver', 1900, 'principal', () => const ClaimDetailScreen(claimId: 'c1'), () => _api(approver: true, detail: _detail(can: {'approve': true, 'reject': true, 'return': true}, warnings: [
    {'code': 'OVER_LIMIT', 'message': 'Travel is over its limit of ₹5,000 per claim', 'lineIndex': null},
  ]))));
  _gallery(_Shot('claim-approve-sheet', 1100, 'principal', () => const ClaimDetailScreen(claimId: 'c1'), () => _api(approver: true, detail: _detail(can: {'approve': true, 'reject': true, 'return': true})), after: (t) async {
    await t.tap(find.text('Approve'));
    await settle(t);
    await t.enterText(find.widgetWithText(TextField, 'Allowed amount').first, '900');
    await t.pump();
  }));
  _gallery(_Shot('claim-pay-sheet', 1000, 'accountant', () => const ClaimDetailScreen(claimId: 'c1'), () => _api(accounts: true, detail: _detail(status: 'approved', approved: 115000, can: {'pay': true})), after: (t) async {
    await t.tap(find.text('Pay'));
  }));
  _gallery(_Shot('claim-detail-paid', 1900, 'teacher', () => const ClaimDetailScreen(claimId: 'c1'), () => _api(detail: _detail(status: 'approved', mine: true, approved: 115000, note: 'Return fare only for the bus.'))));
  _gallery(_Shot('claim-form-new', 1400, 'teacher', () => const ClaimFormScreen(), () => _api()));
  _gallery(_Shot('claim-form-filled', 1400, 'teacher', () => const ClaimFormScreen(), () => _api(), after: (t) async {
    await t.enterText(find.widgetWithText(TextField, 'Title'), 'Science fair travel');
    await t.enterText(find.widgetWithText(TextField, 'What was it for?'), 'Bus tickets to Chennai');
    await t.enterText(find.widgetWithText(TextField, 'Amount'), '6000');
    await t.enterText(find.widgetWithText(TextField, 'Shop or vendor'), 'TNSTC');
    await t.tap(find.text('Choose a category'));
    await settle(t);
    await t.tap(find.text('Travel'));
  }));
  _gallery(_Shot('claim-form-category', 1400, 'teacher', () => const ClaimFormScreen(), () => _api(), after: (t) async {
    await t.tap(find.text('Choose a category'));
  }));
  _gallery(_Shot('claim-form-errors', 1400, 'teacher', () => const ClaimFormScreen(), () => _api(), after: (t) async {
    await t.tap(find.text('Send for approval'));
  }));
}
