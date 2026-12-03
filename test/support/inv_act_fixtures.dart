import 'package:schoolsync/data/json.dart';
import 'package:schoolsync/data/models/me.dart';

import 'fake_api.dart';

/// A signed-in person with the inventory and activities permissions of a role.
/// `teacher`: request (own) + manage activities (assigned); `store`: inventory manager (view/create/edit/approve at school);
/// `accountant`: inventory view only; `principal`: activities at school scope; `student`: enrol + view activities; `parent`: nothing.
Me invMe(String role) {
  final perms = switch (role) {
    'teacher' => {'inventory:request': 'own', 'activities:view': 'own', 'activities:manage': 'assigned'},
    'store' => {'inventory:request': 'own', 'inventory:view': 'school', 'inventory:create': 'school', 'inventory:edit': 'school', 'inventory:approve': 'school', 'activities:view': 'own'},
    'accountant' => {'inventory:request': 'own', 'inventory:view': 'school', 'activities:view': 'own'},
    'principal' => {
      'inventory:request': 'own',
      'inventory:view': 'school',
      'activities:view': 'own',
      'activities:edit': 'school',
      'activities:approve': 'school',
      'activities:create': 'school',
      'activities:manage': 'school',
    },
    'student' => {'activities:view': 'own', 'activities:enrol': 'own'},
    _ => <String, String>{},
  };
  return Me.fromJson({
    'id': 'u-$role',
    'userType': role == 'student' ? 'student' : 'staff',
    'displayName': 'Test $role',
    'username': role,
    'experience': switch (role) {
      'teacher' => 'teacher',
      'student' => 'student',
      'parent' => 'parent',
      _ => 'management',
    },
    'roles': [role],
    'permissions': perms,
    'profile': {'staffId': 's-$role', if (role == 'student') 'studentId': 'st-1'},
  });
}

// ── inventory ────────────────────────────────────────────────────────────────

Json assetRowJson({
  String id = 'a1',
  String tag = 'AST-0001',
  String name = 'Projector',
  String status = 'in_use',
  String condition = 'good',
  String? custodian = 'Ravi Kumar',
  String? location = 'Computer lab',
  String? maintenance,
}) => {
  'id': id,
  'tag': tag,
  'name': name,
  'categoryId': 'c1',
  'categoryName': 'IT equipment',
  'make': 'Epson',
  'model': 'X49',
  'serialNo': 'SN123',
  'status': status,
  'condition': condition,
  'locationId': 'l1',
  'locationName': location,
  'custodianStaffId': custodian == null ? null : 's1',
  'custodianName': custodian,
  'commonUse': custodian == null,
  'purchaseDate': '2024-06-01',
  'costMinor': 4500000,
  'bookValueMinor': 3000000,
  'warrantyUntil': '2027-06-01',
  'nextMaintenanceDue': maintenance,
  'photoUrl': null,
  'updatedAt': '2026-11-01T10:00:00.000Z',
};

Json assetDetailJson({String status = 'in_use', String? custodian = 'Ravi Kumar', Json? disposal, String? maintenance}) => {
  ...assetRowJson(status: status, custodian: custodian, maintenance: maintenance),
  'vendor': 'Sri Traders',
  'invoiceNo': 'INV-9',
  'notes': null,
  'lastVerifiedOn': null,
  'vehicleId': null,
  'libraryBookId': null,
  'depreciation': {'method': 'straight_line', 'usefulLifeYears': 4, 'salvageMinor': 0, 'startDate': '2024-06-01', 'accumulatedMinor': 1500000, 'monthlyMinor': 93750},
  'maintenance': {
    'everyMonths': 6,
    'nextDueOn': maintenance,
    'lastDoneOn': '2026-05-01',
    'records': [
      {'id': 'm1', 'doneOn': '2026-05-01', 'kind': 'service', 'costMinor': 120000, 'vendor': 'Epson care', 'note': 'Lamp cleaned', 'actorName': 'Store'},
    ],
  },
  'disposal': disposal,
  'photos': [
    {'fileId': 'f1', 'name': 'front.jpg', 'mimeType': 'image/jpeg', 'sizeBytes': 1000, 'url': '/api/v1/files/f1'},
  ],
  'timeline': [
    {'id': 'e1', 'at': '2026-10-01T09:00:00.000Z', 'kind': 'assigned', 'actorName': 'Store', 'summary': 'Assigned to Ravi Kumar', 'note': null},
    {'id': 'e2', 'at': '2026-09-01T09:00:00.000Z', 'kind': 'created', 'actorName': 'Store', 'summary': 'Added to the register', 'note': null},
  ],
};

Json requestJson({
  String id = 'r1',
  String no = 'REQ-0001',
  String kind = 'item',
  String status = 'pending',
  bool mine = false,
  int quantity = 5,
  String? itemId = 'i1',
  String? itemName = 'Whiteboard markers',
  String? problem,
}) => {
  'id': id,
  'requestNo': no,
  'kind': kind,
  'status': status,
  'requesterUserId': 'u-x',
  'requesterName': 'Ravi Kumar',
  'itemId': kind == 'item' ? itemId : null,
  'itemName': kind == 'item' ? itemName : null,
  'quantity': kind == 'item' ? quantity : null,
  'issuedQuantity': null,
  'assetId': kind == 'problem' ? 'a1' : null,
  'assetTag': kind == 'problem' ? 'AST-0001' : null,
  'assetName': kind == 'problem' ? 'Projector' : null,
  'problemKind': kind == 'problem' ? (problem ?? 'broken') : null,
  'note': 'For class 6 science',
  'decisionNote': null,
  'decidedByName': null,
  'decidedAt': null,
  'issuedAt': null,
  'photos': <Object>[],
  'mine': mine,
  'createdAt': '2026-11-20T08:00:00.000Z',
};

Json stockItemJson({String id = 'i1', String name = 'Whiteboard markers', int quantity = 12, int reorder = 10, String unit = 'pcs'}) => {
  'id': id,
  'name': name,
  'sku': 'MK-1',
  'unit': unit,
  'categoryId': null,
  'categoryName': 'Stationery',
  'locationId': 'l0',
  'locationName': 'Main store',
  'quantity': quantity,
  'reorderLevel': reorder,
  'reorderQuantity': 40,
  'unitCostMinor': 2500,
  'valueMinor': quantity * 2500,
  'lowStock': reorder > 0 && quantity <= reorder,
  'isActive': true,
  'notes': null,
  'lastMovementAt': null,
};

Json overviewJson() => {
  'assets': {
    'count': 120,
    'totalCostMinor': 90000000,
    'totalBookValueMinor': 60000000,
    'byStatus': {'in_use': 80, 'in_store': 30, 'under_repair': 6, 'lost': 4},
  },
  'stock': {'items': 45, 'valueMinor': 800000, 'lowStock': 3},
  'attention': {'maintenanceDue': 5, 'maintenanceOverdue': 2, 'warrantyEnding': 4},
  'requests': {'pending': 7, 'problems': 2},
  'openStocktakes': 1,
};

Json stocktakeJson({String id = 'st1', String status = 'open', int done = 1}) => {
  'id': id,
  'stocktakeNo': 'ST-0001',
  'title': null,
  'locationId': 'l1',
  'locationName': 'Computer lab',
  'status': status,
  'startedByName': 'Store',
  'startedAt': '2026-11-20T08:00:00.000Z',
  'closedAt': null,
  'assetLines': 2,
  'itemLines': 1,
  'doneLines': done,
  'found': done,
  'missing': 0,
  'damaged': 0,
  'itemDifferences': 0,
};

Json stocktakeDetailJson({int done = 0}) => {
  ...stocktakeJson(done: done),
  'lines': [
    {
      'id': 'L1',
      'lineKind': 'asset',
      'assetId': 'a1',
      'itemId': null,
      'code': 'AST-0001',
      'name': 'Projector',
      'expectedQuantity': 1,
      'countedQuantity': null,
      'result': done > 0 ? 'found' : null,
      'note': null,
      'difference': null,
    },
    {
      'id': 'L2',
      'lineKind': 'asset',
      'assetId': 'a2',
      'itemId': null,
      'code': 'AST-0002',
      'name': 'Laptop',
      'expectedQuantity': 1,
      'countedQuantity': null,
      'result': null,
      'note': null,
      'difference': null,
    },
    {
      'id': 'L3',
      'lineKind': 'item',
      'assetId': null,
      'itemId': 'i1',
      'code': 'MK-1',
      'name': 'Whiteboard markers',
      'expectedQuantity': 12,
      'countedQuantity': null,
      'result': null,
      'note': null,
      'difference': null,
    },
  ],
};

/// A fake API serving the inventory endpoints.
FakeApi inventoryApi() {
  final api = FakeApi();
  api.on('GET /inventory/my', {
    'assets': [
      {
        'id': 'a1',
        'tag': 'AST-0001',
        'name': 'Projector',
        'categoryName': 'IT equipment',
        'make': 'Epson',
        'model': 'X49',
        'serialNo': 'SN123',
        'status': 'in_use',
        'condition': 'good',
        'locationName': 'Computer lab',
        'warrantyUntil': '2027-06-01',
        'nextMaintenanceDue': null,
        'photoUrl': null,
        'openProblem': false,
      },
      {
        'id': 'a2',
        'tag': 'AST-0002',
        'name': 'Laptop',
        'categoryName': 'IT equipment',
        'make': null,
        'model': null,
        'serialNo': null,
        'status': 'under_repair',
        'condition': 'damaged',
        'locationName': null,
        'warrantyUntil': null,
        'nextMaintenanceDue': null,
        'photoUrl': null,
        'openProblem': true,
      },
    ],
    'requests': [requestJson(mine: true)],
  });
  api.on('GET /inventory/overview', overviewJson());
  api.on('GET /inventory/settings', {'allowNegativeStock': false, 'maintenanceLeadDays': 7, 'warrantyLeadDays': 30, 'notifyHour': 8});
  api.on('GET /inventory/catalogue', {
    'data': [
      {'id': 'i1', 'name': 'Whiteboard markers', 'unit': 'pcs', 'categoryName': 'Stationery', 'inStock': true},
    ],
  });
  api.on('GET /inventory/items', {
    'data': [stockItemJson(), stockItemJson(id: 'i2', name: 'A4 paper', quantity: 100, reorder: 20, unit: 'reams')],
    'nextCursor': null,
  });
  api.on('GET /inventory/requests', {
    'data': [requestJson(), requestJson(id: 'r2', no: 'REQ-0002', kind: 'problem')],
    'nextCursor': null,
  });
  api.on('GET /inventory/assets', {
    'data': [assetRowJson(), assetRowJson(id: 'a2', tag: 'AST-0002', name: 'Laptop', status: 'under_repair', condition: 'damaged', custodian: null)],
    'nextCursor': null,
  });
  api.on('GET /inventory/assets/a1', assetDetailJson());
  api.on('GET /inventory/stocktakes', {
    'data': [stocktakeJson()],
    'nextCursor': null,
  });
  api.on('GET /inventory/stocktakes/st1', stocktakeDetailJson());
  api.on('GET /inventory/locations', {
    'data': [
      {'id': 'l1', 'name': 'Computer lab', 'kind': 'room', 'isActive': true, 'assetCount': 5, 'itemCount': 0},
    ],
  });
  return api;
}

// ── activities ───────────────────────────────────────────────────────────────

Json activityCardJson({
  String id = 'ac1',
  String name = 'Chess club',
  String status = 'open',
  int capacity = 10,
  int enrolled = 4,
  int? spotsLeft = 6,
  bool requiresApproval = false,
  Json? my,
  Json can = const {},
  int? pending,
}) => {
  'id': id,
  'name': name,
  'categoryId': 'cat1',
  'categoryName': 'Sports',
  'status': status,
  'coverUrl': null,
  'venue': 'Hall',
  'schedule': {
    'kind': 'weekly',
    'days': [3],
    'startTime': '16:00',
    'endTime': '17:00',
    'note': null,
  },
  'scheduleText': 'Wed 16:00-17:00',
  'academicYearId': 'y1',
  'academicYearName': '2026-27',
  'termId': null,
  'termName': null,
  'startDate': null,
  'endDate': null,
  'eligibleGradeIds': <Object>[],
  'eligibleGradeNames': <Object>[],
  'capacity': capacity,
  'enrolled': enrolled,
  'spotsLeft': spotsLeft,
  'feeMinor': 0,
  'inCharge': [
    {'staffId': 's1', 'name': 'Meena Iyer'},
  ],
  'requiresApproval': requiresApproval,
  'requiresApprovalOverride': null,
  'pendingCount': pending,
  'waitlistCount': null,
  'my': my,
  'can': {'edit': false, 'manage': false, 'delete': false, ...can},
};

Json myJson({String? status, bool canJoin = true, String? reason, bool canLeave = false, bool needsApproval = false, int? position}) => {
  'status': status,
  'participantId': status == null ? null : 'p1',
  'waitlistPosition': position,
  'canJoin': canJoin,
  'reason': reason,
  'canLeave': canLeave,
  'needsApproval': needsApproval,
};

Json participantJson({String id = 'p1', String student = 'Asha Rao', String status = 'active', int? position, double? pct}) => {
  'id': id,
  'activityId': 'ac1',
  'studentId': 'st-$id',
  'studentName': student,
  'admissionNo': 'A100',
  'gradeName': 'Grade 6',
  'sectionName': 'A',
  'gender': 'F',
  'status': status,
  'source': 'self',
  'requestedAt': '2026-11-10T08:00:00.000Z',
  'joinedAt': status == 'active' ? '2026-11-10T08:00:00.000Z' : null,
  'decidedAt': null,
  'decidedByName': null,
  'decisionNote': null,
  'consentBy': 'Asha Rao',
  'consentAt': '2026-11-10T08:00:00.000Z',
  'waitlistPosition': position,
  'sessionsAttended': 3,
  'sessionsMarked': 4,
  'attendancePct': pct ?? 75,
  'feeInvoiceId': null,
  'feeInvoiceStatus': null,
};

Json sessionJson({String id = 'se1', String date = '2026-11-19', bool taken = false, bool cancelled = false, String? myMark}) => {
  'id': id,
  'activityId': 'ac1',
  'date': date,
  'startTime': '16:00',
  'endTime': '17:00',
  'topic': 'Openings',
  'venue': 'Hall',
  'cancelled': cancelled,
  'notes': null,
  'attendanceTaken': taken,
  'presentCount': taken ? 3 : 0,
  'absentCount': taken ? 1 : 0,
  'myMark': myMark,
};

Json rosterJson({bool taken = false, Map<String, String?> marks = const {}}) => {
  'session': sessionJson(taken: taken),
  'students': [
    for (final (i, n) in ['Asha Rao', 'Bala Menon', 'Chitra S', 'Dev Patel'].indexed)
      {'studentId': 'st$i', 'studentName': n, 'admissionNo': 'A10$i', 'rollNo': i + 1, 'className': 'Grade 6 A', 'status': marks['st$i']},
  ],
};

Json achievementJson({String id = 'ach1', bool mine = true, bool announced = false}) => {
  'id': id,
  'activityId': 'ac1',
  'activityName': 'Chess club',
  'categoryName': 'Sports',
  'title': 'District chess meet',
  'level': 'district',
  'date': '2026-11-02',
  'venue': 'Salem',
  'result': 'Winner',
  'position': 1,
  'description': null,
  'certificate': null,
  'photos': <Object>[],
  'participants': [
    {'studentId': 'st1', 'name': 'Asha Rao', 'className': 'Grade 6 A'},
  ],
  'participantCount': 1,
  'academicYearId': 'y1',
  'announced': announced,
  'announcedAt': null,
  'mine': mine,
  'createdAt': '2026-11-03T08:00:00.000Z',
};

Json activityDetailJson({Json? my, Json can = const {}, int? pending, String status = 'open', int capacity = 10, int enrolled = 4, int? spotsLeft = 6, bool requiresApproval = false}) => {
  ...activityCardJson(my: my, can: can, pending: pending, status: status, capacity: capacity, enrolled: enrolled, spotsLeft: spotsLeft, requiresApproval: requiresApproval),
  'description': 'Weekly games and puzzles.',
  'upcoming': [
    {'id': 'se2', 'date': '2026-11-26', 'startTime': '16:00', 'endTime': '17:00', 'topic': 'Endgames', 'venue': 'Hall', 'cancelled': false},
  ],
  'achievements': [achievementJson()],
  'attendancePct': can['manage'] == true ? 80 : null,
  'sessionCount': 4,
  'createdAt': '2026-10-01T08:00:00.000Z',
  'updatedAt': '2026-10-01T08:00:00.000Z',
};

/// A fake API serving the activities endpoints.
FakeApi activitiesApi({Json? my, Json can = const {}}) {
  final api = FakeApi();
  api.on('GET /activities', {
    'data': [activityCardJson(my: my, can: can), activityCardJson(id: 'ac2', name: 'Choir', capacity: 5, enrolled: 5, spotsLeft: 0, my: myJson(canJoin: true))],
    'meta': {'page': 1, 'pageSize': 20, 'total': 2, 'totalPages': 1},
  });
  api.on('GET /activities/categories', {
    'data': [
      {'id': 'cat1', 'name': 'Sports', 'isActive': true, 'sortOrder': 0, 'usedCount': 1},
    ],
  });
  api.on('GET /activities/overview', {
    'scope': 'mine',
    'activities': {'total': 2, 'draft': 0, 'open': 1, 'running': 1, 'closed': 0},
    'students': 14,
    'memberships': 14,
    'pendingRequests': 3,
    'waitlisted': 1,
    'sessionsThisWeek': 2,
    'achievementsThisYear': 1,
    'fillPct': 60,
    'attendancePct': 80,
    'top': <Object>[],
  });
  api.on('GET /activities/my', {
    'data': [
      {
        'participantId': 'p1',
        'status': 'active',
        'joinedAt': '2026-11-10T08:00:00.000Z',
        'leftAt': null,
        'requestedAt': '2026-11-10T08:00:00.000Z',
        'waitlistPosition': null,
        'sessionsAttended': 3,
        'sessionsMarked': 4,
        'attendancePct': 75,
        'achievementCount': 1,
        'nextSession': {'id': 'se2', 'date': '2026-11-26', 'startTime': '16:00', 'endTime': '17:00', 'topic': null, 'venue': 'Hall', 'cancelled': false},
        'activity': {
          'id': 'ac1',
          'name': 'Chess club',
          'categoryName': 'Sports',
          'status': 'open',
          'coverUrl': null,
          'venue': 'Hall',
          'scheduleText': 'Wed 16:00-17:00',
          'academicYearId': 'y1',
          'academicYearName': '2026-27',
          'feeMinor': 0,
          'inCharge': <Object>[],
        },
      },
      {
        'participantId': 'p9',
        'status': 'left',
        'joinedAt': null,
        'leftAt': '2026-08-01T08:00:00.000Z',
        'requestedAt': '2026-07-10T08:00:00.000Z',
        'waitlistPosition': null,
        'sessionsAttended': 0,
        'sessionsMarked': 0,
        'attendancePct': null,
        'achievementCount': 0,
        'nextSession': null,
        'activity': {
          'id': 'ac3',
          'name': 'Quiz team',
          'categoryName': 'Other',
          'status': 'closed',
          'coverUrl': null,
          'venue': null,
          'scheduleText': '',
          'academicYearId': 'y0',
          'academicYearName': '2025-26',
          'feeMinor': 0,
          'inCharge': <Object>[],
        },
      },
    ],
    'years': [
      {'id': 'y1', 'name': '2026-27', 'isCurrent': true},
    ],
  });
  api.on('GET /activities/ac1', activityDetailJson(my: my, can: can));
  api.on('GET /activities/achievements', {
    'data': [achievementJson(), achievementJson(id: 'ach2', mine: false, announced: true)],
    'nextCursor': null,
  });
  api.on('GET /activities/requests', {
    'data': [
      {...participantJson(id: 'p7', student: 'Esha K', status: 'pending'), 'activityName': 'Chess club', 'activityCategory': 'Sports', 'capacity': 10, 'enrolled': 4},
    ],
    'nextCursor': null,
  });
  api.on('GET /activities/ac1/participants', {
    'data': [participantJson(), participantJson(id: 'p2', student: 'Bala Menon', status: 'pending')],
    'nextCursor': null,
  });
  api.on('GET /activities/ac1/sessions', {
    'data': [sessionJson(), sessionJson(id: 'se2', date: '2026-12-31')],
    'nextCursor': null,
  });
  api.on('GET /activities/ac1/sessions/se1', rosterJson());
  return api;
}
