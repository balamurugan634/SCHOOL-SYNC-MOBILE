import '../../data/models/me.dart';
import 'inventory_models.dart';

/// What the signed-in person may do in Inventory (UI gating only: the API enforces every call).
///
/// Every staff role holds `inventory:request` at `own` (my assets, my requests, raise a request or report a problem). The register, the
/// stock, the request queue and the stocktakes are for people holding `inventory:view` at SCHOOL scope (administrator, principal, accountant,
/// librarian, transport manager ...); `edit` changes things and moves stock, `create` adds and starts stocktakes, `approve` decides requests
/// and disposes assets. Students and parents hold none of these.
class InventoryAccess {
  const InventoryAccess({this.canRequest = false, this.canView = false, this.canCreate = false, this.canEdit = false, this.canApprove = false});

  final bool canRequest;
  final bool canView;
  final bool canCreate;
  final bool canEdit;
  final bool canApprove;

  static const none = InventoryAccess();

  /// Anything at all in Inventory.
  bool get any => canRequest || canView;

  /// The register, stock, overview and stocktakes.
  bool get isManager => canView;

  /// Quick stock moves (Issue, Receive, Count) and the asset actions.
  bool get canMove => canView && canEdit;

  static InventoryAccess of(Me? me) {
    if (me == null) return none;
    bool school(String key) => me.scopeOf(key) == PermissionScope.school;
    return InventoryAccess(
      canRequest: me.can('inventory:request'),
      canView: school('inventory:view'),
      canCreate: school('inventory:create'),
      canEdit: school('inventory:edit'),
      canApprove: school('inventory:approve'),
    );
  }
}

/// The asset actions offered on the detail screen, from the person's permissions and what the server says about the asset.
class AssetActionFlags {
  const AssetActionFlags({
    this.assign = false,
    this.giveBack = false,
    this.move = false,
    this.condition = false,
    this.maintenance = false,
    this.markFound = false,
    this.dispose = false,
    this.reportProblem = false,
  });

  final bool assign;
  final bool giveBack;
  final bool move;
  final bool condition;
  final bool maintenance;
  final bool markFound;
  final bool dispose;
  final bool reportProblem;

  bool get any => assign || giveBack || move || condition || maintenance || markFound || dispose;

  static AssetActionFlags of(AssetDetail a, InventoryAccess access) {
    if (a.disposed) return const AssetActionFlags();
    final lost = a.row.status == AssetStatus.lost;
    final edit = access.canView && access.canEdit;
    return AssetActionFlags(
      assign: edit && !lost && a.row.commonUse,
      giveBack: edit && !a.row.commonUse,
      move: edit && !lost,
      condition: edit && !lost,
      maintenance: edit && !lost,
      markFound: edit && lost,
      dispose: access.canView && access.canApprove,
      reportProblem: access.canRequest,
    );
  }
}

/// The decisions a manager may make on a request. Mirrors the server: a pending request can be approved or rejected; an item request can
/// also be issued while pending or approved (and rejected after approval); a problem report is approved, never issued.
class RequestActionFlags {
  const RequestActionFlags({this.approve = false, this.issue = false, this.reject = false, this.cancel = false});

  final bool approve;
  final bool issue;
  final bool reject;
  final bool cancel;

  bool get any => approve || issue || reject || cancel;

  static RequestActionFlags of(InvRequest r, InventoryAccess access) {
    final pending = r.status == RequestStatus.pending;
    final approvedItem = r.status == RequestStatus.approved && r.kind == RequestKind.item;
    final decide = access.canApprove;
    return RequestActionFlags(
      approve: decide && pending,
      issue: decide && r.kind == RequestKind.item && (pending || approvedItem),
      reject: decide && (pending || approvedItem),
      cancel: r.mine && pending,
    );
  }
}

enum StockAction {
  issue('Issue', 'issue'),
  receive('Receive', 'receive'),
  count('Count', 'adjust');

  const StockAction(this.label, this.kind);
  final String label;

  /// The `kind` the API takes.
  final String kind;
}

/// Who an issue goes to.
enum PartyType {
  staff('staff', 'A staff member'),
  department('department', 'A department'),
  classroom('class', 'A class');

  const PartyType(this.code, this.label);
  final String code;
  final String label;
}

class StockParty {
  const StockParty.staff(String id, this.name) : type = PartyType.staff, refId = id;
  const StockParty.section(String id, this.name) : type = PartyType.classroom, refId = id;
  const StockParty.department(this.name) : type = PartyType.department, refId = null;

  final PartyType type;
  final String? refId;
  final String name;

  Map<String, Object?> toJson() => switch (type) {
    PartyType.staff => {'type': 'staff', 'staffId': refId},
    PartyType.classroom => {'type': 'class', 'sectionId': refId},
    PartyType.department => {'type': 'department', 'name': name.trim()},
  };
}

/// What the person typed into a stock action sheet.
class StockEntry {
  const StockEntry({required this.action, this.quantity, this.counted, this.party, this.reason = '', this.reference = '', this.unitCostMinor});
  final StockAction action;

  /// Issue and receive: how many.
  final int? quantity;

  /// Count: the quantity on the shelf.
  final int? counted;
  final StockParty? party;
  final String reason;
  final String reference;

  /// Receive: what one unit cost this time, minor units.
  final int? unitCostMinor;
}

/// Checks a stock action before it is sent. Returns the first problem in plain words, or null. [allowNegative] is the school's
/// `allowNegativeStock` setting; the server decides in the end (409 `INSUFFICIENT_STOCK`).
String? validateStockEntry(StockItem item, StockEntry e, {bool allowNegative = false}) {
  switch (e.action) {
    case StockAction.issue:
      final q = e.quantity;
      if (q == null || q < 1) return 'Enter how many to issue.';
      if (!allowNegative && q > item.quantity) return 'Only ${item.quantity} ${item.unit} in stock.';
      if (e.party == null) return 'Say who it is issued to.';
      if (e.party!.type == PartyType.department && e.party!.name.trim().isEmpty) return 'Type the department.';
      return null;
    case StockAction.receive:
      final q = e.quantity;
      if (q == null || q < 1) return 'Enter how many were received.';
      return null;
    case StockAction.count:
      if (e.counted == null || e.counted! < 0) return 'Enter the quantity you counted.';
      if (e.counted == item.quantity) return 'That is what the system already has. Nothing to correct.';
      if (e.reason.trim().length < 3) return 'Say why the count differs.';
      return null;
  }
}

/// The `POST /inventory/items/:id/movements` body for [e]. Call [validateStockEntry] first.
Map<String, Object?> stockMovementBody(StockEntry e) => switch (e.action) {
  StockAction.issue => {
    'kind': 'issue',
    'quantity': e.quantity,
    'party': e.party!.toJson(),
    if (e.reference.trim().isNotEmpty) 'reference': e.reference.trim(),
    if (e.reason.trim().isNotEmpty) 'reason': e.reason.trim(),
  },
  StockAction.receive => {'kind': 'receive', 'quantity': e.quantity, 'unitCostMinor': ?e.unitCostMinor, if (e.reference.trim().isNotEmpty) 'reference': e.reference.trim()},
  StockAction.count => {'kind': 'adjust', 'countedQuantity': e.counted, 'reason': e.reason.trim()},
};

/// The stock after [e] would be applied (what the sheet previews).
int stockAfter(StockItem item, StockEntry e) => switch (e.action) {
  StockAction.issue => item.quantity - (e.quantity ?? 0),
  StockAction.receive => item.quantity + (e.quantity ?? 0),
  StockAction.count => e.counted ?? item.quantity,
};

/// Parses a quantity typed by a person: whole numbers only.
int? parseQuantity(String s) {
  final t = s.trim();
  if (t.isEmpty || !RegExp(r'^\d{1,8}$').hasMatch(t)) return null;
  return int.parse(t);
}

/// Parses a price typed in rupees ("12", "12.5", "1,250.75") into minor units (paise). Null when it is not a price.
int? parseMoneyMinor(String s) {
  final t = s.trim().replaceAll(',', '');
  if (t.isEmpty || !RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(t)) return null;
  final parts = t.split('.');
  final frac = parts.length == 2 ? parts[1].padRight(2, '0') : '00';
  return int.parse(parts[0]) * 100 + int.parse(frac);
}

/// The next step of a stocktake checklist.
class StocktakeProgress {
  const StocktakeProgress({required this.done, required this.total, required this.found, required this.missing, required this.damaged, required this.differences});
  final int done;
  final int total;
  final int found;
  final int missing;
  final int damaged;
  final int differences;

  int get left => total - done;
  bool get complete => total > 0 && done == total;
  double get fraction => total == 0 ? 1 : done / total;

  /// Counts the local lines, so a tick shows at once while the answer travels.
  static StocktakeProgress of(List<StocktakeLine> lines) {
    var done = 0, found = 0, missing = 0, damaged = 0, diff = 0;
    for (final l in lines) {
      if (!l.done) continue;
      done++;
      switch (l.result) {
        case StocktakeResult.found:
          found++;
        case StocktakeResult.missing:
          missing++;
        case StocktakeResult.damaged:
          damaged++;
        case null:
          if ((l.difference ?? 0) != 0) diff++;
      }
    }
    return StocktakeProgress(done: done, total: lines.length, found: found, missing: missing, damaged: damaged, differences: diff);
  }
}

/// Lines to show: assets first, then items; unticked ones before ticked ones when [pendingFirst].
List<StocktakeLine> orderLines(List<StocktakeLine> lines, {bool pendingFirst = true}) {
  final out = [...lines];
  out.sort((a, b) {
    if (a.isAsset != b.isAsset) return a.isAsset ? -1 : 1;
    if (pendingFirst && a.done != b.done) return a.done ? 1 : -1;
    return (a.code ?? a.name).toLowerCase().compareTo((b.code ?? b.name).toLowerCase());
  });
  return out;
}

/// Cleans text typed or scanned for an asset tag: trims, upper-cases, and takes the tag out of a QR payload that is "AST-0001" or a link
/// ending in it. Null when nothing usable is left.
String? normaliseTag(String? raw) {
  if (raw == null) return null;
  var t = raw.trim();
  if (t.isEmpty) return null;
  final m = RegExp(r'([A-Za-z]{2,6}-\d{1,8})\s*$').firstMatch(t);
  if (m != null && t.contains('/')) t = m.group(1)!;
  t = t.toUpperCase();
  return t.length < 2 ? null : t;
}

/// What a request needs to be sent: null when it is fine, else the first problem.
String? validateRequestDraft({required RequestKind kind, String? itemId, String itemText = '', int? quantity, String? assetId, ProblemKind? problem, required String note}) {
  if (kind == RequestKind.item) {
    if ((itemId == null || itemId.isEmpty) && itemText.trim().isEmpty) return 'Pick an item or type what you need.';
    if (quantity == null || quantity < 1) return 'Say how many you need.';
  } else {
    if (assetId == null || assetId.isEmpty) return 'Pick the asset that has a problem.';
    if (problem == null) return 'Say what is wrong: broken, lost, needs repair or something else.';
  }
  if (note.trim().length < 3) return 'Add a short note so the store understands.';
  return null;
}

/// Days from [today] to [due] (negative = overdue); null without a date.
int? daysUntil(DateTime? due, DateTime today) => due == null ? null : DateTime(due.year, due.month, due.day).difference(DateTime(today.year, today.month, today.day)).inDays;
