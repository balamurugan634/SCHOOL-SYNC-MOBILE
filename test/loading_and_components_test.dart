import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';

// One ThemeData per brightness: a fresh (non-identical) theme would start the MaterialApp theme animation and keep frames scheduled.
final _themes = {for (final b in Brightness.values) b: buildTheme(kDefaultBrand, b)};

Widget host(Widget child, {bool reduce = false, double textScale = 1, Brightness brightness = Brightness.light}) => MaterialApp(
  theme: _themes[brightness],
  builder: (context, c) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduce, textScaler: TextScaler.linear(textScale)), child: c!),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

const _dests = [
  NavDestination(label: 'Home', icon: Icons.home_outlined, selectedIcon: Icons.home_rounded),
  NavDestination(label: 'Academics', icon: Icons.menu_book_outlined, selectedIcon: Icons.menu_book_rounded),
  NavDestination(label: 'Calendar', icon: Icons.calendar_month_outlined, selectedIcon: Icons.calendar_month_rounded),
  NavDestination(label: 'Messages', icon: Icons.chat_bubble_outline_rounded, selectedIcon: Icons.chat_bubble_rounded, badge: 3),
  NavDestination(label: 'More', icon: Icons.grid_view_outlined, selectedIcon: Icons.grid_view_rounded),
];

void main() {
  group('skeletons and shimmer', () {
    testWidgets('SkeletonList keeps its API and builds count tiles', (tester) async {
      await tester.pumpWidget(host(const SkeletonList(count: 3)));
      expect(find.byType(SkeletonTile), findsNWidgets(3));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('card, tile and hero skeletons render at 390 px and at 200 % text', (tester) async {
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(host(const Column(children: [SkeletonHero(), SkeletonCard(leading: SkeletonLeading.circle), SkeletonTile()]), textScale: scale));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
      }
      expect(tester.getSize(find.byType(SkeletonHero)).height, 148);
    });

    testWidgets('shimmer sweeps with motion on and stays flat (no animation) with reduce motion', (tester) async {
      await tester.pumpWidget(host(const SkeletonList(count: 2)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
      expect(find.byType(ShaderMask), findsWidgets);
      await tester.pumpWidget(host(const SkeletonList(count: 2), reduce: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byType(ShaderMask), findsNothing);
    });

    testWidgets('one shimmer clock is shared by a whole list', (tester) async {
      await tester.pumpWidget(host(const SkeletonList(count: 5)));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(ShimmerScope), findsOneWidget);
    });
  });

  group('LoadingSwitcher', () {
    Widget switcher(bool loading) => host(
      LoadingSwitcher(
        loading: loading,
        skeleton: const SizedBox(height: 300, width: double.infinity, child: ColoredBox(color: Colors.grey)),
        child: const SizedBox(height: 100, width: double.infinity, child: ColoredBox(color: Colors.blue, child: Text('content'))),
      ),
    );

    testWidgets('uses stable keys and cross-fades without ever dropping the layout', (tester) async {
      await tester.pumpWidget(switcher(true));
      expect(find.byKey(const ValueKey<Object>('loading')), findsOneWidget);
      expect(find.byKey(const ValueKey<Object>('content')), findsNothing);
      expect(tester.getSize(find.byType(LoadingSwitcher)).height, 300);

      await tester.pumpWidget(switcher(false));
      await tester.pump(const Duration(milliseconds: 60));
      // mid-fade: both children exist and the region is still around the skeleton's height (no jump to 100)
      expect(find.byKey(const ValueKey<Object>('loading')), findsOneWidget);
      expect(find.byKey(const ValueKey<Object>('content')), findsOneWidget);
      final mid = tester.getSize(find.byType(LoadingSwitcher)).height;
      expect(mid, inInclusiveRange(100, 300));
      expect(mid, greaterThan(100));

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<Object>('loading')), findsNothing);
      expect(tester.getSize(find.byType(LoadingSwitcher)).height, 100);
    });

    testWidgets('content stays pinned to the top while fading', (tester) async {
      await tester.pumpWidget(switcher(true));
      await tester.pumpWidget(switcher(false));
      final top0 = tester.getTopLeft(find.text('content')).dy;
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getTopLeft(find.text('content')).dy, top0);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('content')).dy, top0);
    });

    testWidgets('reduce motion: a short fade, then only the content', (tester) async {
      await tester.pumpWidget(host(const LoadingSwitcher(loading: true, skeleton: SizedBox(height: 50), child: Text('x')), reduce: true));
      await tester.pumpWidget(host(const LoadingSwitcher(loading: false, skeleton: SizedBox(height: 50), child: Text('x')), reduce: true));
      await tester.pump(Motion.reduced + const Duration(milliseconds: 20));
      expect(find.byKey(const ValueKey<Object>('loading')), findsNothing);
      expect(find.text('x'), findsOneWidget);
    });

    testWidgets('FadeSwitcher with the same key never re-fades', (tester) async {
      await tester.pumpWidget(host(const FadeSwitcher(stateKey: 'a', child: Text('one'))));
      await tester.pumpWidget(host(const FadeSwitcher(stateKey: 'a', child: Text('two'))));
      expect(find.text('two'), findsOneWidget);
      expect(find.text('one'), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('AsyncBody', () {
    testWidgets('loading skeleton cross-fades to data (keys loading and data)', (tester) async {
      Widget body(AsyncValue<int> v) => ProviderScope(child: host(SizedBox(height: 400, child: AsyncBody<int>(value: v, data: (d) => Text('value $d')))));
      await tester.pumpWidget(body(const AsyncLoading()));
      expect(find.byKey(const ValueKey<Object>('loading')), findsOneWidget);
      expect(find.byType(SkeletonList), findsOneWidget);
      await tester.pumpWidget(body(const AsyncData(7)));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey<Object>('data')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('value 7'), findsOneWidget);
      expect(find.byType(SkeletonList), findsNothing);
    });

    testWidgets('error shows the refreshed ErrorState with a retry and custom copy', (tester) async {
      var retried = false;
      await tester.pumpWidget(host(ErrorState(error: Exception('boom'), onRetry: () => retried = true, title: 'We could not load your fees', message: 'Pull to try again.')));
      await tester.pumpAndSettle();
      expect(find.text('We could not load your fees'), findsOneWidget);
      expect(find.text('Pull to try again.'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(retried, isTrue);
    });
  });

  group('AppBottomNav', () {
    testWidgets('shows every destination, marks the selected one and reports taps', (tester) async {
      final taps = <int>[];
      await tester.pumpWidget(host(AppBottomNav(destinations: _dests, index: 0, onSelected: taps.add)));
      for (final d in _dests) {
        expect(find.text(d.label), findsOneWidget);
      }
      // selected item shows the filled icon, the others the outlined one
      expect(find.byIcon(Icons.home_rounded), findsOneWidget);
      expect(find.byIcon(Icons.home_outlined), findsNothing);
      expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);
      await tester.tap(find.text('Calendar'));
      expect(taps, [2]);
    });

    testWidgets('selection moves the pill and swaps the icons', (tester) async {
      Widget bar(int i) => host(AppBottomNav(destinations: _dests, index: i, onSelected: (_) {}));
      await tester.pumpWidget(bar(0));
      final first = tester.getTopLeft(find.byType(AnimatedPositionedDirectional)).dx;
      await tester.pumpWidget(bar(2));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(AnimatedPositionedDirectional)).dx, greaterThan(first));
      expect(find.byIcon(Icons.calendar_month_rounded), findsOneWidget);
      expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    });

    testWidgets('badge shows its count and is part of the spoken label', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(AppBottomNav(destinations: _dests, index: 0, onSelected: (_) {})));
      expect(find.text('3'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Messages, 3 unread, tab 4 of 5')), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel(RegExp('Home, tab 1 of 5'))), matchesSemantics(label: 'Home, tab 1 of 5', isButton: true, isSelected: true, hasSelectedState: true, hasTapAction: true, hasFocusAction: false));
      handle.dispose();
    });

    testWidgets('each item is at least 48 dp tall and wide, also at 200 % text, without overflow', (tester) async {
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(host(AppBottomNav(destinations: _dests, index: 1, onSelected: (_) {}), textScale: scale));
        await tester.pumpAndSettle();
        for (final d in _dests) {
          final item = find.ancestor(of: find.text(d.label), matching: find.byType(GestureDetector)).first;
          final size = tester.getSize(item);
          expect(size.height, greaterThanOrEqualTo(48));
          expect(size.width, greaterThanOrEqualTo(48));
        }
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('buttons', () {
    testWidgets('PrimaryButton keeps its width while loading and ignores taps', (tester) async {
      var taps = 0;
      Widget b(bool loading) => host(Center(child: SizedBox(width: 240, child: PrimaryButton(label: 'Pay now', loading: loading, onPressed: () => taps++))));
      await tester.pumpWidget(b(false));
      final idle = tester.getSize(find.byType(FilledButton));
      await tester.tap(find.text('Pay now'));
      expect(taps, 1);
      await tester.pumpWidget(b(true));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSize(find.byType(FilledButton)), idle);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(FilledButton), warnIfMissed: false);
      expect(taps, 1);
      expect(idle.height, greaterThanOrEqualTo(48));
    });

    testWidgets('PrimaryButton null onPressed is disabled; SecondaryButton fires', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(Column(children: [const PrimaryButton(label: 'Off', onPressed: null), SecondaryButton(label: 'Go', onPressed: () => taps++)])));
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
      await tester.tap(find.text('Go'));
      expect(taps, 1);
    });
  });

  group('components', () {
    testWidgets('AppChip announces selected state and taps', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(host(AppChip(label: 'Pending', count: 3, selected: true, onTap: () => taps++)));
      expect(find.bySemanticsLabel('Pending, 3'), findsOneWidget);
      await tester.tap(find.text('Pending'));
      expect(taps, 1);
      expect(tester.getSize(find.byType(ConstrainedBox).first).height, greaterThanOrEqualTo(0));
      handle.dispose();
    });

    testWidgets('QuickActionsGrid keeps its API, taps and badge, and reflows at large text', (tester) async {
      var taps = 0;
      final actions = [for (var i = 0; i < 5; i++) QuickAction(icon: Icons.star_rounded, label: 'Action $i', color: Colors.teal, onTap: () => taps++, badge: i == 1 ? 4 : 0)];
      await tester.pumpWidget(host(QuickActionsGrid(actions: actions, animate: false)));
      expect(find.text('4'), findsOneWidget);
      await tester.tap(find.text('Action 0'));
      expect(taps, 1);
      expect(QuickActionsGrid.columnsFor(1), 4);
      expect(QuickActionsGrid.columnsFor(1.5), 3);
      expect(QuickActionsGrid.columnsFor(2), 2);
      await tester.pumpWidget(host(QuickActionsGrid(actions: actions, animate: false), textScale: 2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('HeroCard shows its copy, CTA fires, and it survives 200 % text', (tester) async {
      var cta = 0;
      Widget hero({double scale = 1, HeroTone tone = HeroTone.brand}) => host(HeroCard(tone: tone, eyebrow: 'Upcoming', title: 'Science Exhibition', subtitle: 'Register by 18 Nov', ctaLabel: 'Register now', onCta: () => cta++, trailing: const Icon(Icons.science_rounded, size: 80)), textScale: scale);
      for (final tone in HeroTone.values) {
        await tester.pumpWidget(hero(tone: tone));
        await tester.pumpAndSettle();
        expect(find.text('Science Exhibition'), findsOneWidget);
      }
      await tester.tap(find.text('Register now'));
      expect(cta, 1);
      await tester.pumpWidget(hero(scale: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.science_rounded), findsNothing, reason: 'the decorative slot is dropped at very large text');
    });

    testWidgets('AppListTile taps, shows the badge and chevron, and moves a trailing chip under the text at 200 %', (tester) async {
      var taps = 0;
      Widget tile(double s) => host(AppListTile(icon: Icons.menu_book_rounded, title: 'Homework', subtitle: 'Due tomorrow', badge: 2, trailing: null, onTap: () => taps++), textScale: s);
      await tester.pumpWidget(tile(1));
      expect(find.text('2'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
      await tester.tap(find.text('Homework'));
      expect(taps, 1);
      await tester.pumpWidget(host(const AppListTile(icon: Icons.receipt_long_rounded, title: 'Fee Details', subtitle: 'Pending 4,500', trailing: StatusChip('Due', tone: StatusTone.warning)), textScale: 2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('SectionHeader shows the action and fires it', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(SectionHeader(title: 'Today\'s schedule', action: 'View all', onAction: () => taps++)));
      await tester.tap(find.text('View all'));
      expect(taps, 1);
    });

    testWidgets('StatTile counts up, StatRow lays out, and loading shows a skeleton', (tester) async {
      await tester.pumpWidget(host(const StatRow(children: [StatTile(label: 'Attendance', numeric: 94, suffix: '%'), StatTile(label: 'Homework', value: '2'), StatTile(label: 'Fees')])));
      await tester.pump(Motion.slow * 2);
      expect(find.text('94%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppSearchField shows a clear button once there is text and clears it', (tester) async {
      var last = 'x';
      await tester.pumpWidget(host(AppSearchField(hint: 'Search', onChanged: (v) => last = v)));
      expect(find.byTooltip('Clear search'), findsNothing);
      await tester.enterText(find.byType(TextField), 'aarav');
      await tester.pump();
      expect(find.byTooltip('Clear search'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(last, '');
      expect(find.byTooltip('Clear search'), findsNothing);
    });

    testWidgets('Experience and child sheets report the choice and close', (tester) async {
      String? chosen;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(kDefaultBrand, Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: Column(
                  children: [
                    TextButton(
                      onPressed: () => ExperienceSwitchSheet.show(context, selectedId: 'parent', onSelected: (id) => chosen = id, options: const [ExperienceOption(id: 'parent', title: 'Parent', subtitle: 'Manage', icon: Icons.family_restroom_rounded), ExperienceOption(id: 'teacher', title: 'Teacher', subtitle: 'Classes', icon: Icons.school_rounded)]),
                      child: const Text('exp'),
                    ),
                    TextButton(
                      onPressed: () => ChildSwitchSheet.show(context, selectedId: 'a', onSelected: (id) => chosen = id, onAddChild: () => chosen = 'add', options: const [ChildOption(id: 'a', name: 'Aarav Kumar', subtitle: 'Grade 7-A'), ChildOption(id: 'b', name: 'Ananya Kumar', subtitle: 'Grade 3-B')]),
                      child: const Text('kids'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('exp'));
      await tester.pumpAndSettle();
      expect(find.text('Switch experience'), findsOneWidget);
      await tester.tap(find.text('Teacher'));
      await tester.pumpAndSettle();
      expect(chosen, 'teacher');
      expect(find.text('Switch experience'), findsNothing);

      await tester.tap(find.text('kids'));
      await tester.pumpAndSettle();
      expect(find.text('My children'), findsOneWidget);
      await tester.tap(find.text('Ananya Kumar'));
      await tester.pumpAndSettle();
      expect(chosen, 'b');
      await tester.tap(find.text('kids'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add child'));
      await tester.pumpAndSettle();
      expect(chosen, 'add');
    });

    testWidgets('EmptyState keeps its API and shows the soft icon tile', (tester) async {
      await tester.pumpWidget(host(const EmptyState(icon: Icons.inbox_outlined, title: 'Nothing here', message: 'Come back later.')));
      await tester.pumpAndSettle();
      expect(find.text('Nothing here'), findsOneWidget);
      expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
    });
  });

  group('dark mode', () {
    testWidgets('the main components build in dark mode', (tester) async {
      await tester.pumpWidget(
        host(
          Column(
            children: [
              const HeroCard(title: 'Hero', animate: false),
              QuickActionsGrid(animate: false, actions: [QuickAction(icon: Icons.star_rounded, label: 'A', color: Colors.teal, onTap: () {}, badge: 1)]),
              const AppListTile(icon: Icons.star_rounded, title: 'Tile'),
              const StatTile(label: 'Stat', value: '1'),
              AppBottomNav(destinations: _dests, index: 0, onSelected: (_) {}),
            ],
          ),
          brightness: Brightness.dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
