import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/me.dart';
import '../auth/session.dart';
import '../meetings/meetings_screen.dart' as family;
import '../teacher/more/timetable_screen.dart';
import '../workspace/meetings/meetings_screen.dart' as staff;
import 'calendar_screen.dart';

/// Notification deep links are the same for every role (`/timetable?date=`, `/calendar`, `/meetings/<id>`); these pick
/// the screen that fits the signed-in person.
bool _isStaff(Experience? e) => e == Experience.teacher || e == Experience.management;

/// `/timetable[?date=YYYY-MM-DD]`: a teacher's week on that day (covers included); students and parents get their timetable.
class TimetableRouteScreen extends ConsumerWidget {
  const TimetableRouteScreen({super.key, this.date});
  final String? date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(sessionProvider.select((s) => s.me?.experience));
    if (e == Experience.teacher) return TeacherTimetableScreen(initialDate: _parse(date));
    return const CalendarScreen(initialTimetable: true, agendaOnly: false);
  }

  static DateTime? _parse(String? s) {
    if (s == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return null;
    return DateTime.tryParse(s);
  }
}

/// `/calendar`: events, holidays and (for staff) birthdays.
class CalendarRouteScreen extends ConsumerWidget {
  const CalendarRouteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(sessionProvider.select((s) => s.me?.experience));
    return CalendarScreen(agendaOnly: _isStaff(e));
  }
}

/// `/meetings/<id>`: the meetings list of the person (parents) or the teacher's meetings.
class MeetingRouteScreen extends ConsumerWidget {
  const MeetingRouteScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(sessionProvider.select((s) => s.me?.experience));
    return _isStaff(e) ? const staff.MeetingsScreen() : const family.MeetingsScreen();
  }
}
