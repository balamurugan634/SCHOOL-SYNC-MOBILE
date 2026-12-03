import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../core/providers.dart';
import '../onboarding/entry_widgets.dart';
import 'auth_messages.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _id = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).forgotPassword(_id.text);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      final ex = AppException.from(e);
      if (mounted) setState(() => _error = describeLoginFailure(ex).message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(),
      body: Stack(
        children: [
          const SoftBackdrop(height: 260),
          SafeArea(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(Gaps.page, 8, Gaps.page, 24),
              child: FadeSwitcher(
                stateKey: _sent ? 'sent' : 'form',
                animateSize: true,
                child: SizedBox(
                  width: double.infinity,
                  child: _sent
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: Gaps.lg),
                          FadeSlideIn(
                            duration: Motion.slow,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: Gaps.lg),
                              decoration: BoxDecoration(color: t.brand.soft.withValues(alpha: .7), borderRadius: BorderRadius.circular(Radii.xxl)),
                              child: const Center(child: IllustrationView(Illo.success, width: 170, decorative: true)),
                            ),
                          ),
                          const SizedBox(height: Gaps.xl),
                          Text('Check your email', style: context.text.h1),
                          const SizedBox(height: 6),
                          Text(
                            'If an account matches that username, email or phone, we have sent a link to reset the password. It can take a few minutes to arrive.',
                            style: context.text.bodyLarge?.copyWith(color: t.textSecondary),
                          ),
                          const SizedBox(height: Gaps.xl),
                          PrimaryButton(label: 'Back to sign in', onPressed: () => Navigator.of(context).maybePop()),
                        ],
                      )
                    : Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: Gaps.lg),
                            FadeSlideIn(
                              once: 'forgot-head',
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  IconTile(icon: Icons.lock_reset_rounded, size: 64, iconSize: 32, radius: 22, color: t.chart[3]),
                                  const SizedBox(height: Gaps.lg),
                                  Text('Reset your password', style: context.text.h1),
                                  const SizedBox(height: 6),
                                  Text('Enter the username, email or phone you sign in with and we will send a reset link.', style: context.text.bodyLarge?.copyWith(color: t.textSecondary)),
                                ],
                              ),
                            ),
                            const SizedBox(height: Gaps.xl),
                            FocusGlow(
                              child: TextFormField(
                                controller: _id,
                                enabled: !_loading,
                                autocorrect: false,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => _send(),
                                decoration: const InputDecoration(labelText: 'Username, email or phone', prefixIcon: Icon(Icons.person_outline_rounded)),
                                validator: (v) => (v == null || v.trim().length < 2) ? 'Enter your username, email or phone' : null,
                              ),
                            ),
                            AnimatedSize(
                              duration: Motion.base,
                              curve: Motion.emphasized,
                              alignment: Alignment.topCenter,
                              child: _error == null
                                  ? const SizedBox(width: double.infinity)
                                  : Padding(
                                      padding: const EdgeInsets.only(top: 14),
                                      child: FadeSlideIn(key: ValueKey(_error), offset: const Offset(0, 8), child: InfoBanner(tone: BannerTone.danger, message: _error!)),
                                    ),
                            ),
                            const SizedBox(height: Gaps.xl),
                            PrimaryButton(label: 'Send reset link', loading: _loading, onPressed: _send),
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
