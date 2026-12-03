import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'avatars.dart';
import 'overlays.dart';
import 'press_scale.dart';
import 'theme.dart';
import 'tint.dart';
import 'tokens.dart';

/// One choice in the [ExperienceSwitchSheet] (a role such as Parent, Teacher, Student).
class ExperienceOption {
  const ExperienceOption({required this.id, required this.title, required this.subtitle, required this.icon, this.color});
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;

  /// Tile hue (default: the school's brand).
  final Color? color;
}

/// One choice in the [ChildSwitchSheet].
class ChildOption {
  const ChildOption({required this.id, required this.name, required this.subtitle, this.photoUrl});
  final String id;
  final String name;

  /// For example "Grade 7-A".
  final String subtitle;
  final String? photoUrl;
}

/// The animated check circle at the right of a selectable row.
class _CheckDot extends StatelessWidget {
  const _CheckDot({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AnimatedContainer(
      duration: Motion.fast,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? t.brand.solid : Colors.transparent,
        border: Border.all(color: selected ? t.brand.solid : t.borderStrong, width: 1.5),
      ),
      child: AnimatedScale(
        scale: selected ? 1 : 0,
        duration: Motion.fast,
        curve: Motion.pop,
        child: Icon(Icons.check_rounded, size: 16, color: t.brand.onSolid),
      ),
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.leading, required this.title, required this.subtitle, required this.selected, required this.onTap});
  final Widget leading;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      selected: selected,
      child: PressScale(
        onTap: onTap,
        scale: .985,
        child: AnimatedContainer(
          duration: Motion.fast,
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(horizontal: Gaps.md + 2, vertical: Gaps.md),
          decoration: BoxDecoration(
            color: selected ? t.brand.soft : t.surface,
            borderRadius: Radii.card,
            border: Border.all(color: selected ? t.brand.solid : t.border, width: selected ? 1.5 : 1),
          ),
          child: Row(
            children: [
              leading,
              const SizedBox(width: Gaps.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Gaps.sm),
              _CheckDot(selected: selected),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Switch experience": one soft card per experience (tinted icon, title, what it is for) with a check on the active one.
///
/// A reusable visual shell. The app does not wire it today because a SchoolSync user has exactly one experience; use it
/// when an account can hold several. [onSelected] receives the id; the sheet closes itself after a short beat.
class ExperienceSwitchSheet extends StatelessWidget {
  const ExperienceSwitchSheet({super.key, required this.options, required this.selectedId, required this.onSelected, this.title = 'Switch experience'});

  final List<ExperienceOption> options;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final String title;

  static Future<void> show(BuildContext context, {required List<ExperienceOption> options, required String selectedId, required ValueChanged<String> onSelected, String title = 'Switch experience'}) =>
      showAppSheet<void>(
        context,
        builder: (_) => ExperienceSwitchSheet(options: options, selectedId: selectedId, onSelected: onSelected, title: title),
      );

  @override
  Widget build(BuildContext context) => SheetFrame(
    title: title,
    child: Column(
      children: [
        for (final (i, o) in options.indexed) ...[
          if (i > 0) const SizedBox(height: Gaps.sm),
          _ChoiceRow(
            leading: IconTile(icon: o.icon, color: o.color, size: 44),
            title: o.title,
            subtitle: o.subtitle,
            selected: o.id == selectedId,
            onTap: () {
              HapticFeedback.selectionClick();
              onSelected(o.id);
              Navigator.of(context).maybePop();
            },
          ),
        ],
      ],
    ),
  );
}

/// "My children": one soft card per child (avatar, name, grade) with a check on the active one, and an optional "Add child" row.
/// A reusable shell for a parent with more than one child; `ChildSelector` (the chip strip) stays the in-page switcher.
class ChildSwitchSheet extends StatelessWidget {
  const ChildSwitchSheet({super.key, required this.options, required this.selectedId, required this.onSelected, this.onAddChild, this.title = 'My children'});

  final List<ChildOption> options;
  final String? selectedId;
  final ValueChanged<String> onSelected;

  /// When set, an "Add child" row closes the sheet and calls it.
  final VoidCallback? onAddChild;
  final String title;

  static Future<void> show(
    BuildContext context, {
    required List<ChildOption> options,
    required String? selectedId,
    required ValueChanged<String> onSelected,
    VoidCallback? onAddChild,
    String title = 'My children',
  }) => showAppSheet<void>(
    context,
    builder: (_) => ChildSwitchSheet(options: options, selectedId: selectedId, onSelected: onSelected, onAddChild: onAddChild, title: title),
  );

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SheetFrame(
      title: title,
      child: Column(
        children: [
          for (final (i, c) in options.indexed) ...[
            if (i > 0) const SizedBox(height: Gaps.sm),
            _ChoiceRow(
              leading: UserAvatar(name: c.name, url: c.photoUrl, size: 44),
              title: c.name,
              subtitle: c.subtitle,
              selected: c.id == selectedId,
              onTap: () {
                HapticFeedback.selectionClick();
                onSelected(c.id);
                Navigator.of(context).maybePop();
              },
            ),
          ],
          if (onAddChild != null) ...[
            const SizedBox(height: Gaps.sm),
            PressScale(
              onTap: () {
                Navigator.of(context).maybePop();
                onAddChild!();
              },
              scale: .985,
              semanticLabel: 'Add child',
              excludeSemantics: true,
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: Radii.card,
                  border: Border.all(color: t.borderStrong),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, color: t.brand.ink),
                    const SizedBox(width: 6),
                    Text(
                      'Add child',
                      style: context.text.labelLarge?.copyWith(color: t.brand.ink, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
