import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../network/app_exception.dart';
import 'app_card.dart';
import 'buttons.dart';
import 'illustration.dart';
import 'motion.dart';
import 'status_chip.dart';
import 'theme.dart';
import 'tokens.dart';

export 'skeleton.dart' show SkeletonList;

/// Applies the refreshed shimmer to every [Skeletonizer] below (base/highlight from the theme tokens; flat bones with reduce motion).
class AppSkeletonTheme extends StatelessWidget {
  const AppSkeletonTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final still = reduceMotion(context);
    return SkeletonizerConfig(
      data: SkeletonizerConfigData(
        effectResolver: (_) =>
            still ? SolidColorEffect(color: t.skeletonBase) : ShimmerEffect(baseColor: t.skeletonBase, highlightColor: t.skeletonHighlight, duration: const Duration(milliseconds: 1500)),
        justifyMultiLineText: false,
        containersColor: Colors.transparent,
        ignoreContainers: true,
        textBorderRadius: const TextBoneBorderRadius.fromHeightFactor(.3),
      ),
      child: child,
    );
  }
}

/// A friendly state: a soft illustration tile (an icon on a tinted rounded square, or a themed illustration on a soft disc), a
/// title, one sentence and at most one action. [tone] picks the tint (brand for empty, warning/danger for problems).
class _PlainState extends StatelessWidget {
  const _PlainState({this.illo, required this.icon, required this.title, this.message, this.actionLabel, this.actionIcon, this.onAction, this.compact = false, this.tone = StatusTone.brand});

  final Illo? illo;
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final bool compact;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = switch (tone) {
      StatusTone.warning => t.warningPalette,
      StatusTone.danger => t.dangerPalette,
      StatusTone.neutral => t.neutralPalette,
      _ => t.brandPalette,
    };
    final disc = compact ? 88.0 : 112.0;
    final visual = illo != null
        ? Container(
            width: disc + 48,
            padding: const EdgeInsets.symmetric(vertical: Gaps.md, horizontal: Gaps.md),
            decoration: BoxDecoration(color: t.brand.soft.withValues(alpha: .6), borderRadius: BorderRadius.circular(Radii.xxl)),
            child: IllustrationView(illo!, width: compact ? 120 : 148, decorative: true),
          )
        : Container(
            width: disc,
            height: disc,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(disc * .32)),
            child: Icon(icon, size: disc * .42, color: p.fg),
          );
    return Center(
      child: FadeSlideIn(
        offset: const Offset(0, 8),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: Gaps.xxl, vertical: compact ? Gaps.xl : Gaps.huge),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              visual,
              const SizedBox(height: Gaps.lg),
              Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 6),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: context.text.bodySmall?.copyWith(fontSize: 14, height: 20 / 14),
                ),
              ],
              if (actionLabel != null) ...[
                const SizedBox(height: Gaps.xl),
                SizedBox(
                  width: 200,
                  child: SecondaryButton(label: actionLabel!, icon: actionIcon, onPressed: onAction),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, this.illo, this.icon = Icons.inbox_outlined, required this.title, this.message, this.actionLabel, this.onAction, this.compact = false});

  final Illo? illo;
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) => _PlainState(illo: illo, icon: icon, title: title, message: message, actionLabel: actionLabel, onAction: onAction, compact: compact);
}

/// Friendly error with retry. Understands [AppException] kinds.
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.error, this.onRetry, this.compact = false, this.title, this.message});

  final Object error;
  final VoidCallback? onRetry;
  final bool compact;

  /// Friendly copy overrides (for example "We could not load your homework"). Default copy follows the error kind.
  final String? title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final ex = AppException.from(error);
    final offline = ex.kind == ErrorKind.network || ex.kind == ErrorKind.timeout;
    final (icon, kindTitle, kindMessage) = switch (ex.kind) {
      ErrorKind.network || ErrorKind.timeout => (Icons.wifi_off_rounded, 'You are offline', 'Check your connection and try again.'),
      ErrorKind.forbidden => (Icons.lock_outline_rounded, 'No access', 'Your account does not have access to this.'),
      ErrorKind.notFound => (Icons.search_off_rounded, 'Not found', 'We could not find what you were looking for.'),
      ErrorKind.subscriptionExpired => (Icons.event_busy_rounded, 'Changes are disabled', ex.displayMessage),
      ErrorKind.server => (Icons.cloud_off_rounded, 'The server is having trouble', 'Please try again in a moment.'),
      _ => (Icons.error_outline_rounded, 'Something went wrong', ex.displayMessage),
    };
    final tone = switch (ex.kind) {
      ErrorKind.network || ErrorKind.timeout || ErrorKind.server || ErrorKind.subscriptionExpired => StatusTone.warning,
      ErrorKind.forbidden || ErrorKind.notFound => StatusTone.neutral,
      _ => StatusTone.danger,
    };
    return _PlainState(
      illo: offline ? Illo.errorOffline : null,
      icon: icon,
      title: title ?? kindTitle,
      message: message ?? kindMessage,
      actionLabel: onRetry == null ? null : 'Try again',
      actionIcon: Icons.refresh_rounded,
      onAction: onRetry,
      compact: compact,
      tone: tone,
    );
  }
}

/// Slim banner shown while the device has no connection.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, required this.visible});
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AnimatedSize(
      duration: Motion.base,
      alignment: Alignment.topCenter,
      child: visible
          ? Semantics(
              liveRegion: true,
              child: Container(
                width: double.infinity,
                color: t.warningTint,
                padding: const EdgeInsets.symmetric(horizontal: Gaps.page, vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.cloud_off_rounded, size: 16, color: t.warning),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('You are offline. Showing what was saved on this device.', style: context.text.labelMedium?.copyWith(color: t.warning)),
                    ),
                  ],
                ),
              ),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}

/// Phase-1 stand-in for a feature that is coming online: one quiet card, no faux layout.
class ComingSoonCard extends StatelessWidget {
  const ComingSoonCard({super.key, required this.title, required this.message, this.points = const [], this.label = 'Coming soon'});

  final String title;
  final String message;
  final List<String> points;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AppCard(
      tone: CardTone.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: context.text.titleMedium)),
              Container(
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: t.subtle, borderRadius: Radii.badge),
                child: Text(label, style: context.text.labelSmall?.copyWith(color: t.textSecondary, height: 1)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(message, style: context.text.bodySmall?.copyWith(fontSize: 14, height: 20 / 14)),
          if (points.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final p in points)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 8, right: 10),
                      child: Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(color: t.textTertiary, shape: BoxShape.circle),
                      ),
                    ),
                    Expanded(child: Text(p, style: context.text.bodyMedium)),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
