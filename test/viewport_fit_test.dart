import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';

import 'support/fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  group('fitTextScaler', () {
    double at(double system, double width) => fitTextScaler(TextScaler.linear(system), width).scale(100) / 100;

    test('normal text is unchanged on a wide phone and a little smaller on a narrow one', () {
      expect(at(1, 411), closeTo(1, .001));
      expect(at(1, 390), closeTo(1, .001));
      expect(at(1, 360), closeTo(.96, .001));
      expect(at(1, 320), closeTo(.92, .001));
      expect(at(1, 280), closeTo(.92, .001), reason: 'never below the floor');
    });

    test('system text is capped at ${kMaxTextScale}x (then eased on narrow phones)', () {
      expect(at(2, 411), closeTo(kMaxTextScale, .001));
      expect(at(2, 360), closeTo(kMaxTextScale * .96, .001));
      expect(at(1.15, 411), closeTo(1.15, .001));
    });
  });

  testWidgets('FitText never breaks a word in two: the label shrinks to fit instead', (tester) async {
    Future<double> heightIn(double width, String text) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: width,
              child: FitText(text, maxLines: 2, style: const TextStyle(fontSize: 14, fontFamily: kFontSans)),
            ),
          ),
        ),
      );
      return tester.renderObject<RenderParagraph>(find.byType(RichText)).size.height;
    }

    final oneLine = await heightIn(300, 'Attendance');
    // 62 dp is narrower than "Attendance" at 14 sp: a plain Text would break it ("Attendanc" / "e") and be two lines tall.
    expect(await heightIn(62, 'Attendance'), lessThanOrEqualTo(oneLine * 1.05));
    // Words that can wrap at a space still do.
    expect(await heightIn(62, 'Apply for leave'), greaterThan(oneLine * 1.5));
  });

  group('StatusBarScrim', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.padding = const FakeViewPadding(top: 90);
      tester.view.viewPadding = const FakeViewPadding(top: 90);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(kDefaultBrand, Brightness.light),
          home: Scaffold(
            body: StatusBarScrim(
              child: ListView(children: [for (var i = 0; i < 40; i++) SizedBox(height: 60, child: Text('row $i'))]),
            ),
          ),
        ),
      );
    }

    double opacity(WidgetTester tester) => tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;

    testWidgets('is invisible at the top of the page and appears once content has scrolled under the status bar', (tester) async {
      await pump(tester);
      expect(opacity(tester), 0);
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pump();
      expect(opacity(tester), 1);
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pump();
      expect(opacity(tester), 0);
    });

    testWidgets('covers the status bar area and lets touches through', (tester) async {
      await pump(tester);
      final box = tester.getRect(find.descendant(of: find.byType(IgnorePointer), matching: find.byType(DecoratedBox)).first);
      expect(box.top, 0);
      expect(box.height, greaterThanOrEqualTo(30));
    });
  });
}
