import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/network/app_exception.dart';
import '../../data/models/family.dart';
import '../auth/session.dart';
import '../profile/account_widgets.dart';
import 'add_child_sheet.dart';
import 'family_messages.dart';
import 'family_providers.dart';

/// "Your children": the student logins of this family on this phone, the one signed in ticked, an unread badge on the others.
/// Tap another child to switch to that child; "Add another child" links one more login; a child can be removed (with a confirmation).
/// Shown for student logins only (a parent or staff account has no family).
class FamilySection extends ConsumerStatefulWidget {
  const FamilySection({super.key});

  @override
  ConsumerState<FamilySection> createState() => _FamilySectionState();
}

class _FamilySectionState extends ConsumerState<FamilySection> {
  String? _busyId;

  void _toast(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _switchTo(FamilyMember m) async {
    if (_busyId != null) return;
    setState(() => _busyId = m.userId);
    try {
      // On success the whole app starts again as that child (this screen goes away), so there is nothing to do afterwards.
      await ref.read(sessionProvider.notifier).switchChild(m.userId);
    } catch (e) {
      if (!mounted) return;
      _toast(describeFamilyFailure(e).message);
      if (AppException.from(e).code == 'NOT_IN_FAMILY') unawaited(ref.read(familyProvider.notifier).refresh());
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _remove(FamilyMember m) async {
    final ok = await showConfirmSheet(
      context,
      icon: Icons.person_remove_outlined,
      title: 'Remove ${m.firstName}?',
      message: '${m.name} will no longer be in your children on this phone. Their own login and password keep working. You can add them again with that username and password.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    setState(() => _busyId = m.userId);
    try {
      await ref.read(familyProvider.notifier).unlink(m.userId);
      if (mounted) _toast('${m.firstName} was removed.');
    } catch (e) {
      if (mounted) _toast(describeFamilyFailure(e).message);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _add() async {
    final added = await showAddChildSheet(context);
    if (added != null && mounted) _toast('${added.firstName} was added to your children.');
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider.select((s) => s.me));
    if (me == null || me.userType != 'student') return const SizedBox.shrink();
    final readOnly = ref.watch(sessionProvider.select((s) => s.siteInfo?.readOnly ?? false));
    final family = ref.watch(familyProvider);
    // Until the list arrives (or when it cannot be loaded) the child signed in is shown on its own.
    final loaded = family.value;
    final members = loaded != null && loaded.members.isNotEmpty
        ? loaded.members
        : [FamilyMember(userId: me.id, studentId: me.profile.studentId, name: me.displayName, className: [me.profile.gradeName, me.profile.sectionName].where((e) => e != null && e.isNotEmpty).join(' '))];
    final failed = family.hasError && loaded == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const GroupLabel('Your children'),
        RowGroup(
          children: [
            for (final m in members)
              FamilyChildRow(
                member: m,
                current: m.userId == me.id,
                busy: _busyId == m.userId,
                locked: _busyId != null,
                onTap: () => _switchTo(m),
                onRemove: m.userId == me.id ? null : () => _remove(m),
              ),
            if (!readOnly) ListRow(title: 'Add another child', subtitle: 'Use their username and password to switch between them here.', leading: Icons.person_add_alt_1_outlined, onTap: _add),
          ],
        ),
        if (failed)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, Gaps.sm, 4, 0),
            child: Text('Could not load your other children. Pull down on the home screen to try again.', style: context.text.bodySmall?.copyWith(color: context.tokens.textSecondary)),
          ),
      ],
    );
  }
}

/// One child of the family: avatar, name, class, an unread badge, and a tick on the one signed in (a menu with Remove on the others).
class FamilyChildRow extends StatelessWidget {
  const FamilyChildRow({super.key, required this.member, required this.current, this.busy = false, this.locked = false, this.onTap, this.onRemove});

  final FamilyMember member;
  final bool current;
  final bool busy;

  /// Another switch is on its way: nothing else can be tapped.
  final bool locked;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final canTap = !current && member.active && !locked && onTap != null;
    final subtitle = [if (!member.active) 'Login disabled' else if (member.className != null && member.className!.isNotEmpty) member.className!].join('  ·  ');
    final label = '${member.name}${subtitle.isEmpty ? '' : ', $subtitle'}${current ? ', signed in' : ''}${member.unread > 0 ? ', ${member.unread} unread' : ''}';
    final trailing = busy
        ? const Padding(padding: EdgeInsets.only(right: Gaps.lg), child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4)))
        : current
        ? Padding(padding: const EdgeInsets.only(right: Gaps.lg), child: Icon(Icons.check_circle_rounded, color: t.brand.solid, semanticLabel: 'Signed in'))
        : onRemove != null
        ? PopupMenuButton<String>(
            tooltip: 'More for ${member.firstName}',
            enabled: !locked,
            icon: Icon(Icons.more_vert_rounded, color: t.textTertiary),
            onSelected: (_) => onRemove!(),
            itemBuilder: (_) => const [PopupMenuItem(value: 'remove', height: 48, child: Text('Remove from my children'))],
          )
        : const SizedBox(width: Gaps.lg);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: canTap,
              selected: current,
              label: label,
              excludeSemantics: true,
              onTap: canTap ? onTap : null,
              child: InkWell(
                onTap: canTap ? onTap : null,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.sm, 0, Gaps.sm),
                  child: Row(
                    children: [
                      UserAvatar(name: member.name, size: 40, ringColor: current ? t.brand.solid : null),
                      const SizedBox(width: Gaps.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(member.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(fontWeight: current ? FontWeight.w700 : FontWeight.w500)),
                            if (subtitle.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall)),
                          ],
                        ),
                      ),
                      if (member.unread > 0 && !current) ...[const SizedBox(width: Gaps.sm), StatusChip('${member.unread > 99 ? '99+' : member.unread} new', tone: StatusTone.accent)],
                      const SizedBox(width: Gaps.sm),
                    ],
                  ),
                ),
              ),
            ),
          ),
          trailing,
        ],
      ),
    );
  }
}
