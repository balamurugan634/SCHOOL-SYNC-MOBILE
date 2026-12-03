import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../data/json.dart';
import 'inventory_models.dart';

/// Filter of the asset register. A record, so two equal filters are the same provider.
typedef AssetQuery = ({String q, AssetStatus? status, String? categoryId, String? locationId, String? custody, String? maintenance, String? warranty});
const AssetQuery emptyAssetQuery = (q: '', status: null, categoryId: null, locationId: null, custody: null, maintenance: null, warranty: null);

/// Filter of the stock list.
typedef ItemQuery = ({String q, bool lowStock, String? categoryId, String? locationId});

/// Filter of the request queue ([mineOnly] for the person's own requests).
typedef RequestQuery = ({RequestStatus? status, RequestKind? kind, bool mineOnly, String q});

/// `/inventory/*`. Photos are uploaded first (`POST /files?purpose=inventory`); the calls take the file ids.
class InventoryRepository {
  InventoryRepository(this._api);
  final ApiClient _api;

  // ── everyone with a staff login ──────────────────────────────────────────────

  Future<MyInventory> mine() async => MyInventory.fromJson(jsonMap(await _api.get('/inventory/my')));

  /// The asset a tag (what the QR code says) belongs to. 404 when unknown or disposed.
  Future<AssetLookup> lookup(String tag) async => AssetLookup.fromJson(jsonMap(await _api.get('/inventory/lookup', query: {'tag': tag.trim()})));

  Future<List<CatalogueItem>> catalogue({String q = ''}) async {
    final r = jsonMap(await _api.get('/inventory/catalogue', query: {if (q.trim().isNotEmpty) 'q': q.trim(), 'limit': 50}));
    return jsonList(r['data']).map(CatalogueItem.fromJson).where((i) => i.id.isNotEmpty).toList(growable: false);
  }

  /// Managers see everyone's requests; everyone else only their own (the server decides).
  Future<CursorPage<InvRequest>> requests(RequestQuery f, {String? cursor, int limit = 30}) async => CursorPage.parse(
    await _api.get(
      '/inventory/requests',
      query: {
        if (f.status != null) 'status': f.status!.code,
        if (f.kind != null) 'kind': f.kind!.code,
        if (f.mineOnly) 'mine': '1',
        if (f.q.trim().isNotEmpty) 'q': f.q.trim(),
        'cursor': ?cursor,
        'limit': limit,
      },
    ),
    InvRequest.fromJson,
  );

  Future<InvRequest> request(String id) async => InvRequest.fromJson(jsonMap(await _api.get('/inventory/requests/$id')));

  Future<InvRequest> createItemRequest({String? itemId, String? itemText, required int quantity, required String note, List<String> photoFileIds = const []}) async => InvRequest.fromJson(
    jsonMap(
      await _api.post(
        '/inventory/requests',
        data: {'kind': 'item', 'itemId': itemId, if (itemId == null) 'itemText': itemText?.trim(), 'quantity': quantity, 'note': note.trim(), 'photoFileIds': photoFileIds},
      ),
    ),
  );

  Future<InvRequest> createProblemReport({required String assetId, required ProblemKind problem, required String note, List<String> photoFileIds = const []}) async => InvRequest.fromJson(
    jsonMap(await _api.post('/inventory/requests', data: {'kind': 'problem', 'assetId': assetId, 'problemKind': problem.code, 'note': note.trim(), 'photoFileIds': photoFileIds})),
  );

  Future<InvRequest> cancelRequest(String id) async => InvRequest.fromJson(jsonMap(await _api.post('/inventory/requests/$id/cancel')));
  Future<InvRequest> approveRequest(String id, {String? note}) async =>
      InvRequest.fromJson(jsonMap(await _api.post('/inventory/requests/$id/approve', data: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()})));
  Future<InvRequest> rejectRequest(String id, String note) async => InvRequest.fromJson(jsonMap(await _api.post('/inventory/requests/$id/reject', data: {'note': note.trim()})));

  /// Issues the requested item. [itemId] links a free-text request to a stock item; [quantity] defaults to the requested one.
  Future<InvRequest> issueRequest(String id, {String? itemId, int? quantity, String? note}) async =>
      InvRequest.fromJson(jsonMap(await _api.post('/inventory/requests/$id/issue', data: {'itemId': ?itemId, 'quantity': ?quantity, if (note != null && note.trim().isNotEmpty) 'note': note.trim()})));

  // ── managers: the register ───────────────────────────────────────────────────

  Future<InventoryOverview> overview() async => InventoryOverview.fromJson(jsonMap(await _api.get('/inventory/overview')));

  /// `allowNegativeStock` of the school's inventory rules.
  Future<bool> allowNegativeStock() async => jBool(jsonMap(await _api.get('/inventory/settings'))['allowNegativeStock']);

  Future<List<InvCategory>> categories({String kind = 'asset'}) async =>
      jsonList(jsonMap(await _api.get('/inventory/categories', query: {'kind': kind}))['data']).map(InvCategory.fromJson).toList(growable: false);
  Future<List<InvLocation>> locations() async => jsonList(jsonMap(await _api.get('/inventory/locations'))['data']).map(InvLocation.fromJson).toList(growable: false);

  Future<CursorPage<AssetRow>> assets(AssetQuery f, {String? cursor, int limit = 30}) async => CursorPage.parse(
    await _api.get(
      '/inventory/assets',
      query: {
        if (f.q.trim().isNotEmpty) 'q': f.q.trim(),
        if (f.status != null) 'status': f.status!.code,
        'categoryId': ?f.categoryId,
        'locationId': ?f.locationId,
        'custody': ?f.custody,
        'maintenance': ?f.maintenance,
        'warranty': ?f.warranty,
        'cursor': ?cursor,
        'limit': limit,
      },
    ),
    AssetRow.fromJson,
  );

  Future<AssetDetail> asset(String id) async => AssetDetail.fromJson(jsonMap(await _api.get('/inventory/assets/$id')));

  Future<AssetDetail> assign(String id, {required String staffId, String? note}) async => _detail(await _api.post('/inventory/assets/$id/assign', data: {'staffId': staffId, 'note': _opt(note)}));
  Future<AssetDetail> giveBack(String id, {String? locationId, AssetCondition? condition, String? note}) async =>
      _detail(await _api.post('/inventory/assets/$id/return', data: {'locationId': ?locationId, if (condition != null) 'condition': condition.code, 'note': _opt(note)}));
  Future<AssetDetail> move(String id, {required String locationId, String? note}) async => _detail(await _api.post('/inventory/assets/$id/move', data: {'locationId': locationId, 'note': _opt(note)}));

  /// A condition, a status or both (at least one).
  Future<AssetDetail> setCondition(String id, {AssetCondition? condition, AssetStatus? status, String? note}) async =>
      _detail(await _api.post('/inventory/assets/$id/condition', data: {if (condition != null) 'condition': condition.code, if (status != null) 'status': status.code, 'note': _opt(note)}));

  Future<AssetDetail> recordMaintenance(String id, {required MaintenanceKind kind, required int costMinor, String? vendor, String? note, DateTime? doneOn}) async => _detail(
    await _api.post('/inventory/assets/$id/maintenance', data: {'kind': kind.code, 'costMinor': costMinor, 'vendor': _opt(vendor), 'note': _opt(note), if (doneOn != null) 'doneOn': isoDay(doneOn)}),
  );

  Future<AssetDetail> dispose(String id, {required DisposalType type, required String reason, int valueMinor = 0}) async =>
      _detail(await _api.post('/inventory/assets/$id/dispose', data: {'type': type.code, 'reason': reason.trim(), 'valueMinor': valueMinor}));

  // ── managers: stock ──────────────────────────────────────────────────────────

  Future<CursorPage<StockItem>> items(ItemQuery f, {String? cursor, int limit = 30}) async => CursorPage.parse(
    await _api.get(
      '/inventory/items',
      query: {if (f.q.trim().isNotEmpty) 'q': f.q.trim(), if (f.lowStock) 'lowStock': '1', 'categoryId': ?f.categoryId, 'locationId': ?f.locationId, 'cursor': ?cursor, 'limit': limit},
    ),
    StockItem.fromJson,
  );

  Future<StockItem> item(String id) async => StockItem.fromJson(jsonMap(await _api.get('/inventory/items/$id')));
  Future<CursorPage<StockMovement>> movements(String id, {String? cursor}) async =>
      CursorPage.parse(await _api.get('/inventory/items/$id/movements', query: {'cursor': ?cursor, 'limit': 30}), StockMovement.fromJson);

  /// Issue, receive or count. [body] comes from `stockMovementBody`.
  Future<StockMoveResult> moveStock(String id, Map<String, Object?> body) async => StockMoveResult.fromJson(jsonMap(await _api.post('/inventory/items/$id/movements', data: body)));

  // ── managers: stocktake ──────────────────────────────────────────────────────

  Future<CursorPage<StocktakeSummary>> stocktakes({StocktakeStatus? status, String? cursor}) async =>
      CursorPage.parse(await _api.get('/inventory/stocktakes', query: {if (status != null) 'status': status.code, 'cursor': ?cursor, 'limit': 30}), StocktakeSummary.fromJson);

  Future<StocktakeDetail> stocktake(String id) async => StocktakeDetail.fromJson(jsonMap(await _api.get('/inventory/stocktakes/$id')));

  Future<StocktakeDetail> startStocktake({required String locationId, bool includeAssets = true, bool includeItems = true, String? title}) async =>
      StocktakeDetail.fromJson(jsonMap(await _api.post('/inventory/stocktakes', data: {'locationId': locationId, 'includeAssets': includeAssets, 'includeItems': includeItems, 'title': _opt(title)})));

  /// Ticks assets (`result`: found | missing | damaged | null to clear) and counts items (`countedQuantity`) in one call.
  Future<({StocktakeSummary summary, List<StocktakeLine> updated})> countLines(String id, List<StocktakeTick> ticks) async {
    final r = jsonMap(
      await _api.post(
        '/inventory/stocktakes/$id/count',
        data: {
          'lines': [for (final t in ticks) t.toJson()],
        },
      ),
    );
    return (summary: StocktakeSummary.fromJson(jsonMap(r['stocktake'])), updated: jsonList(r['updated']).map(StocktakeLine.fromJson).toList(growable: false));
  }

  Future<StocktakeClose> closeStocktake(String id, {bool markMissingLost = true, bool markDamaged = true}) async =>
      StocktakeClose.fromJson(jsonMap(await _api.post('/inventory/stocktakes/$id/close', data: {'markMissingLost': markMissingLost, 'markDamaged': markDamaged})));

  Future<StocktakeSummary> cancelStocktake(String id) async => StocktakeSummary.fromJson(jsonMap(await _api.post('/inventory/stocktakes/$id/cancel')));

  /// The bytes of a photo (authenticated).
  Future<Uint8List> photoBytes(String fileId) => _api.download('/files/$fileId');

  AssetDetail _detail(Object? body) => AssetDetail.fromJson(jsonMap(body));
  static String? _opt(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
}

/// One tick (an asset) or count (an item) of a stocktake line. A null [result] / [counted] clears the mark.
class StocktakeTick {
  const StocktakeTick.asset(this.lineId, this.result) : counted = null, isAsset = true;
  const StocktakeTick.count(this.lineId, this.counted) : result = null, isAsset = false;

  final String lineId;
  final StocktakeResult? result;
  final int? counted;
  final bool isAsset;

  Map<String, Object?> toJson() => {'lineId': lineId, if (isAsset) 'result': result?.code else 'countedQuantity': counted};
}

final inventoryRepositoryProvider = Provider<InventoryRepository>((ref) => InventoryRepository(ref.watch(apiClientProvider)));
