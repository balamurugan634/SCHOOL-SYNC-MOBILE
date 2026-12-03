import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../data/models/me.dart';
import '../auth/session.dart';
import 'entry_widgets.dart';

class _Slide {
  const _Slide(this.role, this.illo, this.audience, this.title, this.body);
  final Experience role;
  final Illo illo;
  final String audience;
  final String title;
  final String body;
}

const _slides = <_Slide>[
  _Slide(
    Experience.student,
    Illo.onboardingStudent,
    'Students',
    'Your timetable, homework and exams',
    'See today\'s classes, what is due and what is coming up, and keep your own to-do list in one place.',
  ),
  _Slide(
    Experience.parent,
    Illo.onboardingParent,
    'Families',
    'One login for the whole family',
    'Sign in with your child\'s student login to see attendance, results and fees, pay, apply for leave and meet teachers. Add each child to switch between them.',
  ),
  _Slide(
    Experience.teacher,
    Illo.onboardingTeacher,
    'Teachers',
    'Attendance, homework and marks',
    'Mark attendance, set homework and enter marks for the classes you teach, from your phone.',
  ),
  _Slide(
    Experience.management,
    Illo.onboardingManagement,
    'School management',
    'The school at a glance',
    'Review attendance, admissions, fee collection and alerts. Each person only sees what their role allows.',
  ),
];

/// Four welcome pages: a soft illustration panel, who it is for, a headline and one sentence. Shown once.
class IntroScreen extends ConsumerStatefulWidget {
  const IntroScreen({super.key});

  @override
  ConsumerState<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends ConsumerState<IntroScreen> {
  final _controller = PageController();
  int _index = 0;
  bool _finishing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _isLast => _index == _slides.length - 1;

  Future<void> _finish() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    await ref.read(sessionProvider.notifier).completeIntro();
  }

  void _next() {
    if (_isLast) {
      _finish();
    } else {
      _controller.nextPage(duration: reduceMotion(context) ? Motion.reduced : Motion.slow, curve: Motion.emphasized);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.sm, 0),
              child: Row(
                children: [
                  BrandTile(color: t.brandDefault, size: 32),
                  const SizedBox(width: 10),
                  Expanded(child: Text('SchoolSync', style: context.text.titleMedium)),
                  AnimatedOpacity(
                    opacity: _isLast ? 0 : 1,
                    duration: Motion.fast,
                    child: IgnorePointer(ignoring: _isLast, child: ExcludeSemantics(excluding: _isLast, child: GhostButton(label: 'Skip', onPressed: _finish))),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _slides.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => _SlidePage(slide: _slides[i], index: i),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.xxl, Gaps.sm, Gaps.xxl, Gaps.xl),
              child: Column(
                children: [
                  AnimatedDots(count: _slides.length, index: _index),
                  const SizedBox(height: Gaps.xl),
                  PrimaryButton(label: _isLast ? 'Get started' : 'Next', trailingIcon: Icons.arrow_forward_rounded, loading: _finishing, onPressed: _next),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlidePage extends StatelessWidget {
  const _SlidePage({required this.slide, required this.index});

  final _Slide slide;
  final int index;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = slide.role == Experience.management ? t.brand.bright : t.roleTint(slide.role);
    return LayoutBuilder(
      builder: (context, box) {
        // The illustration panel takes what the text leaves, between 150 and 300 dp; with large text it shrinks so the words get the room.
        final large = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.3;
        final panel = large ? 140.0 : (box.maxHeight * .44).clamp(150.0, 300.0);
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: Gaps.xxl, vertical: Gaps.sm),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight - Gaps.lg),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FadeSlideIn(
                  once: 'intro-illo:$index',
                  duration: Motion.slow,
                  child: _IlloPanel(height: panel, tint: tint, illo: slide.illo, accent: slide.role == Experience.management ? null : t.roleTint(slide.role)),
                ),
                const SizedBox(height: Gaps.xl),
                FadeSlideIn(once: 'intro-text:$index', delay: Motion.stagger, child: RoleChip(label: slide.audience, tint: tint)),
                const SizedBox(height: Gaps.md),
                FadeSlideIn(once: 'intro-title:$index', delay: Motion.stagger * 2, child: Text(slide.title, style: context.text.h1)),
                const SizedBox(height: Gaps.md),
                FadeSlideIn(once: 'intro-body:$index', delay: Motion.stagger * 3, child: Text(slide.body, style: context.text.bodyLarge?.copyWith(color: t.textSecondary))),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The soft picture area: a rounded wash of the role's colour fading into the school's, with the illustration on top.
class _IlloPanel extends StatelessWidget {
  const _IlloPanel({required this.height, required this.tint, required this.illo, required this.accent});

  final double height;
  final Color tint;
  final Illo illo;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final base = Tint(tint);
    return Semantics(
      container: true,
      child: Container(
        height: height,
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.xxl),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [base.soft(t), t.brand.soft]),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(top: -height * .25, right: -height * .1, child: _Disc(size: height * .7, color: tint.withValues(alpha: t.dark ? .12 : .14))),
            Positioned(bottom: -height * .3, left: -height * .15, child: _Disc(size: height * .65, color: t.brand.bright.withValues(alpha: t.dark ? .10 : .12))),
            Padding(padding: const EdgeInsets.all(Gaps.lg), child: IllustrationView(illo, height: height - Gaps.xxl, accent: accent)),
          ],
        ),
      ),
    );
  }
}

class _Disc extends StatelessWidget {
  const _Disc({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: color)));
}
