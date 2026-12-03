import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../../data/models/me.dart';

/// Shared pieces of the account screens (Profile, More, Settings, Signed-in devices). The role-specific More screens can use
/// [AccountSummaryCard], [TileGroup] and [showConfirmSheet] to look the same.

String _titleCase(String s) => s.split('_').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

/// "Class 7 - A" for a student (null for everyone else or when the class is unknown).
String? _classLabel(Me me) {
  if (me.experience != Experience.student) return null;
  final parts = [me.profile.gradeName, me.profile.sectionName].where((e) => e != null && e.isNotEmpty).cast<String>().toList();
  return parts.isEmpty ? null : parts.join(' - ');
}

/// The big profile card of the Profile / Settings screen: a brand banner, the avatar sitting on its edge, the name, the role and
/// class chips, then email and phone.
class AccountHeaderCard extends StatelessWidget {
  const AccountHeaderCard({super.key, required this.me});

  final Me me;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = t.roleTint(me.experience);
    final cls = _classLabel(me);
    return AppCard(
      tone: CardTone.raised,
      padding: EdgeInsets.zero,
      radius: Radii.xl,
      child: Column(
        children: [
          SizedBox(
            height: 124,
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 84,
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: BoxDecoration(gradient: t.brand.gradient),
                      child: LayoutBuilder(
                        builder: (context, box) => Stack(
                          clipBehavior: Clip.hardEdge,
                          children: [
                            Positioned(top: -50, right: -20, child: _Disc(size: 150, color: t.brand.onSolid.withValues(alpha: .10))),
                            Positioned(bottom: -60, left: box.maxWidth * .2, child: _Disc(size: 110, color: t.brand.onSolid.withValues(alpha: .08))),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 44,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: t.surface, boxShadow: t.shadowRaised),
                      child: UserAvatar(name: me.displayName, url: me.avatarUrl, size: 76, ringColor: tint),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.xs, Gaps.lg, Gaps.lg),
            child: Column(
              children: [
                Semantics(header: true, child: Text(me.displayName, style: context.text.h3, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis)),
                const SizedBox(height: 2),
                Text(me.username.contains('@') ? me.username : '@${me.username}', style: context.text.small, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: Gaps.md),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    RoleChip(label: me.experience.label, tint: tint),
                    if (cls != null) StatusChip(cls, tone: StatusTone.brand, icon: Icons.class_outlined),
                    for (final r in me.roles.where((r) => _titleCase(r) != me.experience.label)) StatusChip(_titleCase(r)),
                  ],
                ),
                if (me.email != null || me.phone != null) ...[
                  const SizedBox(height: Gaps.md),
                  const Divider(),
                  const SizedBox(height: Gaps.xs),
                  if (me.email != null) _Info(Icons.mail_outline_rounded, me.email!),
                  if (me.phone != null) _Info(Icons.phone_outlined, me.phone!),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(icon, size: 18, color: context.tokens.textSecondary),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: context.text.bodyMedium)),
      ],
    ),
  );
}

class _Disc extends StatelessWidget {
  const _Disc({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: color));
}

/// The compact account card at the top of a More screen: avatar, name, role chip, chevron. Tapping opens settings.
class AccountSummaryCard extends StatelessWidget {
  const AccountSummaryCard({super.key, required this.me, required this.onTap, this.extra});

  final Me me;
  final VoidCallback onTap;

  /// Shown after the role chip (a "Class teacher" chip).
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = t.roleTint(me.experience);
    final cls = _classLabel(me);
    return AppCard(
      tone: CardTone.tinted,
      radius: Radii.xl,
      padding: const EdgeInsets.all(Gaps.lg),
      onTap: onTap,
      semanticLabel: 'Your account: ${me.displayName}. Open settings.',
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(shape: BoxShape.circle, color: t.surface, boxShadow: t.shadowCard),
            child: UserAvatar(name: me.displayName, url: me.avatarUrl, size: 58, ringColor: tint),
          ),
          const SizedBox(width: Gaps.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(me.displayName, style: context.text.h4, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [RoleChip(label: me.experience.label, tint: tint), if (cls != null) StatusChip(cls, tone: StatusTone.neutral), ?extra]),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: t.brand.ink),
        ],
      ),
    );
  }
}

/// Rows in one soft card with hairlines between them (inset to the text, past the icon tile). Children are usually
/// `AppListTile(card: false)` or a [SwitchTile].
class TileGroup extends StatelessWidget {
  const TileGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (i, w) in children.indexed) ...[if (i > 0) const Divider(height: 1, indent: Gaps.lg + 44 + Gaps.md), w],
      ],
    ),
  );
}

/// A settings row with a tinted icon and a switch. The whole row toggles; it reads as one switch to a screen reader.
class SwitchTile extends StatelessWidget {
  const SwitchTile({super.key, required this.icon, required this.title, required this.value, required this.onChanged, this.subtitle, this.color});

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? color;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
          child: Row(
            children: [
              IconTile(icon: icon, color: color),
              const SizedBox(width: Gaps.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                    if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, style: context.text.bodySmall)),
                  ],
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Switch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The calm sign-out row: a soft red tile, red label, no chevron.
class DangerTile extends StatelessWidget {
  const DangerTile({super.key, required this.icon, required this.title, required this.onTap, this.subtitle});

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: Gaps.md),
      semanticLabel: subtitle == null ? title : '$title. $subtitle',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            IconTile(icon: icon, color: t.dangerBright),
            const SizedBox(width: Gaps.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: t.danger)),
                  if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, style: context.text.bodySmall)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A confirm sheet with the refresh's motion: an icon tile, a title, one or two sentences, a confirm button and Cancel.
/// Resolves to `true` (confirmed), `false` (cancelled) or `null` (dismissed), like the dialog it replaces.
/// [destructive] makes the confirm button solid red; otherwise it is a calm red tint (sign out).
Future<bool?> showConfirmSheet(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) => showAppSheet<bool>(
  context,
  builder: (ctx) {
    final t = ctx.tokens;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconTile(icon: icon, size: 64, iconSize: 30, radius: 22, color: destructive ? t.dangerBright : t.chart[3]),
            const SizedBox(height: Gaps.lg),
            Semantics(header: true, child: Text(title, style: ctx.text.h3, textAlign: TextAlign.center)),
            const SizedBox(height: Gaps.sm),
            Text(message, style: ctx.text.bodyMedium?.copyWith(color: t.textSecondary), textAlign: TextAlign.center),
            const SizedBox(height: Gaps.xl),
            _ConfirmButton(label: confirmLabel, solid: destructive, onPressed: () => Navigator.pop(ctx, true)),
            const SizedBox(height: Gaps.sm),
            SecondaryButton(label: cancelLabel, onPressed: () => Navigator.pop(ctx, false)),
          ],
        ),
      ),
    );
  },
);

class _ConfirmButton extends StatelessWidget {
  const _ConfirmButton({required this.label, required this.solid, required this.onPressed});
  final String label;
  final bool solid;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PressFeedback(
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: solid ? t.danger : t.dangerTint,
          foregroundColor: solid ? Colors.white : t.danger,
          overlayColor: (solid ? Colors.white : t.danger).withValues(alpha: .12),
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
