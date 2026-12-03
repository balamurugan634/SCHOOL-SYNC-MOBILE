import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/features/inventory/inventory_logic.dart';
import 'package:schoolsync/features/inventory/inventory_models.dart';
import 'package:schoolsync/features/inventory/inventory_repository.dart';

import 'support/fake_api.dart';
import 'support/inv_act_fixtures.dart';

InventoryRepository _repo(FakeApi api) => InventoryRepository(clientFor(api));

void main() {
  group('who may do what', () {
    test('every staff role can request; only school-scope view opens the register', () {
      final teacher = InventoryAccess.of(invMe('teacher'));
      expect(teacher.canRequest, isTrue);
      expect(teacher.isManager, isFalse);
      expect(teacher.canMove, isFalse);

      final accountant = InventoryAccess.of(invMe('accountant'));
      expect(accountant.canView, isTrue);
      expect(accountant.canMove, isFalse, reason: 'view only: no stock moves');
      expect(accountant.canApprove, isFalse);

      final store = InventoryAccess.of(invMe('store'));
      expect(store.canMove, isTrue);
      expect(store.canApprove, isTrue);
      expect(store.canCreate, isTrue);
    });

    test('students, parents and nobody get nothing', () {
      expect(InventoryAccess.of(invMe('student')).any, isFalse);
      expect(InventoryAccess.of(invMe('parent')).any, isFalse);
      expect(InventoryAccess.of(null).any, isFalse);
    });

    test('view at own scope does not open the register', () {
      // the same key at the wrong scope never counts as a manager
      final me = invMe('teacher');
      expect(InventoryAccess.of(me).canView, isFalse);
    });
  });

  group('asset actions follow permissions and state', () {
    final store = InventoryAccess.of(invMe('store'));
    final viewer = InventoryAccess.of(invMe('accountant'));

    test('an assigned asset can be taken back and moved, not assigned again', () {
      final f = AssetActionFlags.of(AssetDetail.fromJson(assetDetailJson()), store);
      expect(f.giveBack, isTrue);
      expect(f.assign, isFalse);
      expect(f.move && f.condition && f.maintenance && f.dispose, isTrue);
    });

    test('a common-use asset can be assigned, not taken back', () {
      final f = AssetActionFlags.of(AssetDetail.fromJson(assetDetailJson(custodian: null)), store);
      expect(f.assign, isTrue);
      expect(f.giveBack, isFalse);
    });

    test('a lost asset can only be marked found', () {
      final f = AssetActionFlags.of(AssetDetail.fromJson(assetDetailJson(status: 'lost')), store);
      expect(f.markFound, isTrue);
      expect(f.assign || f.move || f.maintenance || f.condition, isFalse);
    });

    test('a disposed asset has no actions at all', () {
      final d = AssetDetail.fromJson(assetDetailJson(status: 'disposed', disposal: {'on': '2026-11-01', 'type': 'scrapped', 'reason': 'Beyond repair', 'valueMinor': 0, 'bookValueMinor': 100}));
      expect(d.disposed, isTrue);
      expect(AssetActionFlags.of(d, store).any, isFalse);
    });

    test('view without edit gets no buttons; dispose needs approve', () {
      final d = AssetDetail.fromJson(assetDetailJson());
      expect(AssetActionFlags.of(d, viewer).any, isFalse);
      expect(AssetActionFlags.of(d, viewer).reportProblem, isTrue);
    });
  });

  group('request decisions', () {
    final store = InventoryAccess.of(invMe('store'));
    final teacher = InventoryAccess.of(invMe('teacher'));

    test('a pending item request can be approved, issued or rejected', () {
      final f = RequestActionFlags.of(InvRequest.fromJson(requestJson()), store);
      expect([f.approve, f.issue, f.reject, f.cancel], [true, true, true, false]);
    });

    test('a problem report is approved or rejected, never issued', () {
      final f = RequestActionFlags.of(InvRequest.fromJson(requestJson(kind: 'problem')), store);
      expect([f.approve, f.issue, f.reject], [true, false, true]);
    });

    test('an approved item request can still be issued or rejected, not approved again', () {
      final f = RequestActionFlags.of(InvRequest.fromJson(requestJson(status: 'approved')), store);
      expect([f.approve, f.issue, f.reject], [false, true, true]);
    });

    test('decided requests have no actions; the requester may withdraw only a pending one', () {
      expect(RequestActionFlags.of(InvRequest.fromJson(requestJson(status: 'issued')), store).any, isFalse);
      expect(RequestActionFlags.of(InvRequest.fromJson(requestJson(status: 'rejected')), store).any, isFalse);
      expect(RequestActionFlags.of(InvRequest.fromJson(requestJson(mine: true)), teacher).cancel, isTrue);
      expect(RequestActionFlags.of(InvRequest.fromJson(requestJson(mine: true, status: 'approved')), teacher).cancel, isFalse);
      expect(RequestActionFlags.of(InvRequest.fromJson(requestJson(mine: true)), teacher).approve, isFalse, reason: 'staff cannot decide');
    });
  });

  group('stock quantity actions', () {
    final item = StockItem.fromJson(stockItemJson());
    const staff = StockParty.staff('s1', 'Ravi Kumar');

    test('issue: needs a quantity, a person, and enough stock', () {
      expect(validateStockEntry(item, const StockEntry(action: StockAction.issue, party: staff)), contains('how many'));
      expect(validateStockEntry(item, const StockEntry(action: StockAction.issue, quantity: 2)), contains('who'));
      expect(validateStockEntry(item, const StockEntry(action: StockAction.issue, quantity: 13, party: staff)), 'Only 12 pcs in stock.');
      expect(
        validateStockEntry(item, const StockEntry(action: StockAction.issue, quantity: 12, party: staff)),
        isNull,
        reason: 'the last one may go',
      );
      expect(validateStockEntry(item, const StockEntry(action: StockAction.issue, quantity: 13, party: staff), allowNegative: true), isNull);
      expect(validateStockEntry(item, const StockEntry(action: StockAction.issue, quantity: 1, party: StockParty.department(' ')), allowNegative: false), contains('department'));
    });

    test('receive needs a positive quantity', () {
      expect(validateStockEntry(item, const StockEntry(action: StockAction.receive, quantity: 0)), isNotNull);
      expect(validateStockEntry(item, const StockEntry(action: StockAction.receive, quantity: 30)), isNull);
    });

    test('count: needs the number, a difference, and a reason', () {
      expect(validateStockEntry(item, const StockEntry(action: StockAction.count)), contains('counted'));
      expect(validateStockEntry(item, const StockEntry(action: StockAction.count, counted: 12, reason: 'ok')), contains('Nothing to correct'));
      expect(validateStockEntry(item, const StockEntry(action: StockAction.count, counted: 9)), contains('why'));
      expect(validateStockEntry(item, const StockEntry(action: StockAction.count, counted: 9, reason: 'Broken box')), isNull);
      expect(
        validateStockEntry(item, const StockEntry(action: StockAction.count, counted: 0, reason: 'All used')),
        isNull,
        reason: 'counting zero is a real count',
      );
    });

    test('the request bodies are exactly what the API takes', () {
      expect(stockMovementBody(const StockEntry(action: StockAction.issue, quantity: 3, party: staff, reference: ' REQ-1 ')), {
        'kind': 'issue',
        'quantity': 3,
        'party': {'type': 'staff', 'staffId': 's1'},
        'reference': 'REQ-1',
      });
      expect(stockMovementBody(const StockEntry(action: StockAction.issue, quantity: 1, party: StockParty.section('sec1', 'Grade 6 A'))), {
        'kind': 'issue',
        'quantity': 1,
        'party': {'type': 'class', 'sectionId': 'sec1'},
      });
      expect(stockMovementBody(const StockEntry(action: StockAction.issue, quantity: 1, party: StockParty.department(' Office '))), {
        'kind': 'issue',
        'quantity': 1,
        'party': {'type': 'department', 'name': 'Office'},
      });
      expect(stockMovementBody(const StockEntry(action: StockAction.receive, quantity: 40, unitCostMinor: 2600)), {'kind': 'receive', 'quantity': 40, 'unitCostMinor': 2600});
      expect(stockMovementBody(const StockEntry(action: StockAction.count, counted: 9, reason: ' Broken box ')), {'kind': 'adjust', 'countedQuantity': 9, 'reason': 'Broken box'});
    });

    test('the preview shows the stock after the move', () {
      expect(stockAfter(item, const StockEntry(action: StockAction.issue, quantity: 5)), 7);
      expect(stockAfter(item, const StockEntry(action: StockAction.receive, quantity: 5)), 17);
      expect(stockAfter(item, const StockEntry(action: StockAction.count, counted: 3)), 3);
    });

    test('numbers typed by people', () {
      expect(parseQuantity(' 12 '), 12);
      expect(parseQuantity('1.5'), isNull);
      expect(parseQuantity('-3'), isNull);
      expect(parseQuantity(''), isNull);
      expect(parseMoneyMinor('12'), 1200);
      expect(parseMoneyMinor('12.5'), 1250);
      expect(parseMoneyMinor('1,250.75'), 125075);
      expect(parseMoneyMinor('12.555'), isNull);
      expect(parseMoneyMinor('abc'), isNull);
    });
  });

  group('requests and tags', () {
    test('an item request needs an item or text, a quantity and a note', () {
      expect(validateRequestDraft(kind: RequestKind.item, quantity: 2, note: 'for lab'), contains('Pick an item'));
      expect(validateRequestDraft(kind: RequestKind.item, itemText: 'Chalk', note: 'for lab'), contains('how many'));
      expect(validateRequestDraft(kind: RequestKind.item, itemText: 'Chalk', quantity: 2, note: 'x'), contains('note'));
      expect(validateRequestDraft(kind: RequestKind.item, itemId: 'i1', quantity: 2, note: 'for lab'), isNull);
    });

    test('a problem report needs the asset and what is wrong', () {
      expect(validateRequestDraft(kind: RequestKind.problem, problem: ProblemKind.broken, note: 'screen cracked'), contains('asset'));
      expect(validateRequestDraft(kind: RequestKind.problem, assetId: 'a1', note: 'screen cracked'), contains('wrong'));
      expect(validateRequestDraft(kind: RequestKind.problem, assetId: 'a1', problem: ProblemKind.broken, note: 'screen cracked'), isNull);
    });

    test('a tag is cleaned from typed text or a QR payload', () {
      expect(normaliseTag(' ast-0007 '), 'AST-0007');
      expect(normaliseTag('https://school.example/assets/AST-0042'), 'AST-0042');
      expect(normaliseTag(''), isNull);
      expect(normaliseTag(null), isNull);
    });

    test('due dates', () {
      final today = DateTime(2026, 11, 23);
      expect(daysUntil(DateTime(2026, 11, 25), today), 2);
      expect(daysUntil(DateTime(2026, 11, 20), today), -3);
      expect(daysUntil(null, today), isNull);
    });
  });

  group('stocktake checklist', () {
    final d = StocktakeDetail.fromJson(stocktakeDetailJson());

    test('progress counts ticked assets and counted items', () {
      final lines = [d.lines[0].copyWith(result: StocktakeResult.found), d.lines[1].copyWith(result: StocktakeResult.missing), d.lines[2].copyWith(countedQuantity: 9)];
      final p = StocktakeProgress.of(lines);
      expect([p.done, p.total, p.found, p.missing, p.damaged, p.differences], [3, 3, 1, 1, 0, 1]);
      expect(p.complete, isTrue);
      expect(StocktakeProgress.of(d.lines).left, 3);
    });

    test('unticked lines come first, assets before items, and clearing a tick works', () {
      final ticked = [d.lines[0].copyWith(result: StocktakeResult.found), d.lines[1], d.lines[2]];
      final order = orderLines(ticked).map((l) => l.id).toList();
      expect(order, ['L2', 'L1', 'L3']);
      expect(ticked[0].copyWith(clearResult: true).done, isFalse);
    });
  });

  group('repository', () {
    test('my assets and requests', () async {
      final api = inventoryApi();
      final mine = await _repo(api).mine();
      expect(mine.assets.map((a) => a.tag), ['AST-0001', 'AST-0002']);
      expect(mine.assets[1].openProblem, isTrue);
      expect(mine.requests.single.headline, '5 x Whiteboard markers');
    });

    test('the asset register sends its filters and pages by cursor', () async {
      final api = inventoryApi();
      final page = await _repo(api).assets((q: ' AST ', status: AssetStatus.underRepair, categoryId: 'c1', locationId: null, custody: 'none', maintenance: 'due', warranty: null), cursor: 'abc');
      expect(page.items, hasLength(2));
      final r = api.find('GET', '/inventory/assets')!;
      expect(r.query, {'q': 'AST', 'status': 'under_repair', 'categoryId': 'c1', 'custody': 'none', 'maintenance': 'due', 'cursor': 'abc', 'limit': 30});
    });

    test('an asset keeps its timeline, maintenance and depreciation', () async {
      final a = await _repo(inventoryApi()).asset('a1');
      expect(a.row.tag, 'AST-0001');
      expect(a.timeline.map((e) => e.kind), ['assigned', 'created']);
      expect(a.records.single.costMinor, 120000);
      expect(a.depreciated, isTrue);
      expect(a.row.bookValueMinor, 3000000);
      expect(a.photos.single.fileId, 'f1');
    });

    test('a stock move posts the body and answers the item and the movement', () async {
      final api = inventoryApi();
      api.on('POST /inventory/items/i1/movements', {
        'item': stockItemJson(quantity: 9),
        'movement': {
          'id': 'mv1',
          'at': '2026-11-23T10:00:00.000Z',
          'kind': 'issue',
          'quantity': -3,
          'balanceAfter': 9,
          'unitCostMinor': null,
          'partyType': 'staff',
          'partyName': 'Ravi Kumar',
          'reason': null,
          'reference': null,
          'actorName': 'Store',
          'requestId': null,
        },
      });
      final res = await _repo(api).moveStock('i1', stockMovementBody(const StockEntry(action: StockAction.issue, quantity: 3, party: StockParty.staff('s1', 'Ravi Kumar'))));
      expect(res.item.quantity, 9);
      expect(res.item.lowStock, isTrue, reason: '9 is at or below the reorder level 10');
      expect(res.movement.quantity, -3);
      expect(res.movement.kind, StockMovementKind.issue);
      expect((api.find('POST', '/inventory/items/i1/movements')!.body as Map)['quantity'], 3);
    });

    test('a refused issue is an INSUFFICIENT_STOCK error', () async {
      final api = inventoryApi();
      api.on('POST /inventory/items/i1/movements', {'title': 'Not enough stock', 'code': 'INSUFFICIENT_STOCK', 'status': 409}, status: 409);
      expect(() => _repo(api).moveStock('i1', {'kind': 'issue', 'quantity': 99}), throwsA(isA<AppException>().having((e) => e.code, 'code', 'INSUFFICIENT_STOCK')));
    });

    test('raising requests', () async {
      final api = inventoryApi();
      api.on('POST /inventory/requests', requestJson(mine: true), status: 201);
      await _repo(api).createItemRequest(itemId: null, itemText: ' Chalk ', quantity: 2, note: ' for lab ', photoFileIds: ['f1']);
      expect(api.find('POST', '/inventory/requests')!.body, {
        'kind': 'item',
        'itemId': null,
        'itemText': 'Chalk',
        'quantity': 2,
        'note': 'for lab',
        'photoFileIds': ['f1'],
      });
      await _repo(api).createProblemReport(assetId: 'a1', problem: ProblemKind.needsRepair, note: 'flickers');
      expect(api.find('POST', '/inventory/requests')!.body, {'kind': 'problem', 'assetId': 'a1', 'problemKind': 'needs_repair', 'note': 'flickers', 'photoFileIds': <String>[]});
    });

    test('decisions hit the right routes', () async {
      final api = inventoryApi();
      for (final a in ['approve', 'issue', 'reject', 'cancel']) {
        api.on('POST /inventory/requests/r1/$a', requestJson(status: a == 'approve' ? 'approved' : 'issued'));
      }
      final repo = _repo(api);
      expect((await repo.approveRequest('r1')).status, RequestStatus.approved);
      await repo.issueRequest('r1', itemId: 'i1', quantity: 3);
      expect(api.find('POST', '/inventory/requests/r1/issue')!.body, {'itemId': 'i1', 'quantity': 3});
      await repo.rejectRequest('r1', ' Out of budget ');
      expect(api.find('POST', '/inventory/requests/r1/reject')!.body, {'note': 'Out of budget'});
      await repo.cancelRequest('r1');
      expect(api.count('POST', '/inventory/requests/r1/cancel'), 1);
    });

    test('a stocktake tick and a count go out the way the API takes them', () async {
      final api = inventoryApi();
      api.on('POST /inventory/stocktakes/st1/count', {'stocktake': stocktakeJson(done: 2), 'updated': <Object>[]});
      await _repo(api).countLines('st1', const [StocktakeTick.asset('L1', StocktakeResult.damaged), StocktakeTick.asset('L2', null), StocktakeTick.count('L3', 9)]);
      expect(api.find('POST', '/inventory/stocktakes/st1/count')!.body, {
        'lines': [
          {'lineId': 'L1', 'result': 'damaged'},
          {'lineId': 'L2', 'result': null},
          {'lineId': 'L3', 'countedQuantity': 9},
        ],
      });
    });

    test('closing a stocktake answers the missing assets and the adjustments', () async {
      final api = inventoryApi();
      api.on('POST /inventory/stocktakes/st1/close', {
        'stocktake': stocktakeJson(status: 'closed', done: 3),
        'missing': [
          {'assetId': 'a2', 'tag': 'AST-0002', 'name': 'Laptop', 'custodianName': 'Ravi Kumar'},
        ],
        'damaged': <Object>[],
        'adjustments': [
          {'itemId': 'i1', 'name': 'Whiteboard markers', 'expected': 12, 'counted': 9, 'difference': -3},
        ],
        'untouched': 0,
      });
      final r = await _repo(api).closeStocktake('st1');
      expect(r.summary.status, StocktakeStatus.closed);
      expect(r.missing.single.tag, 'AST-0002');
      expect(r.adjustments.single.difference, -3);
      expect(api.find('POST', '/inventory/stocktakes/st1/close')!.body, {'markMissingLost': true, 'markDamaged': true});
    });

    test('the overview cards', () async {
      final o = await _repo(inventoryApi()).overview();
      expect([o.assetCount, o.inUse, o.lost, o.lowStock, o.pendingRequests, o.maintenanceOverdue, o.openStocktakes], [120, 80, 4, 3, 7, 2, 1]);
      expect(o.attention, 7 + 3 + 2);
    });

    test('unknown values never break parsing', () {
      expect(AssetRow.fromJson({'id': 'x', 'status': 'from-the-future', 'condition': '??'}).status, AssetStatus.inStore);
      expect(InvRequest.fromJson({'id': 'x', 'kind': '?', 'status': '?'}).status, RequestStatus.pending);
      expect(ProblemKind.parse(null), isNull);
    });
  });
}
