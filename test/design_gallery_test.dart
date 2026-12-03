import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/design/design.dart';

import 'support/fonts.dart';

/// The design-system gallery: every shared component of the mobile refresh rendered to PNG, straight from widget tests
/// (real theme, real bundled fonts, no emulator). It is documentation: look at the pictures when you change a token or a component.
///
/// Not part of the normal test run. Render with:
///
///     DESIGN_GALLERY=1 flutter test test/design_gallery_test.dart
///     (optional) DESIGN_GALLERY_OUT=/some/folder     default build/design-gallery
///
/// Three pages (foundations, home building blocks, states and navigation), each at 390 px width in light, dark and light at
/// 200 % text: `foundations-light.png`, `blocks-dark.png`, `states-text200.png`, and so on.
final String? _skip = Platform.environment['DESIGN_GALLERY'] == '1' ? null : 'Set DESIGN_GALLERY=1 to render the design gallery.';
final String _out = Platform.environment['DESIGN_GALLERY_OUT'] ?? 'build/design-gallery';

const double _width = 390;
const double _ratio = 2;

enum _Variant {
  light('light', Brightness.light, 1),
  dark('dark', Brightness.dark, 1),
  text200('text200', Brightness.light, 2);

  const _Variant(this.suffix, this.brightness, this.textScale);
  final String suffix;
  final Brightness brightness;
  final double textScale;
}

Future<void> _render(WidgetTester tester, String name, _Variant v, Widget Function(BuildContext) page, {Color brand = kDefaultBrand}) async {
  tester.view.physicalSize = const Size(_width * _ratio, 9000 * _ratio);
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(brand, v.brightness),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(v.textScale)), child: child!),
      home: Scaffold(
        body: SingleChildScrollView(
          child: RepaintBoundary(
            key: key,
            child: Builder(
              builder: (context) => ColoredBox(
                color: context.tokens.bg,
                child: Padding(padding: const EdgeInsets.fromLTRB(Gaps.page, 24, Gaps.page, 24), child: page(context)),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1600));
  await tester.pump(const Duration(milliseconds: 400));
  expect(tester.takeException(), isNull);
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  Directory(_out).createSync(recursive: true);
  File('$_out/$name-${v.suffix}.png').writeAsBytesSync(bytes!);
}

// ---------------------------------------------------------------------------------------------------------------
// Small helpers

Widget _title(BuildContext c, String text) => Padding(padding: const EdgeInsets.only(top: 28, bottom: 10), child: Text(text, style: c.text.labelMedium?.copyWith(color: c.tokens.textTertiary, letterSpacing: .6, fontWeight: FontWeight.w700)));

Widget _swatch(BuildContext c, String name, Color color, [Color? on]) {
  final fg = on ?? (color.computeLuminance() > .5 ? const Color(0xFF182B32) : Colors.white);
  return Container(
    width: 78,
    height: 54,
    padding: const EdgeInsets.all(6),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.tokens.border)),
    alignment: Alignment.bottomLeft,
    child: Text(name, style: TextStyle(fontFamily: kFontSans, fontSize: 10, height: 1.1, color: fg, fontWeight: FontWeight.w600)),
  );
}

Widget _wrap(List<Widget> children) => Wrap(spacing: 8, runSpacing: 8, children: children);

// ---------------------------------------------------------------------------------------------------------------
// Pages

Widget _foundations(BuildContext c) {
  final t = c.tokens;
  final b = t.brand;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Foundations', style: c.text.h1),
      Text('Tokens, type, buttons, chips and fields of the mobile refresh.', style: c.text.small),
      _title(c, 'BRAND (SCHOOL COLOUR)'),
      _wrap([
        _swatch(c, 'solid', b.solid, b.onSolid),
        _swatch(c, 'gradient start', b.gradientStart, b.onSolid),
        _swatch(c, 'bright', b.bright),
        _swatch(c, 'soft', b.soft, b.ink),
        _swatch(c, 'ink', b.ink, b.onSolid),
      ]),
      _title(c, 'ACCENT AND SEMANTIC'),
      _wrap([
        _swatch(c, 'accent', t.accent, t.onAccent),
        _swatch(c, 'accent bright', t.accentBright),
        _swatch(c, 'accent soft', t.accentSoft, t.accentInk),
        _swatch(c, 'success', t.success, Colors.white),
        _swatch(c, 'success tint', t.successTint, t.success),
        _swatch(c, 'warning', t.warningBright),
        _swatch(c, 'warning tint', t.warningTint, t.warning),
        _swatch(c, 'danger', t.danger, Colors.white),
        _swatch(c, 'danger tint', t.dangerTint, t.danger),
        _swatch(c, 'info', t.infoBlue, Colors.white),
        _swatch(c, 'info tint', t.infoBlueTint, t.infoBlue),
        _swatch(c, 'info bright', t.infoBright),
      ]),
      _title(c, 'NEUTRALS'),
      _wrap([
        _swatch(c, 'text', t.text, t.bg),
        _swatch(c, 'text 2', t.textSecondary, t.bg),
        _swatch(c, 'text 3', t.textTertiary, t.bg),
        _swatch(c, 'border', t.border),
        _swatch(c, 'subtle', t.subtle),
        _swatch(c, 'bg', t.bg),
        _swatch(c, 'surface', t.surface),
      ]),
      _title(c, 'TYPE SCALE'),
      Text('H1 Good morning, Aarav', style: c.text.h1),
      Text('H2 Today at a glance', style: c.text.h2),
      Text('H3 Science Exhibition', style: c.text.h3),
      Text('H4 Today\'s schedule', style: c.text.h4),
      const SizedBox(height: 4),
      Text('Body: Register by 18 Nov to join the exhibition.', style: c.text.body),
      Text('Small: Room 201, 08:30 - 09:15 AM', style: c.text.small),
      Text('Caption: Last updated 08:22 AM', style: c.text.caption.copyWith(color: t.textTertiary)),
      _title(c, 'BUTTONS'),
      PrimaryButton(label: 'Pay now', icon: Icons.lock_outline_rounded, onPressed: () {}),
      const SizedBox(height: 10),
      PrimaryButton(label: 'Signing in', loading: true, onPressed: () {}),
      const SizedBox(height: 10),
      const PrimaryButton(label: 'Disabled', onPressed: null),
      const SizedBox(height: 10),
      SecondaryButton(label: 'Download receipt', icon: Icons.download_rounded, onPressed: () {}),
      Align(alignment: Alignment.centerLeft, child: GhostButton(label: 'Skip for now', onPressed: () {})),
      _title(c, 'CHIPS AND BADGES'),
      _wrap([
        AppChip(label: 'All', selected: true, onTap: () {}),
        AppChip(label: 'Pending', count: 3, onTap: () {}),
        AppChip(label: 'Submitted', onTap: () {}),
        AppChip(label: 'Teachers', icon: Icons.school_outlined, onTap: () {}),
      ]),
      const SizedBox(height: 4),
      const Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          StatusChip('Present', tone: StatusTone.success, icon: Icons.check_rounded),
          StatusChip('Late', tone: StatusTone.warning),
          StatusChip('Absent', tone: StatusTone.danger),
          StatusChip('On route', tone: StatusTone.info),
          StatusChip('Today', tone: StatusTone.accent),
          StatusChip('Not started', tone: StatusTone.neutral),
        ],
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          const AnimatedBadge(count: 3),
          const SizedBox(width: 12),
          const AnimatedBadge(count: 120),
          const SizedBox(width: 12),
          const AnimatedBadge(count: 1, dot: true),
          const SizedBox(width: 24),
          PulseDot(color: t.success, semanticLabel: 'Live'),
          const SizedBox(width: 8),
          Text('Live', style: c.text.labelMedium),
        ],
      ),
      _title(c, 'SEARCH FIELD'),
      const AppSearchField(hint: 'Search by name or admission no.'),
      _title(c, 'OTHER SCHOOL COLOURS (HERO GRADIENT STAYS AA)'),
      for (final col in const [Color(0xFF7C3AED), Color(0xFFFF0066), Color(0xFFFFEB3B), Color(0xFF1B6B4F)])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Theme(
            data: buildTheme(col, c.theme.brightness),
            child: Builder(builder: (cc) => HeroCard(animate: false, minHeight: 90, eyebrow: '#${col.toARGB32().toRadixString(16).substring(2).toUpperCase()}', title: 'Science Exhibition', ctaLabel: 'Register')),
          ),
        ),
    ],
  );
}

Widget _blocks(BuildContext c) {
  final t = c.tokens;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Home building blocks', style: c.text.h1),
      const SizedBox(height: 16),
      HeroCard(
        eyebrow: 'Upcoming event',
        title: 'Science Exhibition',
        subtitle: 'Register by 18 Nov',
        ctaLabel: 'Register now',
        onCta: () {},
        trailing: Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(color: t.brand.onSolid.withValues(alpha: .16), borderRadius: BorderRadius.circular(28)),
          child: Icon(Icons.science_rounded, size: 46, color: t.brand.onSolid),
        ),
      ),
      const SizedBox(height: 12),
      HeroCard(
        tone: HeroTone.soft,
        eyebrow: 'Keep learning',
        title: 'Your attendance is 94%',
        subtitle: 'Great work this term',
        trailing: Icon(Icons.emoji_events_rounded, size: 72, color: t.brand.bright),
        onTap: () {},
      ),
      const SizedBox(height: 12),
      HeroCard(
        tone: HeroTone.accent,
        eyebrow: 'Today',
        title: 'Annual Sports Day',
        subtitle: '25 Nov, 2026 - Main Ground',
        trailing: Icon(Icons.directions_run_rounded, size: 72, color: t.accentBright),
        bottom: const Row(children: [StatusChip('Cultural', tone: StatusTone.accent), SizedBox(width: 6), StatusChip('All classes', tone: StatusTone.neutral)]),
      ),
      SectionHeader(title: 'Quick actions', padding: const EdgeInsets.only(top: 24, bottom: 8), action: 'View all', onAction: () {}),
      QuickActionsGrid(
        animate: false,
        actions: [
          QuickAction(icon: Icons.fact_check_rounded, label: 'Attendance', color: t.chart[5], onTap: () {}),
          QuickAction(icon: Icons.menu_book_rounded, label: 'Homework', color: t.chart[2], onTap: () {}, badge: 2),
          QuickAction(icon: Icons.account_balance_wallet_rounded, label: 'Fees', color: t.accentBright, onTap: () {}),
          QuickAction(icon: Icons.directions_bus_rounded, label: 'Bus', color: t.warningBright, onTap: () {}, badge: 12),
        ],
      ),
      const SectionHeader(title: 'Today at a glance', padding: EdgeInsets.only(top: 24, bottom: 8)),
      StatRow(
        children: [
          StatTile(label: 'Attendance', numeric: 94, suffix: '%', icon: Icons.fact_check_rounded, color: t.chart[5], caption: 'Present today'),
          StatTile(label: 'Homework', numeric: 2, icon: Icons.menu_book_rounded, color: t.chart[2], caption: '1 overdue', captionColor: t.danger),
          const StatTile(label: 'Fees due', value: '4,500', icon: Icons.account_balance_wallet_rounded, caption: 'By 20 Nov'),
        ],
      ),
      const SizedBox(height: 12),
      AppCard(
        child: Row(
          children: [
            AnimatedRing(
              value: .92,
              size: 84,
              strokeWidth: 9,
              color: t.brand.solid,
              child: Column(mainAxisSize: MainAxisSize.min, children: [AnimatedCount(value: 92, suffix: '%', style: figureStyle(c, size: 20)), Text('Overall', style: c.text.caption.copyWith(color: t.textSecondary))]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [Container(width: 8, height: 8, decoration: BoxDecoration(color: t.chart[5], shape: BoxShape.circle)), const SizedBox(width: 8), Expanded(child: Text('Mathematics', style: c.text.small)), Text('94%', style: c.text.labelMedium)]),
                  const SizedBox(height: 8),
                  Row(children: [Container(width: 8, height: 8, decoration: BoxDecoration(color: t.accentBright, shape: BoxShape.circle)), const SizedBox(width: 8), Expanded(child: Text('Science', style: c.text.small)), Text('91%', style: c.text.labelMedium)]),
                  const SizedBox(height: 8),
                  Row(children: [Container(width: 8, height: 8, decoration: BoxDecoration(color: t.warningBright, shape: BoxShape.circle)), const SizedBox(width: 8), Expanded(child: Text('English', style: c.text.small)), Text('89%', style: c.text.labelMedium)]),
                ],
              ),
            ),
          ],
        ),
      ),
      SectionHeader(title: 'Today\'s schedule', padding: const EdgeInsets.only(top: 24, bottom: 8), action: 'View all', onAction: () {}),
      AppListTile(icon: Icons.calculate_rounded, color: t.chart[2], title: 'Mathematics', subtitle: '08:30 AM - 09:15 AM  -  Room 201', onTap: () {}),
      const SizedBox(height: 8),
      AppListTile(icon: Icons.science_rounded, color: t.chart[5], title: 'Science', subtitle: '09:15 AM - 10:00 AM  -  Lab 2', badge: 2, onTap: () {}),
      const SizedBox(height: 8),
      AppListTile(icon: Icons.receipt_long_rounded, color: t.accentBright, title: 'Fee Details', subtitle: 'Pending amount 4,500', trailing: const StatusChip('Due', tone: StatusTone.warning), onTap: () {}),
      const SizedBox(height: 8),
      AppListTile(icon: Icons.campaign_rounded, title: 'School Announcements', subtitle: 'Annual Sports Day on 25 Nov', selected: true, onTap: () {}),
      const SizedBox(height: 12),
      RowGroup(
        children: [
          ListRow(title: 'My profile', leading: Icons.person_outline_rounded, onTap: () {}),
          ListRow(title: 'App settings', subtitle: 'Theme, language', leading: Icons.settings_outlined, onTap: () {}),
          ListRow(title: 'Help and support', leading: Icons.help_outline_rounded, onTap: () {}),
        ],
      ),
      const SizedBox(height: 12),
      FilterChips<String>(options: const ['All', 'Pending', 'Submitted'], selected: 'Pending', onSelected: (_) {}, labelOf: (s) => s, padding: EdgeInsets.zero),
    ],
  );
}

Widget _states(BuildContext c) {
  final t = c.tokens;
  const dests = [
    NavDestination(label: 'Home', icon: Icons.home_outlined, selectedIcon: Icons.home_rounded),
    NavDestination(label: 'Academics', icon: Icons.menu_book_outlined, selectedIcon: Icons.menu_book_rounded),
    NavDestination(label: 'Calendar', icon: Icons.calendar_month_outlined, selectedIcon: Icons.calendar_month_rounded),
    NavDestination(label: 'Messages', icon: Icons.chat_bubble_outline_rounded, selectedIcon: Icons.chat_bubble_rounded, badge: 3),
    NavDestination(label: 'More', icon: Icons.grid_view_outlined, selectedIcon: Icons.grid_view_rounded),
  ];
  Widget navFrame(int i) => AppBottomNav(destinations: dests, index: i, onSelected: (_) {});
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('States and navigation', style: c.text.h1),
      _title(c, 'LOADING (SHIMMER)'),
      const SkeletonHero(),
      const SizedBox(height: 12),
      const SkeletonCard(lines: 2, leading: SkeletonLeading.tile),
      const SizedBox(height: 8),
      const SkeletonTile(),
      const SizedBox(height: 8),
      const SkeletonTile(),
      _title(c, 'EMPTY AND ERROR'),
      AppCard(child: EmptyState(compact: true, icon: Icons.menu_book_rounded, title: 'No homework due', message: 'You are all caught up. Enjoy your evening!', actionLabel: 'See past homework', onAction: () {})),
      const SizedBox(height: 12),
      AppCard(child: ErrorState(compact: true, error: Exception('boom'), onRetry: () {}, title: 'We could not load your fees')),
      _title(c, 'FLOATING BOTTOM NAV (HOME, CALENDAR SELECTED)'),
      // a faux page tail so the bar reads as floating
      SizedBox(
        height: 190,
        child: OverflowBox(alignment: Alignment.topCenter, minWidth: _width, maxWidth: _width, maxHeight: 190, child: Column(children: [navFrame(0), navFrame(2)])),
      ),
      _title(c, 'SWITCH SHEETS'),
      Container(
        decoration: BoxDecoration(color: t.surfaceRaised, borderRadius: Radii.sheet, border: Border.all(color: t.border), boxShadow: t.shadowRaised),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 40, height: 4, decoration: BoxDecoration(color: t.borderStrong, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 14),
            ExperienceSwitchSheet(
              selectedId: 'parent',
              onSelected: (_) {},
              options: [
                const ExperienceOption(id: 'parent', title: 'Parent', subtitle: 'Manage your child\'s activities', icon: Icons.family_restroom_rounded),
                ExperienceOption(id: 'teacher', title: 'Teacher', subtitle: 'Classes, attendance and more', icon: Icons.school_rounded, color: t.accentBright),
                ExperienceOption(id: 'student', title: 'Student', subtitle: 'Your learning and school life', icon: Icons.backpack_rounded, color: t.chart[2]),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Container(
        decoration: BoxDecoration(color: t.surfaceRaised, borderRadius: Radii.sheet, border: Border.all(color: t.border), boxShadow: t.shadowRaised),
        child: ChildSwitchSheet(
          selectedId: 'a',
          onSelected: (_) {},
          onAddChild: () {},
          options: const [ChildOption(id: 'a', name: 'Aarav Kumar', subtitle: 'Grade 7-A'), ChildOption(id: 'b', name: 'Ananya Kumar', subtitle: 'Grade 3-B')],
        ),
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('design gallery', () {
    setUpAll(() async {
      await loadAppFonts();
      await loadIconFont();
    });

    for (final v in _Variant.values) {
      testWidgets('foundations (${v.suffix})', (tester) async => _render(tester, 'foundations', v, _foundations), skip: _skip != null);
      testWidgets('home blocks (${v.suffix})', (tester) async => _render(tester, 'blocks', v, _blocks), skip: _skip != null);
      testWidgets('states and navigation (${v.suffix})', (tester) async => _render(tester, 'states', v, _states), skip: _skip != null);
    }
  });
}
