import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/security/biometric_service.dart';
import '../auth/session.dart';
import '../onboarding/entry_widgets.dart';
import 'app_lock.dart';

/// Shown on resume when the app lock is on. Unlock with Face/Fingerprint or the device PIN.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final ok = await ref.read(biometricServiceProvider).authenticate('Unlock SchoolSync');
    if (!mounted) return;
    if (ok) {
      ref.read(sessionProvider.notifier).unlock();
    } else {
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(sessionProvider.select((s) => s.siteInfo));
    final kind = ref.watch(appLockProvider.select((s) => s.kind));
    final t = context.tokens;
    final icon = kind == BiometricKind.face ? Icons.face_unlock_outlined : Icons.fingerprint_rounded;
    return Scaffold(
      backgroundColor: t.bg,
      body: Stack(
        children: [
          const SoftBackdrop(height: 360),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(Gaps.xxl),
              child: Column(
                children: [
                  const Spacer(flex: 2),
                  FadeSlideIn(
                    duration: Motion.slow,
                    child: Column(
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(72 * .2), boxShadow: t.shadowRaised),
                          child: SchoolLogo(info: info, size: 72),
                        ),
                        const SizedBox(height: Gaps.lg),
                        Text(info?.name ?? 'SchoolSync', style: context.text.h2, textAlign: TextAlign.center),
                        const SizedBox(height: Gaps.sm),
                        const StatusChip('Locked', tone: StatusTone.brand, icon: Icons.lock_rounded),
                      ],
                    ),
                  ),
                  const Spacer(),
                  AnimatedSize(
                    duration: Motion.base,
                    curve: Motion.emphasized,
                    alignment: Alignment.topCenter,
                    child: !_failed
                        ? const SizedBox(width: double.infinity)
                        : const Padding(
                            padding: EdgeInsets.only(bottom: Gaps.md),
                            child: FadeSlideIn(offset: Offset(0, 8), child: InfoBanner(tone: BannerTone.danger, message: 'Could not verify. Try again.')),
                          ),
                  ),
                  PrimaryButton(label: 'Unlock', icon: icon, loading: _busy, onPressed: _unlock),
                  const SizedBox(height: Gaps.xs),
                  GhostButton(label: 'Sign out instead', onPressed: () => ref.read(sessionProvider.notifier).logout()),
                  const SizedBox(height: Gaps.sm),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
