import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/push/notification_route.dart';
import '../../data/repositories/notifications_repository.dart';
import '../auth/session.dart';

/// Unread notifications (for the bell badge). Invalidate after reading/deleting.
final notificationsUnreadProvider = FutureProvider<int>((ref) async {
  if (!ref.watch(sessionProvider.select((s) => s.signedIn))) return 0;
  try {
    return await ref.watch(notificationsRepositoryProvider).unreadCount();
  } catch (_) {
    return 0;
  }
});

/// Maps a server `data.route` (web paths) to an in-app path, or null when this app has no such screen.
///
/// [studentId] is `data.studentId` of the notification; the live bus (`/transport/live`) needs it to open for the right child.
String? mapServerRoute(String? route, {String? studentId}) {
  if (route == null || route.isEmpty || !route.startsWith('/')) return null;
  final path = Uri.tryParse(route)?.path ?? route;
  // Only conversations open in the app; `/chat/reports` (the office's moderation queue) has no screen here.
  if (path == '/chat' || path.startsWith('/chat/')) {
    if (!path.startsWith('/chat/threads/') || path.length <= '/chat/threads/'.length) return null;
    return path;
  }
  // "Salary paid" opens the payslip (`/payroll/me/payslips/<id>`); the payroll screens of the office have no notification.
  if (path == '/payroll' || path.startsWith('/payroll/')) return isMyPayslipRoute(path) ? path : null;
  // The low-stock notification opens the stock list on its "Low stock" filter (`/inventory/items?lowStock=1`).
  if (path == '/inventory/items') return Uri.tryParse(route)?.queryParameters['lowStock'] == '1' ? '/inventory/items?low=1' : path;
  const prefixes = ['/homework', '/announcements', '/events', '/results', '/fees', '/attendance', '/leave', '/meetings', '/calendar', '/timetable', '/materials', '/tasks', '/notifications', '/transport', '/documents', '/complaints', '/claims', '/inventory', '/activities'];
  for (final p in prefixes) {
    if (path == p || path.startsWith('$p/')) {
      if (path == '/timetable') return timetableRouteFor(route);
      if (path == busLiveRoute) return withStudentContext(path, studentId);
      return path == '/tasks' ? '/tab/1' : path;
    }
  }
  return null;
}

/// `/timetable?date=YYYY-MM-DD` keeps its date (a cover notification opens the teacher's timetable on that day);
/// anything else about the query is dropped.
String timetableRouteFor(String route) {
  final date = Uri.tryParse(route)?.queryParameters['date'];
  if (date != null && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
    // a real calendar day only: 2026-13-45 would otherwise roll over into another date
    final d = DateTime.tryParse(date);
    if (d != null && '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}' == date) return '/timetable?date=$date';
  }
  return '/timetable';
}
