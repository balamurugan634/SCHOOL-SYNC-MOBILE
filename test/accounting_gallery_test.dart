import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/storage/secure_store.dart';
import 'package:schoolsync/core/util/format.dart' show appNow;
import 'package:schoolsync/features/accounting/accounting_entry.dart';
import 'package:schoolsync/features/accounting/accounting_screen.dart';
import 'package:schoolsync/features/accounting/cash_book_screen.dart';
import 'package:schoolsync/features/accounting/chart_screen.dart';
import 'package:schoolsync/features/accounting/ledger_screen.dart';
import 'package:schoolsync/features/accounting/statement_screens.dart';
import 'package:schoolsync/features/accounting/trial_balance_screen.dart';
import 'package:schoolsync/features/auth/session.dart';

import 'support/accounting_fixtures.dart';
import 'support/fake_api.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart' show FixedSession;
import 'support/payroll_fixtures.dart' show meWith;

/// Pictures of the accounting screens (real theme, real fonts, no emulator): the overview, the home card, the trial balance, profit and loss
/// (with a comparison), the balance sheet, the chart of accounts, a ledger, a voucher, the cash book, the period and download sheets.
///
/// Not part of the normal test run. Render with:
///
///     ACCOUNTING_GALLERY=1 flutter test test/accounting_gallery_test.dart
///     (optional) ACCOUNTING_GALLERY_OUT=/some/folder     default build/accounting-gallery
///     (optional) GALLERY_WIDTH=360
///
/// Every screen is written three times: `<name>-light.png`, `<name>-dark.png` and `<name>-text130.png` (light, 130 % text, the app's cap).
final String? _skip = Platform.environment['ACCOUNTING_GALLERY'] == '1' ? null : 'Set ACCOUNTING_GALLERY=1 to render the accounting gallery.';
final String _out = Platform.environment['ACCOUNTING_GALLERY_OUT'] ?? 'build/accounting-gallery';
final double _width = double.parse(Platform.environment['GALLERY_WIDTH'] ?? '390');
const double _ratio = 2;
const _brand = Color(0xFF0E5A63);

class _Shot {
  const _Shot(this.name, this.height, this.screen, {this.after});
  final String name;
  final double height;
  final Widget Function() screen;
  final Future<void> Function(WidgetTester tester)? after;
}

Future<void> _settle(WidgetTester tester, [int steps = 14]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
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
  final api = accountingApi();
  final key = GlobalKey();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        sessionProvider.overrideWith(() => FixedSession(meWith('principal', const {'ledger:view': 'school', 'ledger:export': 'school'}))),
        apiClientProvider.overrideWithValue(clientFor(api)),
        secureStoreProvider.overrideWithValue(SecureStore(MemorySecureKv())),
      ],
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
  await _settle(tester);
  if (shot.after != null) {
    await shot.after!(tester);
    await _settle(tester);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime Function() realNow;
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });
  setUp(() {
    realNow = appNow;
    appNow = () => DateTime(2026, 11, 23);
  });
  tearDown(() => appNow = realNow);

  _gallery(_Shot('accounts-overview', 1900, () => const AccountingScreen()));
  _gallery(
    _Shot(
      'accounts-home-card',
      420,
      () => const Scaffold(
        body: Padding(padding: EdgeInsets.fromLTRB(16, 56, 16, 0), child: AccountingHomeCard()),
      ),
    ),
  );
  _gallery(_Shot('accounts-trial-balance', 1100, () => const TrialBalanceScreen()));
  _gallery(
    _Shot(
      'accounts-trial-balance-open',
      1700,
      () => const TrialBalanceScreen(),
      after: (t) async {
        await t.tap(find.text('Current assets'));
        await _settle(t);
        await t.tap(find.text('Fold all groups'));
        await _settle(t);
        await t.tap(find.text('Open all groups'));
      },
    ),
  );
  _gallery(_Shot('accounts-profit-loss', 1500, () => const ProfitLossScreen()));
  _gallery(
    _Shot(
      'accounts-profit-loss-compare',
      1700,
      () => const ProfitLossScreen(),
      after: (t) async {
        await t.tap(find.text('Previous period'));
      },
    ),
  );
  _gallery(_Shot('accounts-balance-sheet', 1500, () => const BalanceSheetScreen()));
  _gallery(
    _Shot(
      'accounts-chart',
      900,
      () => const ChartScreen(),
      after: (t) async {
        await t.tap(find.text('Current assets'));
      },
    ),
  );
  _gallery(_Shot('accounts-ledger', 1300, () => const LedgerScreen(accountId: 'a-cash')));
  _gallery(
    _Shot(
      'accounts-voucher',
      1200,
      () => const LedgerScreen(accountId: 'a-cash'),
      after: (t) async {
        await t.tap(find.text('Load more'));
        await _settle(t);
        await t.tap(find.text('EXP-2026-0001'));
      },
    ),
  );
  _gallery(_Shot('accounts-cash-book', 1400, () => const CashBookScreen()));
  _gallery(
    _Shot(
      'accounts-period-sheet',
      900,
      () => const TrialBalanceScreen(),
      after: (t) async {
        await t.tap(find.text('FY 2026-27 so far'));
      },
    ),
  );
  _gallery(
    _Shot(
      'accounts-download-sheet',
      900,
      () => const ProfitLossScreen(),
      after: (t) async {
        await t.tap(find.byTooltip('Download profit and loss'));
      },
    ),
  );
}
