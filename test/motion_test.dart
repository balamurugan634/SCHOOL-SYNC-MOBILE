import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';

// One ThemeData per brightness: a fresh (non-identical) theme would start the MaterialApp theme animation and keep frames scheduled.
final _themes = {for (final b in Brightness.values) b: buildTheme(kDefaultBrand, b)};

Widget host(Widget child, {bool reduce = false, double textScale = 1, Brightness brightness = Brightness.light}) => MaterialApp(
  theme: _themes[brightness],
  builder: (context, c) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduce, textScaler: TextScaler.linear(textScale)), child: c!),
  home: Scaffold(body: Center(child: child)),
);

// the badge's own pop transition (the Scaffold also owns a ScaleTransition for its FAB, so look inside the badge)
final popFinder = find.descendant(of: find.byType(AnimatedBadge), matching: find.byType(ScaleTransition)).last;

double opacityOf(WidgetTester tester, Finder f) => tester.widget<Opacity>(find.descendant(of: f, matching: find.byType(Opacity)).first).opacity;

void main() {
  setUp(PlayOnce.reset);

  group('reduceMotion', () {
    testWidgets('follows MediaQuery.disableAnimations', (tester) async {
      late bool seen;
      await tester.pumpWidget(host(Builder(builder: (c) => Text('${seen = reduceMotion(c)}'))));
      expect(seen, isFalse);
      await tester.pumpWidget(host(Builder(builder: (c) => Text('${seen = reduceMotion(c)}')), reduce: true));
      expect(seen, isTrue);
    });
  });

  group('constants', () {
    test('durations sit in the specified bands and curves are decelerating', () {
      expect(Motion.fast.inMilliseconds, inInclusiveRange(120, 160));
      expect(Motion.base.inMilliseconds, inInclusiveRange(220, 280));
      expect(Motion.slow.inMilliseconds, inInclusiveRange(350, 450));
      expect(Motion.page.inMilliseconds, lessThanOrEqualTo(250));
      expect(Motion.emphasized.transform(.5), greaterThan(.5));
    });
  });

  group('FadeSlideIn', () {
    testWidgets('starts transparent and low, ends opaque and in place', (tester) async {
      await tester.pumpWidget(host(const FadeSlideIn(child: SizedBox(key: Key('box'), width: 50, height: 50))));
      final start = tester.getTopLeft(find.byKey(const Key('box')));
      expect(opacityOf(tester, find.byType(FadeSlideIn)), 0);
      await tester.pump(Motion.base * 2);
      expect(opacityOf(tester, find.byType(FadeSlideIn)), 1);
      expect(tester.getTopLeft(find.byKey(const Key('box'))).dy, lessThan(start.dy));
    });

    testWidgets('reduce motion: a short fade and no movement', (tester) async {
      await tester.pumpWidget(host(const FadeSlideIn(delay: Duration(milliseconds: 300), child: SizedBox(key: Key('box'), width: 50, height: 50)), reduce: true));
      final start = tester.getTopLeft(find.byKey(const Key('box')));
      await tester.pump(Motion.reduced ~/ 2);
      final mid = tester.getTopLeft(find.byKey(const Key('box')));
      expect(mid, start, reason: 'no slide');
      expect(opacityOf(tester, find.byType(FadeSlideIn)), inExclusiveRange(0, 1));
      await tester.pump(Motion.reduced);
      expect(opacityOf(tester, find.byType(FadeSlideIn)), 1, reason: 'the delay is dropped');
    });

    testWidgets('once: plays the first time only', (tester) async {
      await tester.pumpWidget(host(const FadeSlideIn(once: 'k', child: Text('a'))));
      expect(opacityOf(tester, find.byType(FadeSlideIn)), 0);
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(const Column(key: Key('other'), children: [FadeSlideIn(once: 'k', child: Text('b'))])));
      expect(find.byType(Opacity), findsNothing, reason: 'second use of the key renders the child directly');
      expect(find.text('b'), findsOneWidget);
    });
  });

  group('Staggered', () {
    test('delay grows by the step and stops at the cap', () {
      expect(Staggered.delayFor(0), Duration.zero);
      expect(Staggered.delayFor(3, step: const Duration(milliseconds: 50)), const Duration(milliseconds: 150));
      expect(Staggered.delayFor(40, step: const Duration(milliseconds: 50), maxAnimated: 8), const Duration(milliseconds: 350));
      expect(Staggered.delayFor(-2), Duration.zero);
    });

    testWidgets('only the first maxAnimated children animate', (tester) async {
      await tester.pumpWidget(host(SingleChildScrollView(child: Staggered(maxAnimated: 4, children: [for (var i = 0; i < 20; i++) SizedBox(height: 10, child: Text('$i'))]))));
      expect(find.byType(FadeSlideIn), findsNWidgets(4));
      expect(find.byType(Text), findsNWidgets(20));
      await tester.pumpAndSettle();
    });

    testWidgets('wrap keeps order and count', (tester) async {
      final out = Staggered.wrap([for (var i = 0; i < 10; i++) Text('$i')], maxAnimated: 3);
      expect(out, hasLength(10));
      expect(out.take(3).every((w) => w is FadeSlideIn), isTrue);
      expect(out.skip(3).every((w) => w is Text), isTrue);
    });
  });

  group('PressScale', () {
    testWidgets('tapping calls onTap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(PressScale(onTap: () => taps++, child: const SizedBox(width: 80, height: 48, child: Text('go')))));
      await tester.tap(find.text('go'));
      expect(taps, 1);
    });

    testWidgets('scales down while held and back on release', (tester) async {
      await tester.pumpWidget(host(PressScale(onTap: () {}, child: const SizedBox(width: 80, height: 48, child: Text('go')))));
      final g = await tester.startGesture(tester.getCenter(find.text('go')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, .97);
      await g.up();
      await tester.pump();
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('reduce motion swaps the scale for a fade', (tester) async {
      await tester.pumpWidget(host(PressScale(onTap: () {}, child: const SizedBox(width: 80, height: 48, child: Text('go'))), reduce: true));
      expect(find.byType(AnimatedScale), findsNothing);
      expect(find.byType(AnimatedOpacity), findsOneWidget);
    });

    testWidgets('exposes a button with its label', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(PressScale(onTap: () {}, semanticLabel: 'Open fees', child: const SizedBox(width: 80, height: 48))));
      expect(tester.getSemantics(find.byType(PressScale)), matchesSemantics(label: 'Open fees', isButton: true, hasTapAction: true, hasEnabledState: true, isEnabled: true, hasLongPressAction: false));
      handle.dispose();
    });
  });

  group('AnimatedCount', () {
    testWidgets('counts up from zero to the end value', (tester) async {
      await tester.pumpWidget(host(const AnimatedCount(value: 94, suffix: '%')));
      expect(find.text('0%'), findsOneWidget);
      await tester.pump(Motion.slow ~/ 2);
      final mid = int.parse(tester.widget<Text>(find.byType(Text)).data!.replaceAll('%', ''));
      expect(mid, inExclusiveRange(0, 94));
      await tester.pump(Motion.slow);
      expect(find.text('94%'), findsOneWidget);
    });

    testWidgets('moves from the old value to the new one', (tester) async {
      await tester.pumpWidget(host(const AnimatedCount(value: 10)));
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(const AnimatedCount(value: 20)));
      await tester.pump(Motion.slow ~/ 3);
      final mid = int.parse(tester.widget<Text>(find.byType(Text)).data!);
      expect(mid, inExclusiveRange(10, 20));
      await tester.pumpAndSettle();
      expect(find.text('20'), findsOneWidget);
    });

    testWidgets('reduce motion shows the end value at once; decimals and formatter work', (tester) async {
      await tester.pumpWidget(host(const AnimatedCount(value: 12.5, decimals: 1, prefix: 'Rs '), reduce: true));
      expect(find.text('Rs 12.5'), findsOneWidget);
      await tester.pumpWidget(host(AnimatedCount(value: 4500, formatter: (v) => '${v.round()} INR'), reduce: true));
      expect(find.text('4500 INR'), findsOneWidget);
    });
  });

  group('AnimatedRing', () {
    testWidgets('paints, announces its percentage, and finishes', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(const AnimatedRing(value: .94, child: Text('94%'))));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('94 percent')), findsOneWidget);
      expect(find.text('94%'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('clamps out-of-range values and survives NaN', (tester) async {
      await tester.pumpWidget(host(const Column(children: [AnimatedRing(value: 3), AnimatedRing(value: double.nan)])));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('grows with large text so the number fits', (tester) async {
      await tester.pumpWidget(host(const AnimatedRing(value: .5, size: 80, child: Text('92% Overall')), textScale: 2));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(CustomPaint).last).width, greaterThan(80));
      expect(tester.takeException(), isNull);
    });
  });

  group('PulseDot', () {
    testWidgets('loops while active and stops with reduce motion', (tester) async {
      await tester.pumpWidget(host(const PulseDot()));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpWidget(host(const PulseDot(), reduce: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('inactive does not run and is removable without leaks', (tester) async {
      await tester.pumpWidget(host(const PulseDot(active: false)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(host(const SizedBox()));
      expect(tester.takeException(), isNull);
    });
  });

  group('AnimatedBadge', () {
    testWidgets('shows the count, caps at max and hides at zero', (tester) async {
      await tester.pumpWidget(host(const AnimatedBadge(count: 3)));
      expect(find.text('3'), findsOneWidget);
      await tester.pumpWidget(host(const AnimatedBadge(count: 250)));
      expect(find.text('99+'), findsOneWidget);
      await tester.pumpWidget(host(const AnimatedBadge(count: 0)));
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 0);
    });

    testWidgets('pops (scales above 1) when the count changes', (tester) async {
      await tester.pumpWidget(host(const AnimatedBadge(count: 1)));
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(const AnimatedBadge(count: 2)));
      await tester.pump(const Duration(milliseconds: 90));
      final pop = tester.widget<ScaleTransition>(popFinder).scale.value;
      expect(pop, greaterThan(1));
      await tester.pumpAndSettle();
      expect(tester.widget<ScaleTransition>(popFinder).scale.value, 1);
    });

    testWidgets('reduce motion does not pop', (tester) async {
      await tester.pumpWidget(host(const AnimatedBadge(count: 1), reduce: true));
      await tester.pumpWidget(host(const AnimatedBadge(count: 2), reduce: true));
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.widget<ScaleTransition>(popFinder).scale.value, 1);
    });
  });
}
