import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/push/push_service.dart';
import '../../core/security/platform_bridge.dart';
import '../../router/routes.dart';
import '../../router/routes_payroll.dart';
import '../auth/session.dart';
import '../family/family_section.dart';
import '../security/app_lock.dart';
import '../security/secure_scope.dart';
import 'account_widgets.dart';

/// Account, security, notifications, appearance and school. Opened from the
/// Profile tab (students) or More (everyone else).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.embedded = false, this.header});

  /// Rendered inside the Profile tab (no back button, tab-style title).
  final bool embedded;

  /// Extra content shown under the profile card (the student Profile tab puts "My school" links here).
  final Widget? header;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool? _osNotifications;
  int _taps = 0;

  @override
  void initState() {
    super.initState();
    _refreshPermission();
  }

  Future<void> _refreshPermission() async {
    final granted = await ref.read(pushServiceProvider).isPermissionGranted();
    if (mounted) setState(() => _osNotifications = granted);
  }

  Future<void> _toggleNotifications(bool on) async {
    final push = ref.read(pushServiceProvider);
    if (!on) {
      await push.disable();
      if (mounted) setState(() {});
      return;
    }
    final granted = await push.enable();
    await _refreshPermission();
    if (!granted && mounted) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Notifications are blocked for SchoolSync in system settings.'),
          action: SnackBarAction(label: 'Open settings', onPressed: PlatformBridge.openNotificationSettings),
        ),
      );
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleLock(bool on) async {
    final lock = ref.read(appLockProvider.notifier);
    final ok = on ? await lock.enable() : await lock.disable();
    if (!ok && on && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Set up a screen lock or fingerprint in your phone settings first.')));
    }
  }

  Future<void> _confirmLogout() async {
    final ok = await showConfirmSheet(
      context,
      icon: Icons.logout_rounded,
      title: 'Sign out?',
      message: 'You will need your password to sign back in on this device.',
      confirmLabel: 'Sign out',
    );
    if (ok == true) await ref.read(sessionProvider.notifier).logout();
  }

  Future<void> _confirmChangeSchool() async {
    final school = ref.read(sessionProvider).siteInfo?.displayName ?? 'this school';
    final ok = await showConfirmSheet(
      context,
      icon: Icons.swap_horiz_rounded,
      title: 'Change school?',
      message: 'This signs you out of $school and removes its data from this device. You can connect to another school next.',
      confirmLabel: 'Change school',
      destructive: true,
    );
    if (ok == true) await ref.read(sessionProvider.notifier).changeSchool();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final me = session.me;
    if (me == null) return const SizedBox.shrink();
    final info = session.siteInfo;
    final lock = ref.watch(appLockProvider);
    final push = ref.watch(pushServiceProvider);
    final pushWanted = ref.watch(prefsProvider).pushEnabled;
    final themeMode = ref.watch(themeModeProvider);
    final device = ref.watch(deviceMetaProvider);
    final t = context.tokens;
    const headerPad = EdgeInsets.fromLTRB(4, Gaps.xl, 4, Gaps.sm);

    // Blocks, each one child of the list so the first eight can rise in one after another (once per session).
    final blocks = <Widget>[
      AccountHeaderCard(me: me),
      // One login per family: a student login lists the family's children and switches between them.
      if (me.userType == 'student') const FamilySection(),
      if (widget.header != null) widget.header!,
      // Staff (teachers, office, drivers ...): their own salary slips live with the rest of "me".
      if (me.userType != 'student' && me.can('payslips:view'))
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader(title: 'Salary', padding: headerPad),
            TileGroup(children: [AppListTile(card: false, icon: Icons.receipt_long_rounded, color: t.chart[2], title: 'My payslips', subtitle: 'View and download your salary slips', onTap: () => context.push(PayrollRoutes.myPayslips))]),
          ],
        ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'Security', padding: headerPad),
          TileGroup(
            children: [
              AppListTile(card: false, icon: Icons.password_rounded, color: t.chart[0], title: 'Change password', onTap: () => context.push(Routes.changePassword)),
              AppListTile(card: false, icon: Icons.devices_rounded, color: t.chart[2], title: 'Signed-in devices', subtitle: 'See where you are signed in and sign out remotely', onTap: () => context.push(Routes.sessions)),
              if (lock.supported)
                SwitchTile(
                  icon: lock.kindLabel == 'Face unlock' ? Icons.face_unlock_outlined : Icons.fingerprint_rounded,
                  color: t.chart[4],
                  title: 'App lock (${lock.kindLabel})',
                  subtitle: 'Ask to unlock when you come back to the app',
                  value: lock.enabled,
                  onChanged: _toggleLock,
                ),
              if (lock.supported && lock.enabled)
                AppListTile(
                  card: false,
                  icon: Icons.timer_outlined,
                  color: t.chart[3],
                  title: 'Lock after',
                  trailing: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: lock.minutes,
                      borderRadius: BorderRadius.circular(16),
                      items: const [
                        DropdownMenuItem(value: 0, child: Text('Immediately')),
                        DropdownMenuItem(value: 1, child: Text('1 minute')),
                        DropdownMenuItem(value: 5, child: Text('5 minutes')),
                        DropdownMenuItem(value: 15, child: Text('15 minutes')),
                      ],
                      onChanged: (v) => v == null ? null : ref.read(appLockProvider.notifier).setMinutes(v),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'Notifications', padding: headerPad),
          TileGroup(
            children: [
              SwitchTile(
                icon: Icons.notifications_active_outlined,
                color: t.chart[1],
                title: 'Push notifications',
                subtitle: !push.available
                    ? 'Push delivery is not set up in this build.'
                    : (_osNotifications == false && pushWanted ? 'Blocked in system settings.' : 'Attendance, homework, fees and announcements.'),
                value: pushWanted && (_osNotifications ?? false),
                onChanged: _toggleNotifications,
              ),
              AppListTile(card: false, icon: Icons.tune_rounded, color: t.chart[5], title: 'System notification settings', onTap: PlatformBridge.openNotificationSettings),
            ],
          ),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'Appearance', padding: headerPad),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [IconTile(icon: Icons.palette_outlined, color: t.chart[4]), const SizedBox(width: Gaps.md), Expanded(child: Text('Theme', style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)))]),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_rounded), label: Text('System')),
                      ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_rounded), label: Text('Light')),
                      ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_rounded), label: Text('Dark')),
                    ],
                    selected: {themeMode},
                    onSelectionChanged: (s) => ref.read(themeModeProvider.notifier).set(s.first),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'School', padding: headerPad),
          AppCard(
            child: Row(
              children: [
                SchoolLogo(info: info, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(info?.name ?? 'Your school', style: context.text.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                      Text(session.site?.host ?? '', style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Gaps.md),
          TileGroup(
            children: [
              AppListTile(card: false, icon: Icons.replay_circle_filled_outlined, color: t.chart[2], title: 'Replay welcome tour', onTap: () => ref.read(sessionProvider.notifier).replayTour()),
              AppListTile(card: false, icon: Icons.swap_horiz_rounded, color: t.chart[3], title: 'Change school', subtitle: 'Signs you out and removes this school from the device', onTap: _confirmChangeSchool),
            ],
          ),
        ],
      ),
      Padding(padding: const EdgeInsets.only(top: Gaps.xl), child: DangerTile(icon: Icons.logout_rounded, title: 'Sign out', onTap: _confirmLogout)),
    ];

    final body = ListView(
      padding: EdgeInsets.fromLTRB(Gaps.page, widget.embedded ? MediaQuery.paddingOf(context).top + 18 : 8, Gaps.page, Gaps.huge),
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      children: [
        if (widget.embedded) ...[
          Semantics(header: true, child: Text('Profile', style: context.text.headlineMedium)),
          const SizedBox(height: Gaps.lg),
        ],
        ...Staggered.wrap(blocks, once: widget.embedded ? 'profile-tab' : 'settings'),
        const SizedBox(height: Gaps.xl),
        GestureDetector(
          onTap: () {
            if (kDebugMode && ++_taps >= 5) {
              _taps = 0;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Debug build · API ${session.site?.baseUrl}')));
            }
          },
          child: Center(
            child: Text(
              'SchoolSync ${device.appVersion} (${device.buildNumber})\nAPI ${info?.apiVersion ?? '-'} · ${device.platform}',
              textAlign: TextAlign.center,
              style: context.text.bodySmall,
            ),
          ),
        ),
        Center(
          child: TextButton(
            onPressed: () => showLicensePage(context: context, applicationName: 'SchoolSync', applicationVersion: device.appVersion),
            child: const Text('Open source licences'),
          ),
        ),
        Center(
          child: TextButton(
            onPressed: () => launchUrl(Uri.parse('https://schoolsync.app/privacy'), mode: LaunchMode.externalApplication),
            child: const Text('Privacy policy'),
          ),
        ),
      ],
    );

    return SecureScope(
      child: widget.embedded
          ? body
          : Scaffold(appBar: AppBar(title: const Text('Settings')), body: body),
    );
  }
}
