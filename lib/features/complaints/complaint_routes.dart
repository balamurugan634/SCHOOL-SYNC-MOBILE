import 'package:go_router/go_router.dart';

import 'complaint_detail_screen.dart';
import 'complaint_form_screen.dart';
import 'complaint_queue_screen.dart';
import 'complaints_screen.dart';

/// Paths of the complaints screens. `/complaints/<id>` is what every `complaint.*` notification carries in `data.route`.
abstract final class ComplaintRoutes {
  /// My complaints (students: "Help & complaints", staff: "Contact management").
  static const list = '/complaints';
  static const newComplaint = '/complaints/new';

  /// The handler queue (`complaints:manage` at school scope).
  static const queue = '/complaints/queue';
  static String detail(String id) => '/complaints/$id';
}

/// Registered once by `routes_shared_list.dart`. The fixed paths come before `/complaints/:id`.
final List<RouteBase> complaintRoutes = <RouteBase>[
  GoRoute(path: ComplaintRoutes.list, builder: (c, s) => const ComplaintsScreen()),
  GoRoute(path: ComplaintRoutes.newComplaint, builder: (c, s) => const ComplaintFormScreen()),
  GoRoute(path: ComplaintRoutes.queue, builder: (c, s) => const ComplaintQueueScreen()),
  GoRoute(path: '/complaints/:id', builder: (c, s) => ComplaintDetailScreen(id: s.pathParameters['id']!)),
];
