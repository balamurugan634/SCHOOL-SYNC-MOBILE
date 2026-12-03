import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import 'entry_widgets.dart';

/// Shared layout for the permission primers: explain the value first, ask second.
class PrimerScaffold extends StatelessWidget {
  const PrimerScaffold({
    super.key,
    required this.step,
    required this.total,
    required this.icon,
    required this.title,
    required this.body,
    required this.bullets,
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
    this.loading = false,
    this.footnote,
  });

  final int step;
  final int total;
  final IconData icon;
  final String title;
  final String body;
  final List<(IconData, String)> bullets;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final String secondaryLabel;
  final VoidCallback? onSecondary;
  final bool loading;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // Each bullet gets its own hue from the validated chart palette so the list reads at a glance.
    final hues = [t.chart[0], t.chart[2], t.chart[3], t.chart[4]];
    return Scaffold(
      backgroundColor: t.bg,
      body: Stack(
        children: [
          const SoftBackdrop(height: 300),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.xxl, Gaps.lg, Gaps.xxl, 0),
                  child: Row(
                    children: [
                      Text('Step $step of $total', style: context.text.labelMedium?.copyWith(color: t.textSecondary)),
                      const Spacer(),
                      AnimatedDots(count: total, index: step - 1, label: 'Step $step of $total'),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(Gaps.xxl, Gaps.xxl, Gaps.xxl, Gaps.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FadeSlideIn(once: 'primer-icon:$step', duration: Motion.slow, child: IconTile(icon: icon, size: 84, iconSize: 42, radius: 28)),
                        const SizedBox(height: Gaps.xl),
                        FadeSlideIn(once: 'primer-title:$step', delay: Motion.stagger, child: Text(title, style: context.text.h1)),
                        const SizedBox(height: Gaps.md),
                        FadeSlideIn(once: 'primer-body:$step', delay: Motion.stagger * 2, child: Text(body, style: context.text.bodyLarge?.copyWith(color: t.textSecondary))),
                        const SizedBox(height: Gaps.xl),
                        for (final (i, b) in bullets.indexed)
                          FadeSlideIn(
                            once: 'primer-bullet:$step:$i',
                            delay: Staggered.delayFor(i + 3),
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: Gaps.sm),
                              child: AppCard(
                                padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: Gaps.md),
                                child: Row(
                                  children: [
                                    IconTile(icon: b.$1, size: 40, color: hues[i % hues.length]),
                                    const SizedBox(width: Gaps.md),
                                    Expanded(child: Text(b.$2, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500))),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (footnote != null) ...[
                          const SizedBox(height: Gaps.sm),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.lock_outline_rounded, size: 16, color: t.textTertiary),
                              const SizedBox(width: Gaps.sm),
                              Expanded(child: Text(footnote!, style: context.text.bodySmall)),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.xxl, Gaps.sm, Gaps.xxl, Gaps.lg),
                  child: Column(
                    children: [
                      PrimaryButton(label: primaryLabel, loading: loading, onPressed: onPrimary),
                      const SizedBox(height: Gaps.xs),
                      GhostButton(label: secondaryLabel, onPressed: loading ? null : onSecondary),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
