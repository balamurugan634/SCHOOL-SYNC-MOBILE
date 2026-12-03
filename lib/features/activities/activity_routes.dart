import 'package:go_router/go_router.dart';

import 'activities_screen.dart';
import 'activity_detail_screen.dart';
import 'activity_logic.dart';
import 'roll_call_screen.dart';

/// Paths of the activities screens. `/activities/<id>` is what every `activity.*` notification carries in `data.route`.
abstract final class ActivityRoutes {
  static const home = '/activities';

  /// A student's own activities.
  static const my = '/activities/my';
  static const requests = '/activities/requests';
  static const achievements = '/activities/achievements';

  static String detail(String id) => '/activities/$id';
  static String rollCall(String activityId, String sessionId) => '/activities/$activityId/sessions/$sessionId';
}

/// Registered once by `routes_shared_list.dart`. Fixed paths come before `/activities/:id`. Every screen checks permissions itself.
final List<RouteBase> activityRoutes = <RouteBase>[
  GoRoute(
    path: ActivityRoutes.home,
    builder: (c, s) => ActivitiesScreen(initialTab: ActivitiesTab.parse(s.uri.queryParameters['tab'])),
  ),
  GoRoute(
    path: ActivityRoutes.my,
    builder: (c, s) => const ActivitiesScreen(initialTab: ActivitiesTab.mine),
  ),
  GoRoute(
    path: ActivityRoutes.requests,
    builder: (c, s) => const ActivitiesScreen(initialTab: ActivitiesTab.requests),
  ),
  GoRoute(
    path: ActivityRoutes.achievements,
    builder: (c, s) => const ActivitiesScreen(initialTab: ActivitiesTab.achievements),
  ),
  GoRoute(
    path: '/activities/:id',
    builder: (c, s) => ActivityDetailScreen(activityId: s.pathParameters['id']!),
  ),
  GoRoute(
    path: '/activities/:id/sessions/:sid',
    builder: (c, s) => RollCallScreen(activityId: s.pathParameters['id']!, sessionId: s.pathParameters['sid']!),
  ),
];
