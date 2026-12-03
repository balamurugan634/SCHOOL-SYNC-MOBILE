import 'package:go_router/go_router.dart';

import '../features/claims/claim_detail_screen.dart';
import '../features/claims/claim_form_screen.dart';
import '../features/claims/claims_access.dart';
import '../features/claims/claims_screen.dart';

/// Paths of the expense claims screens. They are open to every staff experience (teacher, management, ...): the screens decide what the
/// person may see from their permissions. `/claims/<id>` is what the server puts in every `claims.*` notification.
abstract final class ClaimsRoutes {
  static const list = '/claims';

  /// The list opened on one tab (`approve` | `pay` | `mine`), for the home card.
  static String listOn(ClaimsTab tab) => '/claims?tab=${tab.name}';
  static const create = '/claims/new';
  static String detail(String id) => '/claims/$id';
  static String edit(String id) => '/claims/$id/edit';
}

/// Registered once by `app_router.dart`. `/claims/new` comes before `/claims/:id`.
final List<RouteBase> claimsRoutes = <RouteBase>[
  GoRoute(path: ClaimsRoutes.list, builder: (c, s) => ClaimsScreen(initialTab: ClaimsTab.parse(s.uri.queryParameters['tab']))),
  GoRoute(path: ClaimsRoutes.create, builder: (c, s) => const ClaimFormScreen()),
  GoRoute(path: '/claims/:id', builder: (c, s) => ClaimDetailScreen(claimId: s.pathParameters['id']!)),
  GoRoute(path: '/claims/:id/edit', builder: (c, s) => ClaimFormScreen(claimId: s.pathParameters['id'])),
];
