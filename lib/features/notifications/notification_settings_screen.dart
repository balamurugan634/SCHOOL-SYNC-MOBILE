import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../data/models/notifications.dart';
import '../../data/repositories/notifications_repository.dart';
import 'inbox_providers.dart';
import 'notifications_screen.dart';

/// Which categories push / email / WhatsApp you (saved per switch; WhatsApp only where the school messages you there). Quiet hours are set by the school.
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends ConsumerState<NotificationSettingsScreen> {
  final Map<String, NotificationPref> _local = {};

  Future<void> _set(NotificationPref p) async {
    setState(() => _local[p.category] = p);
    try {
      await ref.read(notificationsRepositoryProvider).savePreference(p);
    } catch (e) {
      ref.invalidate(notificationSettingsProvider);
      if (mounted) {
        setState(() => _local.remove(p.category));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppException.from(e).displayMessage)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(notificationSettingsProvider);
    final t = context.tokens;
    return Scaffold(
      appBar: AppBar(title: const Text('Notification settings')),
      body: AsyncBody<NotificationPreferences>(
        value: v,
        onRetry: () => ref.invalidate(notificationSettingsProvider),
        loading: const _PrefsSkeleton(),
        data: (data) => RefreshScroll(
          onRefresh: () async => ref.invalidate(notificationSettingsProvider),
          children: [
            Text('Choose how each kind of message reaches you. Details are always hidden on the lock screen.', style: context.text.bodyMedium?.copyWith(color: t.textSecondary)),
            const SizedBox(height: Gaps.lg),
            ...Staggered.wrap([
              for (final base in data.categories)
                Builder(
                  builder: (_) {
                    final p = _local[base.category] ?? base;
                    final (icon, hue) = NotificationsScreen.visualOf(p.category, t);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: Gaps.sm),
                      child: AppCard(
                        padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.md, Gaps.sm, Gaps.sm),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                IconTile(icon: icon, color: hue),
                                const SizedBox(width: Gaps.md),
                                Expanded(
                                  child: Text(p.label, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                                ),
                              ],
                            ),
                            const SizedBox(height: Gaps.xs),
                            Row(
                              children: [
                                Expanded(
                                  child: _ChannelSwitch(
                                    label: 'Push',
                                    value: p.push,
                                    onChanged: (x) => _set(p.copyWith(push: x)),
                                  ),
                                ),
                                Expanded(
                                  child: _ChannelSwitch(
                                    label: 'Email',
                                    value: p.email,
                                    onChanged: (x) => _set(p.copyWith(email: x)),
                                  ),
                                ),
                              ],
                            ),
                            if (data.whatsapp.offers(p.category)) ...[
                              _ChannelSwitch(
                                label: 'WhatsApp',
                                value: p.whatsapp,
                                onChanged: (x) => _set(p.copyWith(whatsapp: x)),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: Gaps.md, bottom: Gaps.xs),
                                child: Text('Messages go to the phone number the school has saved for you.', style: context.text.bodySmall?.copyWith(color: t.textSecondary)),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ], once: 'notification-prefs'),
          ],
        ),
      ),
    );
  }
}

/// A labelled switch (Push / Email). The label is part of the touch target.
class _ChannelSwitch extends StatelessWidget {
  const _ChannelSwitch({required this.label, required this.value, required this.onChanged});
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      borderRadius: Radii.field,
      onTap: () => onChanged(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Switch(value: value, onChanged: onChanged),
            const SizedBox(width: 6),
            Flexible(child: Text(label, style: context.text.bodyMedium)),
          ],
        ),
      ),
    ),
  );
}

/// Placeholder cards with the footprint of a category card (icon tile, label, two switches).
class _PrefsSkeleton extends StatelessWidget {
  const _PrefsSkeleton();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, 0),
      child: ShimmerScope(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: Gaps.lg),
              child: Shimmer(child: SkeletonBox(height: 40, radius: 10)),
            ),
            for (var i = 0; i < 4; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: Gaps.sm),
                child: AppCard(
                  padding: EdgeInsets.fromLTRB(Gaps.lg, Gaps.md, Gaps.lg, Gaps.md),
                  child: Shimmer(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            SkeletonBox(width: 44, height: 44, radius: Radii.tile),
                            SizedBox(width: Gaps.md),
                            Expanded(child: SkeletonBox(width: 140, height: 14)),
                          ],
                        ),
                        SizedBox(height: Gaps.md),
                        Row(
                          children: [
                            Expanded(child: SkeletonBox(height: 28, radius: 14)),
                            SizedBox(width: Gaps.lg),
                            Expanded(child: SkeletonBox(height: 28, radius: 14)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
