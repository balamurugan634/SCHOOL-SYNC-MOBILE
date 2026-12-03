import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';

import 'support/bus_app.dart';
import 'support/bus_support.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';

/// Pictures of the whole signed-in shell (status bar inset, content, floating tabs) on a 360 x 800 dp phone with a camera notch,
/// at normal text and at 200 % system text (the app caps it), at the top of the page and scrolled so content passes under the
/// status bar. Not part of the normal run:
///
///     SHELL_GALLERY=1 flutter test test/shell_fit_gallery_test.dart     (output: build/shell-fit, or SHELL_GALLERY_OUT)
final String? _skip = Platform.environment['SHELL_GALLERY'] == '1' ? null : 'Set SHELL_GALLERY=1 to render the shell gallery.';
final String _out = Platform.environment['SHELL_GALLERY_OUT'] ?? 'build/shell-fit';
final double _w = double.parse(Platform.environment['GALLERY_WIDTH'] ?? '360');
const double _h = 800;

Future<void> _shot(WidgetTester tester, String role, String name, {double text = 1, double scrollBy = 0, Brightness brightness = Brightness.light}) async {
  PlayOnce.reset();
  tester.view.padding = const FakeViewPadding(top: 30 * 3, bottom: 14 * 3);
  tester.view.viewPadding = const FakeViewPadding(top: 30 * 3, bottom: 14 * 3);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  final api = BusFakeApi()..fallback = serveFixtures;
  api.on('GET /notifications/unread-count', {'unread': 3});
  await pumpRealApp(tester, api: api, me: loadMe(role), textScale: text, fit: true, brightness: brightness, size: Size(_w * 3, _h * 3));
  for (var i = 0; i < 25; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (scrollBy > 0) {
    await tester.drag(find.byType(Scrollable).first, Offset(0, -scrollBy));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  expect(tester.takeException(), isNull, reason: name);
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final bytes = await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & Size(_w * 3, _h * 3), pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  Directory(_out).createSync(recursive: true);
  File('$_out/$name.png').writeAsBytesSync(bytes!);
  await leaveApp(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });
  for (final role in ['student', 'parent', 'teacher', 'principal']) {
    testWidgets('$role top', (t) => _shot(t, role, '$role-top'), skip: _skip != null);
    testWidgets('$role scrolled', (t) => _shot(t, role, '$role-scrolled', scrollBy: 420), skip: _skip != null);
    testWidgets('$role text200', (t) => _shot(t, role, '$role-text200', text: 2), skip: _skip != null);
  }
}
