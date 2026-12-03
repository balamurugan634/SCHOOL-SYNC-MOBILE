import 'package:flutter/material.dart';

// Duration and curve constants live in motion.dart; re-exported here so older imports of tokens.dart keep working.
export 'motion.dart' show Motion;

/// 4 dp grid (design.md section 4). Scale: 4, 8, 12, 16, 20, 24, 32, 40, 56, 80.
abstract final class Gaps {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double huge = 32;
  static const double section = 32;

  /// Horizontal page padding on phones.
  static const double page = 16;

  /// Space the floating bottom bar takes (bar height + its margins). Scroll content that must clear it adds this.
  static const double navClearance = 96;
}

/// Mobile refresh: 8 (badges), 12 (controls: buttons, inputs, menus), 16 (cards), 20 (hero cards, dialogs, sheets), 999 (pills).
/// Older names keep working: `lg` and `xl` grew with the refresh, so `Radii.card` is 16 and `Radii.dialog` 20.
abstract final class Radii {
  /// Badges, small inner shapes.
  static const double sm = 8;

  /// Controls: buttons, inputs, menus, snack bars.
  static const double md = 12;

  /// Cards, list tiles, banners.
  static const double lg = 16;

  /// Hero cards, dialogs, sheets.
  static const double xl = 20;

  /// Large hero surfaces.
  static const double xxl = 28;

  /// Tinted icon tiles (quick actions, list leading icons).
  static const double tile = 14;

  /// Pills, chips, avatars.
  static const double pill = 999;

  static BorderRadius get card => BorderRadius.circular(lg);
  static BorderRadius get field => BorderRadius.circular(md);
  static BorderRadius get badge => BorderRadius.circular(sm);
  static BorderRadius get dialog => BorderRadius.circular(xl);
  static BorderRadius get hero => BorderRadius.circular(xl);
  static BorderRadius get iconTile => BorderRadius.circular(tile);
  static BorderRadius get sheet => const BorderRadius.vertical(top: Radius.circular(24));
}

/// Elevation recipes (mobile refresh). Very soft, ink-tinted shadows in light mode; none in dark mode, where elevation is a lighter
/// surface plus a border. Read them with `context.tokens.shadowCard` (see theme.dart) or call these with `dark`.
abstract final class Elevations {
  static const Color _ink = Color(0xFF182B32);

  /// Cards at rest.
  static List<BoxShadow> card(bool dark) =>
      dark ? const [] : const [BoxShadow(color: Color(0x0A182B32), blurRadius: 2, offset: Offset(0, 1)), BoxShadow(color: Color(0x0D182B32), blurRadius: 18, offset: Offset(0, 6))];

  /// Cards that float a little more (hero, selected).
  static List<BoxShadow> raised(bool dark) =>
      dark ? const [] : const [BoxShadow(color: Color(0x0F182B32), blurRadius: 4, offset: Offset(0, 2)), BoxShadow(color: Color(0x14182B32), blurRadius: 28, offset: Offset(0, 12))];

  /// The floating bottom bar and floating action buttons.
  static List<BoxShadow> floating(bool dark) => dark
      ? const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8))]
      : [BoxShadow(color: _ink.withValues(alpha: .08), blurRadius: 4, offset: const Offset(0, 1)), BoxShadow(color: _ink.withValues(alpha: .12), blurRadius: 30, offset: const Offset(0, 10))];
}
