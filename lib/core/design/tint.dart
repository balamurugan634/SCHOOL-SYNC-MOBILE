import 'package:flutter/material.dart';

import 'tokens.dart';
import 'theme.dart';

/// A hue used as a soft tinted background plus a strong foreground, in both themes (the "tinted icon tile" look).
/// [soft] is the base blended over the surface (12 % light, 22 % dark); [strong] is the icon/text colour on it.
@immutable
class Tint {
  const Tint(this.base);

  final Color base;

  Color soft(SchoolSyncTheme t) => Color.alphaBlend(base.withValues(alpha: t.dark ? .22 : .12), t.surface);
  Color strong(SchoolSyncTheme t) => t.dark ? Color.lerp(base, Colors.white, .4)! : base;
  Color track(SchoolSyncTheme t) => base.withValues(alpha: t.dark ? .25 : .18);
}

/// The tinted rounded-square icon tile used by quick actions, list tiles, stat tiles and empty states.
///
/// [color] is the hue (defaults to the school's brand); the tile is a soft wash of it, the icon its strong form.
/// Decorative: it carries no semantics (the row or button around it labels itself).
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, this.color, this.size = 44, this.iconSize, this.radius});

  final IconData icon;
  final Color? color;
  final double size;
  final double? iconSize;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tint = Tint(color ?? t.brand.bright);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color == null ? t.brand.soft : tint.soft(t), borderRadius: BorderRadius.circular(radius ?? (size >= 52 ? Radii.tile + 4 : Radii.tile))),
        child: Icon(icon, size: iconSize ?? size * .5, color: color == null ? t.brand.ink : tint.strong(t)),
      ),
    );
  }
}
