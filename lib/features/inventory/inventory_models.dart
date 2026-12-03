import '../../data/json.dart';

/// Inventory and assets (`/inventory/*`; contract in `packages/shared/src/inventory.ts` of the API repo). Every parser is tolerant: a missing
/// or unknown field never throws. Money is an integer in minor units (paise), dates are school-local `YYYY-MM-DD`.

T _byCode<T extends Enum>(List<T> values, Object? v, T fallback, String Function(T) code) {
  for (final e in values) {
    if (code(e) == v) return e;
  }
  return fallback;
}

enum AssetStatus {
  inUse('in_use', 'In use'),
  inStore('in_store', 'In store'),
  underRepair('under_repair', 'Under repair'),
  lost('lost', 'Lost'),
  disposed('disposed', 'Disposed');

  const AssetStatus(this.code, this.label);
  final String code;
  final String label;
  static AssetStatus parse(Object? v) => _byCode(values, v, inStore, (e) => e.code);

  /// The statuses a manager may set with the condition action (`disposed` has its own action).
  static const settable = [inUse, inStore, underRepair, lost];
}

enum AssetCondition {
  newer('new', 'New'),
  good('good', 'Good'),
  fair('fair', 'Fair'),
  poor('poor', 'Poor'),
  damaged('damaged', 'Damaged'),
  disposed('disposed', 'Disposed');

  const AssetCondition(this.code, this.label);
  final String code;
  final String label;
  static AssetCondition parse(Object? v) => _byCode(values, v, good, (e) => e.code);

  static const settable = [newer, good, fair, poor, damaged];
}

enum MaintenanceKind {
  service('service', 'Service'),
  repair('repair', 'Repair'),
  inspection('inspection', 'Inspection');

  const MaintenanceKind(this.code, this.label);
  final String code;
  final String label;
  static MaintenanceKind parse(Object? v) => _byCode(values, v, service, (e) => e.code);
}

enum DisposalType {
  sold('sold', 'Sold'),
  scrapped('scrapped', 'Scrapped'),
  donated('donated', 'Donated'),
  lost('lost', 'Lost'),
  other('other', 'Other');

  const DisposalType(this.code, this.label);
  final String code;
  final String label;
  static DisposalType parse(Object? v) => _byCode(values, v, other, (e) => e.code);
}

enum RequestKind {
  item('item', 'Item'),
  problem('problem', 'Problem');

  const RequestKind(this.code, this.label);
  final String code;
  final String label;
  static RequestKind parse(Object? v) => _byCode(values, v, item, (e) => e.code);
}

enum RequestStatus {
  pending('pending', 'Waiting'),
  approved('approved', 'Approved'),
  issued('issued', 'Issued'),
  rejected('rejected', 'Rejected'),
  cancelled('cancelled', 'Withdrawn');

  const RequestStatus(this.code, this.label);
  final String code;
  final String label;
  static RequestStatus parse(Object? v) => _byCode(values, v, pending, (e) => e.code);

  /// Still waiting for the store (the requester may withdraw it; a manager may decide it).
  bool get open => this == pending;
}

enum ProblemKind {
  broken('broken', 'Broken'),
  lost('lost', 'Lost'),
  needsRepair('needs_repair', 'Needs repair'),
  other('other', 'Something else');

  const ProblemKind(this.code, this.label);
  final String code;
  final String label;
  static ProblemKind? parse(Object? v) => v == null ? null : _byCode(values, v, other, (e) => e.code);
}

enum StockMovementKind {
  receive('receive', 'Received'),
  issue('issue', 'Issued'),
  returned('return', 'Returned'),
  adjust('adjust', 'Count correction'),
  writeOff('write_off', 'Written off');

  const StockMovementKind(this.code, this.label);
  final String code;
  final String label;
  static StockMovementKind parse(Object? v) => _byCode(values, v, adjust, (e) => e.code);
}

enum StocktakeStatus {
  open('open', 'Open'),
  closed('closed', 'Closed'),
  cancelled('cancelled', 'Cancelled');

  const StocktakeStatus(this.code, this.label);
  final String code;
  final String label;
  static StocktakeStatus parse(Object? v) => _byCode(values, v, open, (e) => e.code);
}

enum StocktakeResult {
  found('found', 'Found'),
  missing('missing', 'Missing'),
  damaged('damaged', 'Damaged');

  const StocktakeResult(this.code, this.label);
  final String code;
  final String label;
  static StocktakeResult? parse(Object? v) => v == null ? null : _byCode(values, v, found, (e) => e.code);
}

/// A photo of an asset or a request (`{ fileId, name, mimeType, sizeBytes, url }`).
class InvPhoto {
  const InvPhoto({required this.fileId, required this.name, this.mimeType = '', this.sizeBytes = 0});
  final String fileId;
  final String name;
  final String mimeType;
  final int sizeBytes;

  bool get isImage => mimeType.startsWith('image/') || mimeType.isEmpty;

  factory InvPhoto.fromJson(Json j) => InvPhoto(fileId: jStrOr(j['fileId'] ?? j['id']), name: jStrOr(j['name'], 'Photo'), mimeType: jStrOr(j['mimeType']), sizeBytes: jInt(j['sizeBytes']));
  static List<InvPhoto> list(Object? v) => jsonList(v).map(InvPhoto.fromJson).where((p) => p.fileId.isNotEmpty).toList(growable: false);
}

/// One row of the asset register.
class AssetRow {
  const AssetRow({
    required this.id,
    required this.tag,
    required this.name,
    this.categoryName = '',
    this.status = AssetStatus.inStore,
    this.condition = AssetCondition.good,
    this.locationName,
    this.custodianName,
    this.custodianStaffId,
    this.make,
    this.model,
    this.serialNo,
    this.costMinor = 0,
    this.bookValueMinor = 0,
    this.warrantyUntil,
    this.nextMaintenanceDue,
  });

  final String id;
  final String tag;
  final String name;
  final String categoryName;
  final AssetStatus status;
  final AssetCondition condition;
  final String? locationName;
  final String? custodianName;
  final String? custodianStaffId;
  final String? make;
  final String? model;
  final String? serialNo;
  final int costMinor;
  final int bookValueMinor;
  final DateTime? warrantyUntil;
  final DateTime? nextMaintenanceDue;

  /// No custodian: anybody may use it.
  bool get commonUse => custodianStaffId == null;

  /// "Dell Latitude 3420" when there is a make or a model.
  String get makeModel => [make, model].where((e) => e != null && e.trim().isNotEmpty).join(' ');

  factory AssetRow.fromJson(Json j) => AssetRow(
    id: jStrOr(j['id']),
    tag: jStrOr(j['tag']),
    name: jStrOr(j['name'], 'Asset'),
    categoryName: jStrOr(j['categoryName']),
    status: AssetStatus.parse(j['status']),
    condition: AssetCondition.parse(j['condition']),
    locationName: jStr(j['locationName']),
    custodianName: jStr(j['custodianName']),
    custodianStaffId: jStr(j['custodianStaffId']),
    make: jStr(j['make']),
    model: jStr(j['model']),
    serialNo: jStr(j['serialNo']),
    costMinor: jInt(j['costMinor']),
    bookValueMinor: jInt(j['bookValueMinor']),
    warrantyUntil: jDay(j['warrantyUntil']),
    nextMaintenanceDue: jDay(j['nextMaintenanceDue']),
  );
}

class AssetEvent {
  const AssetEvent({required this.id, required this.kind, required this.summary, this.at, this.actorName, this.note});
  final String id;
  final String kind;
  final String summary;
  final DateTime? at;
  final String? actorName;
  final String? note;

  factory AssetEvent.fromJson(Json j) =>
      AssetEvent(id: jStrOr(j['id']), kind: jStrOr(j['kind']), summary: jStrOr(j['summary']), at: jDate(j['at']), actorName: jStr(j['actorName']), note: jStr(j['note']));
}

class MaintenanceRecord {
  const MaintenanceRecord({required this.id, required this.kind, this.doneOn, this.costMinor = 0, this.vendor, this.note, this.actorName});
  final String id;
  final MaintenanceKind kind;
  final DateTime? doneOn;
  final int costMinor;
  final String? vendor;
  final String? note;
  final String? actorName;

  factory MaintenanceRecord.fromJson(Json j) => MaintenanceRecord(
    id: jStrOr(j['id']),
    kind: MaintenanceKind.parse(j['kind']),
    doneOn: jDay(j['doneOn']),
    costMinor: jInt(j['costMinor']),
    vendor: jStr(j['vendor']),
    note: jStr(j['note']),
    actorName: jStr(j['actorName']),
  );
}

class AssetDisposal {
  const AssetDisposal({required this.type, this.on, this.reason = '', this.valueMinor = 0, this.bookValueMinor = 0});
  final DisposalType type;
  final DateTime? on;
  final String reason;
  final int valueMinor;
  final int bookValueMinor;

  static AssetDisposal? from(Object? v) {
    if (v is! Map) return null;
    final j = jsonMap(v);
    return AssetDisposal(type: DisposalType.parse(j['type']), on: jDay(j['on']), reason: jStrOr(j['reason']), valueMinor: jInt(j['valueMinor']), bookValueMinor: jInt(j['bookValueMinor']));
  }
}

/// One asset with its timeline, maintenance records and photos (`GET /inventory/assets/:id`).
class AssetDetail {
  const AssetDetail({
    required this.row,
    this.vendor,
    this.invoiceNo,
    this.notes,
    this.purchaseDate,
    this.lastVerifiedOn,
    this.depreciationMethod = 'none',
    this.usefulLifeYears = 0,
    this.accumulatedMinor = 0,
    this.monthlyMinor = 0,
    this.maintenanceEveryMonths,
    this.lastMaintenanceOn,
    this.records = const [],
    this.disposal,
    this.photos = const [],
    this.timeline = const [],
    this.locationId,
  });

  final AssetRow row;
  final String? vendor;
  final String? invoiceNo;
  final String? notes;
  final DateTime? purchaseDate;
  final DateTime? lastVerifiedOn;
  final String depreciationMethod;
  final int usefulLifeYears;
  final int accumulatedMinor;
  final int monthlyMinor;
  final int? maintenanceEveryMonths;
  final DateTime? lastMaintenanceOn;
  final List<MaintenanceRecord> records;
  final AssetDisposal? disposal;
  final List<InvPhoto> photos;
  final List<AssetEvent> timeline;
  final String? locationId;

  String get id => row.id;
  bool get disposed => row.status == AssetStatus.disposed || disposal != null;
  bool get depreciated => depreciationMethod != 'none' && usefulLifeYears > 0;

  factory AssetDetail.fromJson(Json j) {
    final dep = jsonMap(j['depreciation']);
    final m = jsonMap(j['maintenance']);
    return AssetDetail(
      row: AssetRow.fromJson(j),
      vendor: jStr(j['vendor']),
      invoiceNo: jStr(j['invoiceNo']),
      notes: jStr(j['notes']),
      purchaseDate: jDay(j['purchaseDate']),
      lastVerifiedOn: jDay(j['lastVerifiedOn']),
      depreciationMethod: jStrOr(dep['method'], 'none'),
      usefulLifeYears: jInt(dep['usefulLifeYears']),
      accumulatedMinor: jInt(dep['accumulatedMinor']),
      monthlyMinor: jInt(dep['monthlyMinor']),
      maintenanceEveryMonths: jIntN(m['everyMonths']),
      lastMaintenanceOn: jDay(m['lastDoneOn']),
      records: jsonList(m['records']).map(MaintenanceRecord.fromJson).toList(growable: false),
      disposal: AssetDisposal.from(j['disposal']),
      photos: InvPhoto.list(j['photos']),
      timeline: jsonList(j['timeline']).map(AssetEvent.fromJson).toList(growable: false),
      locationId: jStr(j['locationId']),
    );
  }
}

/// An asset assigned to me (`GET /inventory/my`).
class MyAsset {
  const MyAsset({
    required this.id,
    required this.tag,
    required this.name,
    this.categoryName = '',
    this.make,
    this.model,
    this.serialNo,
    this.status = AssetStatus.inUse,
    this.condition = AssetCondition.good,
    this.locationName,
    this.warrantyUntil,
    this.nextMaintenanceDue,
    this.openProblem = false,
  });
  final String id;
  final String tag;
  final String name;
  final String categoryName;
  final String? make;
  final String? model;
  final String? serialNo;
  final AssetStatus status;
  final AssetCondition condition;
  final String? locationName;
  final DateTime? warrantyUntil;
  final DateTime? nextMaintenanceDue;

  /// A problem report of this asset is waiting for the store: no second report is offered.
  final bool openProblem;

  factory MyAsset.fromJson(Json j) => MyAsset(
    id: jStrOr(j['id']),
    tag: jStrOr(j['tag']),
    name: jStrOr(j['name'], 'Asset'),
    categoryName: jStrOr(j['categoryName']),
    make: jStr(j['make']),
    model: jStr(j['model']),
    serialNo: jStr(j['serialNo']),
    status: AssetStatus.parse(j['status']),
    condition: AssetCondition.parse(j['condition']),
    locationName: jStr(j['locationName']),
    warrantyUntil: jDay(j['warrantyUntil']),
    nextMaintenanceDue: jDay(j['nextMaintenanceDue']),
    openProblem: jBool(j['openProblem']),
  );
}

class InvRequest {
  const InvRequest({
    required this.id,
    required this.requestNo,
    required this.kind,
    required this.status,
    this.requesterName = '',
    this.itemId,
    this.itemName,
    this.quantity,
    this.issuedQuantity,
    this.assetId,
    this.assetTag,
    this.assetName,
    this.problemKind,
    this.note = '',
    this.decisionNote,
    this.decidedByName,
    this.decidedAt,
    this.issuedAt,
    this.photos = const [],
    this.mine = false,
    this.createdAt,
  });

  final String id;
  final String requestNo;
  final RequestKind kind;
  final RequestStatus status;
  final String requesterName;
  final String? itemId;
  final String? itemName;
  final int? quantity;
  final int? issuedQuantity;
  final String? assetId;
  final String? assetTag;
  final String? assetName;
  final ProblemKind? problemKind;
  final String note;
  final String? decisionNote;
  final String? decidedByName;
  final DateTime? decidedAt;
  final DateTime? issuedAt;
  final List<InvPhoto> photos;
  final bool mine;
  final DateTime? createdAt;

  /// "2 x Whiteboard markers" or "Broken: AST-0004 Projector".
  String get headline => kind == RequestKind.item ? '${quantity ?? 1} x ${itemName ?? 'an item'}' : '${problemKind?.label ?? 'Problem'}: ${[assetTag, assetName].whereType<String>().join(' ')}';

  factory InvRequest.fromJson(Json j) => InvRequest(
    id: jStrOr(j['id']),
    requestNo: jStrOr(j['requestNo']),
    kind: RequestKind.parse(j['kind']),
    status: RequestStatus.parse(j['status']),
    requesterName: jStrOr(j['requesterName']),
    itemId: jStr(j['itemId']),
    itemName: jStr(j['itemName']),
    quantity: jIntN(j['quantity']),
    issuedQuantity: jIntN(j['issuedQuantity']),
    assetId: jStr(j['assetId']),
    assetTag: jStr(j['assetTag']),
    assetName: jStr(j['assetName']),
    problemKind: ProblemKind.parse(j['problemKind']),
    note: jStrOr(j['note']),
    decisionNote: jStr(j['decisionNote']),
    decidedByName: jStr(j['decidedByName']),
    decidedAt: jDate(j['decidedAt']),
    issuedAt: jDate(j['issuedAt']),
    photos: InvPhoto.list(j['photos']),
    mine: jBool(j['mine']),
    createdAt: jDate(j['createdAt']),
  );
}

/// `GET /inventory/my`.
class MyInventory {
  const MyInventory({this.assets = const [], this.requests = const []});
  final List<MyAsset> assets;
  final List<InvRequest> requests;

  factory MyInventory.fromJson(Json j) =>
      MyInventory(assets: jsonList(j['assets']).map(MyAsset.fromJson).toList(growable: false), requests: jsonList(j['requests']).map(InvRequest.fromJson).toList(growable: false));
}

class StockItem {
  const StockItem({
    required this.id,
    required this.name,
    this.sku,
    this.unit = 'pcs',
    this.categoryName,
    this.locationName,
    this.quantity = 0,
    this.reorderLevel = 0,
    this.reorderQuantity = 0,
    this.unitCostMinor = 0,
    this.valueMinor = 0,
    this.lowStock = false,
    this.isActive = true,
    this.notes,
  });
  final String id;
  final String name;
  final String? sku;
  final String unit;
  final String? categoryName;
  final String? locationName;
  final int quantity;
  final int reorderLevel;
  final int reorderQuantity;
  final int unitCostMinor;
  final int valueMinor;
  final bool lowStock;
  final bool isActive;
  final String? notes;

  factory StockItem.fromJson(Json j) => StockItem(
    id: jStrOr(j['id']),
    name: jStrOr(j['name'], 'Item'),
    sku: jStr(j['sku']),
    unit: jStrOr(j['unit'], 'pcs'),
    categoryName: jStr(j['categoryName']),
    locationName: jStr(j['locationName']),
    quantity: jInt(j['quantity']),
    reorderLevel: jInt(j['reorderLevel']),
    reorderQuantity: jInt(j['reorderQuantity']),
    unitCostMinor: jInt(j['unitCostMinor']),
    valueMinor: jInt(j['valueMinor']),
    lowStock: jBool(j['lowStock']),
    isActive: jBool(j['isActive'], true),
    notes: jStr(j['notes']),
  );
}

class StockMovement {
  const StockMovement({required this.id, required this.kind, required this.quantity, required this.balanceAfter, this.at, this.partyName, this.reason, this.reference, this.actorName});
  final String id;
  final StockMovementKind kind;

  /// Signed: + receive / return, - issue / write-off, either for an adjustment.
  final int quantity;
  final int balanceAfter;
  final DateTime? at;
  final String? partyName;
  final String? reason;
  final String? reference;
  final String? actorName;

  factory StockMovement.fromJson(Json j) => StockMovement(
    id: jStrOr(j['id']),
    kind: StockMovementKind.parse(j['kind']),
    quantity: jInt(j['quantity']),
    balanceAfter: jInt(j['balanceAfter']),
    at: jDate(j['at']),
    partyName: jStr(j['partyName']),
    reason: jStr(j['reason']),
    reference: jStr(j['reference']),
    actorName: jStr(j['actorName']),
  );
}

/// What `POST /inventory/items/:id/movements` answers: the item as it is now and the movement just written.
class StockMoveResult {
  const StockMoveResult({required this.item, required this.movement});
  final StockItem item;
  final StockMovement movement;

  factory StockMoveResult.fromJson(Json j) => StockMoveResult(item: StockItem.fromJson(jsonMap(j['item'])), movement: StockMovement.fromJson(jsonMap(j['movement'])));
}

/// A catalogue entry a requester can ask for (no quantities or costs).
class CatalogueItem {
  const CatalogueItem({required this.id, required this.name, this.unit = 'pcs', this.categoryName, this.inStock = true});
  final String id;
  final String name;
  final String unit;
  final String? categoryName;
  final bool inStock;

  factory CatalogueItem.fromJson(Json j) =>
      CatalogueItem(id: jStrOr(j['id']), name: jStrOr(j['name']), unit: jStrOr(j['unit'], 'pcs'), categoryName: jStr(j['categoryName']), inStock: jBool(j['inStock'], true));
}

class AssetLookup {
  const AssetLookup({required this.id, required this.tag, required this.name, this.locationName});
  final String id;
  final String tag;
  final String name;
  final String? locationName;

  factory AssetLookup.fromJson(Json j) => AssetLookup(id: jStrOr(j['id']), tag: jStrOr(j['tag']), name: jStrOr(j['name']), locationName: jStr(j['locationName']));
}

class InvCategory {
  const InvCategory({required this.id, required this.name, this.kind = 'asset'});
  final String id;
  final String name;
  final String kind;
  factory InvCategory.fromJson(Json j) => InvCategory(id: jStrOr(j['id']), name: jStrOr(j['name']), kind: jStrOr(j['kind'], 'asset'));
}

class InvLocation {
  const InvLocation({required this.id, required this.name, this.kind = 'room', this.assetCount = 0, this.itemCount = 0});
  final String id;
  final String name;
  final String kind;
  final int assetCount;
  final int itemCount;
  factory InvLocation.fromJson(Json j) =>
      InvLocation(id: jStrOr(j['id']), name: jStrOr(j['name']), kind: jStrOr(j['kind'], 'room'), assetCount: jInt(j['assetCount']), itemCount: jInt(j['itemCount']));
}

/// `GET /inventory/overview`.
class InventoryOverview {
  const InventoryOverview({
    this.assetCount = 0,
    this.totalCostMinor = 0,
    this.totalBookValueMinor = 0,
    this.inUse = 0,
    this.inStore = 0,
    this.underRepair = 0,
    this.lost = 0,
    this.items = 0,
    this.stockValueMinor = 0,
    this.lowStock = 0,
    this.maintenanceDue = 0,
    this.maintenanceOverdue = 0,
    this.warrantyEnding = 0,
    this.pendingRequests = 0,
    this.problems = 0,
    this.openStocktakes = 0,
  });

  final int assetCount;
  final int totalCostMinor;
  final int totalBookValueMinor;
  final int inUse;
  final int inStore;
  final int underRepair;
  final int lost;
  final int items;
  final int stockValueMinor;
  final int lowStock;
  final int maintenanceDue;
  final int maintenanceOverdue;
  final int warrantyEnding;
  final int pendingRequests;
  final int problems;
  final int openStocktakes;

  /// Things that want a manager's attention.
  int get attention => pendingRequests + lowStock + maintenanceOverdue;

  factory InventoryOverview.fromJson(Json j) {
    final a = jsonMap(j['assets']);
    final by = jsonMap(a['byStatus']);
    final s = jsonMap(j['stock']);
    final at = jsonMap(j['attention']);
    final r = jsonMap(j['requests']);
    return InventoryOverview(
      assetCount: jInt(a['count']),
      totalCostMinor: jInt(a['totalCostMinor']),
      totalBookValueMinor: jInt(a['totalBookValueMinor']),
      inUse: jInt(by['in_use']),
      inStore: jInt(by['in_store']),
      underRepair: jInt(by['under_repair']),
      lost: jInt(by['lost']),
      items: jInt(s['items']),
      stockValueMinor: jInt(s['valueMinor']),
      lowStock: jInt(s['lowStock']),
      maintenanceDue: jInt(at['maintenanceDue']),
      maintenanceOverdue: jInt(at['maintenanceOverdue']),
      warrantyEnding: jInt(at['warrantyEnding']),
      pendingRequests: jInt(r['pending']),
      problems: jInt(r['problems']),
      openStocktakes: jInt(j['openStocktakes']),
    );
  }
}

class StocktakeSummary {
  const StocktakeSummary({
    required this.id,
    required this.no,
    required this.locationName,
    this.title,
    this.status = StocktakeStatus.open,
    this.assetLines = 0,
    this.itemLines = 0,
    this.doneLines = 0,
    this.found = 0,
    this.missing = 0,
    this.damaged = 0,
    this.itemDifferences = 0,
    this.startedAt,
  });
  final String id;
  final String no;
  final String locationName;
  final String? title;
  final StocktakeStatus status;
  final int assetLines;
  final int itemLines;
  final int doneLines;
  final int found;
  final int missing;
  final int damaged;
  final int itemDifferences;
  final DateTime? startedAt;

  int get totalLines => assetLines + itemLines;
  double get progress => totalLines == 0 ? 1 : (doneLines / totalLines).clamp(0, 1).toDouble();

  factory StocktakeSummary.fromJson(Json j) => StocktakeSummary(
    id: jStrOr(j['id']),
    no: jStrOr(j['stocktakeNo']),
    locationName: jStrOr(j['locationName']),
    title: jStr(j['title']),
    status: StocktakeStatus.parse(j['status']),
    assetLines: jInt(j['assetLines']),
    itemLines: jInt(j['itemLines']),
    doneLines: jInt(j['doneLines']),
    found: jInt(j['found']),
    missing: jInt(j['missing']),
    damaged: jInt(j['damaged']),
    itemDifferences: jInt(j['itemDifferences']),
    startedAt: jDate(j['startedAt']),
  );
}

class StocktakeLine {
  const StocktakeLine({required this.id, required this.isAsset, required this.name, this.code, this.expectedQuantity = 0, this.countedQuantity, this.result, this.note});
  final String id;
  final bool isAsset;
  final String name;
  final String? code;
  final int expectedQuantity;
  final int? countedQuantity;
  final StocktakeResult? result;
  final String? note;

  /// Ticked (assets) or counted (items).
  bool get done => isAsset ? result != null : countedQuantity != null;
  int? get difference => !isAsset && countedQuantity != null ? countedQuantity! - expectedQuantity : null;

  StocktakeLine copyWith({StocktakeResult? result, bool clearResult = false, int? countedQuantity, bool clearCount = false}) => StocktakeLine(
    id: id,
    isAsset: isAsset,
    name: name,
    code: code,
    expectedQuantity: expectedQuantity,
    countedQuantity: clearCount ? null : (countedQuantity ?? this.countedQuantity),
    result: clearResult ? null : (result ?? this.result),
    note: note,
  );

  factory StocktakeLine.fromJson(Json j) => StocktakeLine(
    id: jStrOr(j['id']),
    isAsset: j['lineKind'] != 'item',
    name: jStrOr(j['name']),
    code: jStr(j['code']),
    expectedQuantity: jInt(j['expectedQuantity']),
    countedQuantity: jIntN(j['countedQuantity']),
    result: StocktakeResult.parse(j['result']),
    note: jStr(j['note']),
  );
}

class StocktakeDetail {
  const StocktakeDetail({required this.summary, this.lines = const []});
  final StocktakeSummary summary;
  final List<StocktakeLine> lines;

  factory StocktakeDetail.fromJson(Json j) => StocktakeDetail(summary: StocktakeSummary.fromJson(j), lines: jsonList(j['lines']).map(StocktakeLine.fromJson).toList(growable: false));
}

/// What closing a stocktake wrote.
class StocktakeClose {
  const StocktakeClose({required this.summary, this.missing = const [], this.damaged = const [], this.adjustments = const [], this.untouched = 0});
  final StocktakeSummary summary;
  final List<({String tag, String name, String? custodianName})> missing;
  final List<({String tag, String name})> damaged;
  final List<({String name, int expected, int counted, int difference})> adjustments;
  final int untouched;

  factory StocktakeClose.fromJson(Json j) => StocktakeClose(
    summary: StocktakeSummary.fromJson(jsonMap(j['stocktake'])),
    missing: [for (final m in jsonList(j['missing'])) (tag: jStrOr(m['tag']), name: jStrOr(m['name']), custodianName: jStr(m['custodianName']))],
    damaged: [for (final m in jsonList(j['damaged'])) (tag: jStrOr(m['tag']), name: jStrOr(m['name']))],
    adjustments: [for (final a in jsonList(j['adjustments'])) (name: jStrOr(a['name']), expected: jInt(a['expected']), counted: jInt(a['counted']), difference: jInt(a['difference']))],
    untouched: jInt(j['untouched']),
  );
}
