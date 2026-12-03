import 'package:flutter/widgets.dart' show ValueKey;
import 'package:go_router/go_router.dart';

import 'asset_detail_screen.dart';
import 'assets_screen.dart';
import 'inventory_home_screen.dart';
import 'inventory_models.dart';
import 'my_assets_screen.dart';
import 'request_detail_screen.dart';
import 'request_form_screen.dart';
import 'requests_queue_screen.dart';
import 'stock_screen.dart';
import 'stocktake_screens.dart';

/// Paths of the inventory screens. The server puts `/inventory/requests/<id>`, `/inventory/assets/<id>` and `/inventory/items?lowStock=1`
/// in the `inventory.*` notifications.
abstract final class InventoryRoutes {
  static const home = '/inventory';
  static const my = '/inventory/my';
  static const requests = '/inventory/requests';
  static const assets = '/inventory/assets';
  static const items = '/inventory/items';
  static const lowStock = '/inventory/items?low=1';
  static const stocktakes = '/inventory/stocktakes';

  static String request(String id) => '/inventory/requests/$id';
  static String asset(String id) => '/inventory/assets/$id';
  static String stocktake(String id) => '/inventory/stocktakes/$id';

  /// The request form: `kind` item or problem, and the asset a problem is about.
  static String newRequest({RequestKind? kind, String? assetId}) {
    final q = <String, String>{if (kind != null) 'kind': kind.code, 'assetId': ?assetId};
    return Uri(path: '/inventory/request/new', queryParameters: q.isEmpty ? null : q).toString();
  }

  /// The register opened on a filter (the home cards).
  static String assetsWith({String? maintenance, String? warranty}) => Uri(path: assets, queryParameters: {'maintenance': ?maintenance, 'warranty': ?warranty}).toString();
}

/// Registered once by `routes_shared_list.dart`. Fixed paths come before the `:id` ones. Every screen checks the person's permissions itself.
final List<RouteBase> inventoryRoutes = <RouteBase>[
  GoRoute(path: InventoryRoutes.home, builder: (c, s) => const InventoryHomeScreen()),
  GoRoute(path: InventoryRoutes.my, builder: (c, s) => const MyAssetsScreen()),
  GoRoute(
    path: '/inventory/request/new',
    builder: (c, s) => RequestFormScreen(kind: RequestKind.parse(s.uri.queryParameters['kind']), assetId: s.uri.queryParameters['assetId']),
  ),
  GoRoute(path: InventoryRoutes.requests, builder: (c, s) => const RequestsQueueScreen()),
  GoRoute(
    path: '/inventory/requests/:id',
    builder: (c, s) => RequestDetailScreen(requestId: s.pathParameters['id']!),
  ),
  GoRoute(
    path: InventoryRoutes.assets,
    builder: (c, s) => AssetsScreen(
      key: ValueKey('assets-${s.uri.query}'),
      initial: (q: '', status: null, categoryId: null, locationId: null, custody: null, maintenance: s.uri.queryParameters['maintenance'], warranty: s.uri.queryParameters['warranty']),
    ),
  ),
  GoRoute(
    path: '/inventory/assets/:id',
    builder: (c, s) => AssetDetailScreen(assetId: s.pathParameters['id']!),
  ),
  GoRoute(
    path: InventoryRoutes.items,
    builder: (c, s) => StockScreen(lowOnly: s.uri.queryParameters['low'] == '1' || s.uri.queryParameters['lowStock'] == '1'),
  ),
  GoRoute(path: InventoryRoutes.stocktakes, builder: (c, s) => const StocktakesScreen()),
  GoRoute(
    path: '/inventory/stocktakes/:id',
    builder: (c, s) => StocktakeScreen(stocktakeId: s.pathParameters['id']!),
  ),
];
