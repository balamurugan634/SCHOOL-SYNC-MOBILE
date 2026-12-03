import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/paged.dart';
import '../../data/json.dart' show CursorPage;
import '../auth/session.dart';
import 'inventory_logic.dart';
import 'inventory_models.dart';
import 'inventory_repository.dart';

/// The signed-in account. Every inventory provider watches it, so nothing one account loaded is shown to the next.
final inventoryAccountProvider = Provider<String?>((ref) => ref.watch(sessionProvider.select((s) => s.signedIn ? s.me?.id : null)));

final inventoryAccessProvider = Provider<InventoryAccess>((ref) => InventoryAccess.of(ref.watch(sessionProvider.select((s) => s.me))));

InventoryRepository _repo(Ref ref) {
  ref.watch(inventoryAccountProvider);
  return ref.watch(inventoryRepositoryProvider);
}

/// "My assets" and "my requests".
final myInventoryProvider = FutureProvider.autoDispose<MyInventory>((ref) => _repo(ref).mine());

/// The cards of the manager's home.
final inventoryOverviewProvider = FutureProvider.autoDispose<InventoryOverview>((ref) => _repo(ref).overview());

/// The school's `allowNegativeStock` rule. A failure (a role that may not read the rules) means "no".
final allowNegativeStockProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    return await _repo(ref).allowNegativeStock();
  } catch (_) {
    return false;
  }
});

final inventoryAssetCategoriesProvider = FutureProvider.autoDispose<List<InvCategory>>((ref) => _repo(ref).categories());
final inventoryLocationsProvider = FutureProvider.autoDispose<List<InvLocation>>((ref) => _repo(ref).locations());

/// The items a request may ask for, searched by name.
final inventoryCatalogueProvider = FutureProvider.autoDispose.family<List<CatalogueItem>, String>((ref, q) => _repo(ref).catalogue(q: q));

class AssetListNotifier extends CursorNotifier<AssetRow, AssetQuery> {
  AssetListNotifier(super.arg);

  @override
  Future<CursorList<AssetRow>> build() {
    ref.watch(inventoryAccountProvider);
    return super.build();
  }

  @override
  Future<CursorPage<AssetRow>> fetch(String? cursor) => ref.read(inventoryRepositoryProvider).assets(arg, cursor: cursor);
}

final assetListProvider = AsyncNotifierProvider.autoDispose.family<AssetListNotifier, CursorList<AssetRow>, AssetQuery>(AssetListNotifier.new);

/// One asset with its timeline (managers only).
final assetDetailProvider = FutureProvider.autoDispose.family<AssetDetail, String>((ref, id) => _repo(ref).asset(id));

class StockListNotifier extends CursorNotifier<StockItem, ItemQuery> {
  StockListNotifier(super.arg);

  @override
  Future<CursorList<StockItem>> build() {
    ref.watch(inventoryAccountProvider);
    return super.build();
  }

  @override
  Future<CursorPage<StockItem>> fetch(String? cursor) => ref.read(inventoryRepositoryProvider).items(arg, cursor: cursor);

  /// Puts a changed item into the loaded list at once (after a stock move) without refetching the page.
  void replace(StockItem item) => edit((items) => [for (final i in items) i.id == item.id ? item : i]);
}

final stockListProvider = AsyncNotifierProvider.autoDispose.family<StockListNotifier, CursorList<StockItem>, ItemQuery>(StockListNotifier.new);

/// The ledger of one item (newest first), first page.
final itemMovementsProvider = FutureProvider.autoDispose.family<CursorPage<StockMovement>, String>((ref, id) => _repo(ref).movements(id));

class RequestListNotifier extends CursorNotifier<InvRequest, RequestQuery> {
  RequestListNotifier(super.arg);

  @override
  Future<CursorList<InvRequest>> build() {
    ref.watch(inventoryAccountProvider);
    return super.build();
  }

  @override
  Future<CursorPage<InvRequest>> fetch(String? cursor) => ref.read(inventoryRepositoryProvider).requests(arg, cursor: cursor);
}

final requestListProvider = AsyncNotifierProvider.autoDispose.family<RequestListNotifier, CursorList<InvRequest>, RequestQuery>(RequestListNotifier.new);

final requestDetailProvider = FutureProvider.autoDispose.family<InvRequest, String>((ref, id) => _repo(ref).request(id));

class StocktakeListNotifier extends CursorNotifier<StocktakeSummary, StocktakeStatus?> {
  StocktakeListNotifier(super.arg);

  @override
  Future<CursorList<StocktakeSummary>> build() {
    ref.watch(inventoryAccountProvider);
    return super.build();
  }

  @override
  Future<CursorPage<StocktakeSummary>> fetch(String? cursor) => ref.read(inventoryRepositoryProvider).stocktakes(status: arg, cursor: cursor);
}

final stocktakeListProvider = AsyncNotifierProvider.autoDispose.family<StocktakeListNotifier, CursorList<StocktakeSummary>, StocktakeStatus?>(StocktakeListNotifier.new);

final stocktakeDetailProvider = FutureProvider.autoDispose.family<StocktakeDetail, String>((ref, id) => _repo(ref).stocktake(id));

/// The bytes of a photo, kept while a screen shows it.
final inventoryPhotoProvider = FutureProvider.autoDispose.family<Uint8List, String>((ref, fileId) => _repo(ref).photoBytes(fileId));

/// Everything that shows inventory data, after a change made on this phone (the server also announces `inventory` to every open screen).
void refreshInventory(WidgetRef ref, {String? assetId, String? requestId}) {
  ref.invalidate(myInventoryProvider);
  ref.invalidate(inventoryOverviewProvider);
  ref.invalidate(assetListProvider);
  ref.invalidate(stockListProvider);
  ref.invalidate(requestListProvider);
  ref.invalidate(stocktakeListProvider);
  if (assetId != null) {
    ref.invalidate(assetDetailProvider(assetId));
  } else {
    ref.invalidate(assetDetailProvider);
  }
  if (requestId != null) {
    ref.invalidate(requestDetailProvider(requestId));
  } else {
    ref.invalidate(requestDetailProvider);
  }
}
