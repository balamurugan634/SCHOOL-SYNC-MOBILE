import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart' show parentLoginRetiredMessage;
import '../../router/routes.dart';
import '../onboarding/entry_widgets.dart';
import 'auth_messages.dart';
import 'session.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _id = TextEditingController();
  final _pw = TextEditingController();
  final _pwFocus = FocusNode();
  bool _obscure = true;
  bool _loading = false;
  LoginFailure? _failure;
  int _shake = 0;
  Timer? _lockTimer;
  int _lockLeft = 0;

  @override
  void dispose() {
    _lockTimer?.cancel();
    _id.dispose();
    _pw.dispose();
    _pwFocus.dispose();
    super.dispose();
  }

  void _startLock(Duration d) {
    _lockTimer?.cancel();
    setState(() => _lockLeft = d.inSeconds);
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _lockLeft = (_lockLeft - 1).clamp(0, 1 << 30));
      if (_lockLeft == 0) {
        t.cancel();
        setState(() => _failure = null);
      }
    });
  }

  Future<void> _submit() async {
    if (_loading || _lockLeft > 0) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    ref.read(sessionProvider.notifier).clearNotice();
    setState(() {
      _loading = true;
      _failure = null;
    });
    try {
      await ref.read(sessionProvider.notifier).login(_id.text, _pw.text);
      // The router takes over once the session is signed in.
    } catch (e) {
      if (!mounted) return;
      final f = describeLoginFailure(e);
      unawaited(HapticFeedback.heavyImpact());
      setState(() {
        _failure = f;
        _loading = false;
        _shake++;
      });
      if (f.lockedFor != null) _startLock(f.lockedFor!);
      if (f.lockedFor == null) _pw.clear();
    }
  }

  String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final info = session.siteInfo;
    final t = context.tokens;
    final locked = _lockLeft > 0;

    return Scaffold(
      backgroundColor: t.bg,
      body: Stack(
        children: [
          const SoftBackdrop(height: 320),
          SafeArea(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(Gaps.page, Gaps.xl, Gaps.page, Gaps.xxl),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FadeSlideIn(
                          once: 'login-head',
                          duration: Motion.slow,
                          child: Column(
                            children: [
                              DecoratedBox(
                                decoration: BoxDecoration(borderRadius: BorderRadius.circular(80 * .2), boxShadow: t.shadowRaised),
                                child: SchoolLogo(info: info, size: 80),
                              ),
                              const SizedBox(height: Gaps.lg),
                              Semantics(header: true, child: Text(info?.name ?? 'SchoolSync', style: context.text.h2, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis)),
                              const SizedBox(height: 6),
                              Text('Sign in to continue', style: context.text.bodyLarge?.copyWith(color: t.textSecondary), textAlign: TextAlign.center),
                            ],
                          ),
                        ),
                        const SizedBox(height: Gaps.xl),
                        if (session.notice != null) ...[
                          FadeSlideIn(
                            offset: const Offset(0, 8),
                            child: InfoBanner(
                              tone: BannerTone.warning,
                              title: switch (session.notice!) {
                                SessionNotice.disabled => 'Account disabled',
                                SessionNotice.parentRetired => 'Parents use the student login',
                                SessionNotice.expired => 'Please sign in again',
                              },
                              message: switch (session.notice!) {
                                SessionNotice.disabled => 'Your account was disabled. Contact the school office.',
                                SessionNotice.parentRetired => parentLoginRetiredMessage,
                                SessionNotice.expired => 'Your session ended, for example because you signed out on another device or it expired.',
                              },
                            ),
                          ),
                          const SizedBox(height: Gaps.md),
                        ],
                        if (info?.readOnly ?? false) ...[
                          const FadeSlideIn(
                            offset: Offset(0, 8),
                            child: InfoBanner(
                              tone: BannerTone.warning,
                              icon: Icons.event_busy_rounded,
                              title: 'Subscription ended',
                              message: 'This school\'s subscription has expired. You can sign in and view information, but changes are disabled until it is renewed.',
                            ),
                          ),
                          const SizedBox(height: Gaps.md),
                        ],
                        FadeSlideIn(
                          once: 'login-form',
                          delay: Motion.stagger * 2,
                          child: Shake(
                            trigger: _shake,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                FocusGlow(
                                  child: TextFormField(
                                    controller: _id,
                                    enabled: !_loading,
                                    autofillHints: const [AutofillHints.username],
                                    keyboardType: TextInputType.emailAddress,
                                    textInputAction: TextInputAction.next,
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    onFieldSubmitted: (_) => _pwFocus.requestFocus(),
                                    decoration: const InputDecoration(labelText: 'Username or email', prefixIcon: Icon(Icons.person_outline_rounded)),
                                    validator: (v) => (v == null || v.trim().length < 2) ? 'Enter your username, email or phone' : null,
                                  ),
                                ),
                                const SizedBox(height: Gaps.md),
                                FocusGlow(
                                  child: TextFormField(
                                    controller: _pw,
                                    focusNode: _pwFocus,
                                    enabled: !_loading,
                                    obscureText: _obscure,
                                    autofillHints: const [AutofillHints.password],
                                    textInputAction: TextInputAction.done,
                                    onFieldSubmitted: (_) => _submit(),
                                    decoration: InputDecoration(
                                      labelText: 'Password',
                                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                                      suffixIcon: IconButton(
                                        tooltip: _obscure ? 'Show password' : 'Hide password',
                                        icon: AnimatedSwitcher(
                                          duration: Motion.fast,
                                          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .8, end: 1.0).animate(a), child: c)),
                                          child: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, key: ValueKey(_obscure)),
                                        ),
                                        onPressed: () => setState(() => _obscure = !_obscure),
                                      ),
                                    ),
                                    validator: (v) => (v == null || v.isEmpty) ? 'Enter your password' : null,
                                  ),
                                ),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: _loading ? null : () => context.push(Routes.forgot),
                                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: Gaps.sm), minimumSize: const Size(48, 48)),
                                    child: const Text('Forgot password?'),
                                  ),
                                ),
                                AnimatedSize(
                                  duration: Motion.base,
                                  curve: Motion.emphasized,
                                  alignment: Alignment.topCenter,
                                  child: _failure == null
                                      ? const SizedBox(width: double.infinity)
                                      : Padding(
                                          padding: const EdgeInsets.only(bottom: Gaps.md),
                                          child: FadeSlideIn(
                                            key: ValueKey(_shake),
                                            offset: const Offset(0, 8),
                                            child: InfoBanner(
                                              tone: _failure!.parentRetired ? BannerTone.warning : BannerTone.danger,
                                              icon: _failure!.parentRetired ? Icons.family_restroom_rounded : null,
                                              title: _failure!.title,
                                              message: locked ? '${_failure!.message} Try again in ${_mmss(_lockLeft)}.' : _failure!.message,
                                            ),
                                          ),
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: Gaps.xs),
                        FadeSlideIn(
                          once: 'login-action',
                          delay: Motion.stagger * 3,
                          child: PrimaryButton(label: locked ? 'Try again in ${_mmss(_lockLeft)}' : 'Sign in', loading: _loading, onPressed: locked ? null : _submit),
                        ),
                        if (!(info?.parentLogin ?? true)) ...[
                          // "One login per family": the school has no parent sign-ins, the family uses the student's login.
                          const SizedBox(height: Gaps.md),
                          Text('Parents: use your child\'s student login.', style: context.text.bodyMedium?.copyWith(color: t.textSecondary), textAlign: TextAlign.center),
                        ],
                        const SizedBox(height: Gaps.md),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text('Not your school?', style: context.text.bodySmall),
                            TextButton(
                              onPressed: _loading ? null : () => ref.read(sessionProvider.notifier).changeSchool(),
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: Gaps.sm), minimumSize: const Size(48, 48)),
                              child: const Text('Find your school'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
