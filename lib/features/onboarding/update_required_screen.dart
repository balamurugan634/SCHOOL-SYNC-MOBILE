import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/env.dart';
import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../auth/session.dart';
import 'entry_widgets.dart';

/// The school's API needs a newer app than this one.
class UpdateRequiredScreen extends ConsumerWidget {
  const UpdateRequiredScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(sessionProvider.select((s) => s.siteInfo));
    final version = ref.watch(deviceMetaProvider).appVersion;
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.bg,
      body: Stack(
        children: [
          const SoftBackdrop(height: 320),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(Gaps.page),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Spacer(),
                  FadeSlideIn(duration: Motion.slow, child: IconTile(icon: Icons.system_update_rounded, size: 84, iconSize: 42, radius: 28, color: t.chart[3])),
                  const SizedBox(height: Gaps.xl),
                  FadeSlideIn(delay: Motion.stagger, child: Text('Please update the app', style: context.text.h1)),
                  const SizedBox(height: Gaps.sm),
                  FadeSlideIn(
                    delay: Motion.stagger * 2,
                    child: Text(
                      '${info?.displayName ?? 'Your school'} now needs version ${info?.minAppVersion ?? 'newer'} or later. You are on $version.',
                      style: context.text.bodyLarge?.copyWith(color: t.textSecondary),
                    ),
                  ),
                  const Spacer(),
                  PrimaryButton(label: 'Update now', onPressed: () => launchUrl(Uri.parse(Env.storeUrl), mode: LaunchMode.externalApplication)),
                  const SizedBox(height: Gaps.xs),
                  Center(child: GhostButton(label: 'Check again', onPressed: () => ref.read(sessionProvider.notifier).refreshSiteInfo())),
                  Center(child: GhostButton(label: 'Change school', onPressed: () => ref.read(sessionProvider.notifier).changeSchool())),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
