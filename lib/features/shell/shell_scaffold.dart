import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/connectivity.dart';
import '../../core/design/design.dart';
import '../../data/models/me.dart';
import '../auth/session.dart';
import '../chat/chat_providers.dart';
import '../driver/driver_providers.dart';
import '../family/family_providers.dart';
import '../driver/driver_widgets.dart';
import '../onboarding/tour_dialog.dart';
import '../security/secure_scope.dart';
import '../../router/role_modules.dart';

/// The role-aware frame: bottom navigation for the user's experience,
/// an offline banner and screen-capture protection on sensitive tabs.
class ShellScaffold extends ConsumerStatefulWidget {
  const ShellScaffold({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<ShellScaffold> createState() => _ShellScaffoldState();
}

class _ShellScaffoldState extends ConsumerState<ShellScaffold> {
  bool _tourOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowTour());
  }

  /// The welcome tour: a small dialog over the real home, once per user.
  Future<void> _maybeShowTour() async {
    if (!mounted || _tourOpen) return;
    final s = ref.read(sessionProvider);
    final me = s.me;
    if (me == null || s.tourSeen || s.locked) return;
    _tourOpen = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TourDialog(me: me),
    );
    _tourOpen = false;
    await ref.read(sessionProvider.notifier).completeTour();
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    ref.listen<bool>(sessionProvider.select((s) => s.tourSeen), (_, seen) {
      if (!seen) WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowTour());
    });
    final experience = ref.watch(sessionProvider.select((s) => s.me?.experience)) ?? Experience.student;
    final offlineProfile = ref.watch(sessionProvider.select((s) => s.offlineProfile));
    final online = ref.watch(onlineProvider);
    final tabs = tabsFor(experience);
    // Unread messages show on the tab that holds the Messages entry: the last one (More, or Profile for students).
    final chatUnread = ref.watch(chatUnreadProvider);
    final index = shell.currentIndex.clamp(0, tabs.length - 1);
    final sharingBus = ref.watch(sharingActiveProvider);
    // One login per family: another child has unread items, shown as a dot on the Profile tab (where "Your children" is).
    final otherChildUnread = ref.watch(otherChildUnreadProvider);

    final destinations = [
      for (final (i, t) in tabs.indexed)
        NavDestination(
          label: t.label,
          icon: t.icon,
          selectedIcon: t.selectedIcon,
          badge: i == tabs.length - 1 && chatUnread > 0 ? chatUnread : null,
          dotLabel: i == tabs.length - 1 && otherChildUnread && experience == Experience.student ? 'another child has unread items' : null,
        ),
    ];
    void select(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);
    final size = MediaQuery.sizeOf(context);
    final sideNav = size.width >= kSideNavFrom && size.width > size.height;

    return SecureScope(
      secure: tabs[index].sensitive,
      child: Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (sideNav) AppSideNav(index: index, destinations: destinations, onSelected: select),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: sideNav,
                child: Column(
                  children: [
                    if (!online || offlineProfile) const SafeArea(bottom: false, child: OfflineBanner(visible: true)),
                    // A driver sharing the bus location sees this on every screen, for as long as it is on.
                    if (sharingBus)
                      SafeArea(
                        top: online && !offlineProfile,
                        bottom: false,
                        child: const Padding(padding: EdgeInsets.fromLTRB(Gaps.page, Gaps.sm, Gaps.page, Gaps.sm), child: SharingBanner()),
                      ),
                    Expanded(
                      // Scrolled content fades out under the status bar / camera notch instead of printing over the clock and icons.
                      child: StatusBarScrim(
                        key: ValueKey(index),
                        enabled: online && !offlineProfile && !sharingBus,
                        child: MediaQuery.removePadding(context: context, removeTop: !online || offlineProfile || sharingBus, child: shell),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: sideNav ? null : AppBottomNav(index: index, destinations: destinations, onSelected: select),
      ),
    );
  }
}
