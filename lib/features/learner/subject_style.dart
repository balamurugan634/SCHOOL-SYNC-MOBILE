import 'package:flutter/material.dart';

import '../../core/design/design.dart';

/// A tinted icon for a subject, picked from its name (so Mathematics is always the calculator, Science the flask).
IconData subjectIcon(String? name) {
  final n = (name ?? '').toLowerCase();
  if (n.contains('math')) return Icons.calculate_rounded;
  if (n.contains('english') || n.contains('literature')) return Icons.menu_book_rounded;
  if (n.contains('hindi') || n.contains('tamil') || n.contains('language') || n.contains('sanskrit') || n.contains('french')) return Icons.translate_rounded;
  if (n.contains('science') || n.contains('physics') || n.contains('chem') || n.contains('bio')) return Icons.science_rounded;
  if (n.contains('computer') || n.contains('ict') || n == 'it') return Icons.computer_rounded;
  if (n.contains('art') || n.contains('craft') || n.contains('draw')) return Icons.palette_rounded;
  if (n.contains('physical') || n.contains('sport') || n == 'pe') return Icons.sports_soccer_rounded;
  if (n.contains('social') || n.contains('history') || n.contains('geo')) return Icons.public_rounded;
  if (n.contains('music')) return Icons.music_note_rounded;
  return Icons.school_rounded;
}

/// A stable hue for a subject: the same subject always gets the same chart colour, on every screen.
Color subjectHue(SchoolSyncTheme t, String? name) {
  final s = (name ?? '').toLowerCase();
  if (s.isEmpty) return t.brand.solid;
  var sum = 0;
  for (final c in s.codeUnits) {
    sum = (sum * 31 + c) & 0x7fffffff;
  }
  return t.chart[sum % t.chart.length];
}
