import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/data/json.dart' show Json;
import 'package:schoolsync/features/activities/activity_logic.dart';
import 'package:schoolsync/features/activities/activity_models.dart';
import 'package:schoolsync/features/activities/activity_repository.dart';

import 'support/fake_api.dart';
import 'support/inv_act_fixtures.dart';

ActivitiesRepository _repo(FakeApi api) => ActivitiesRepository(clientFor(api));

ActivityCard _card({Json? my, int capacity = 10, int enrolled = 4, int? spotsLeft = 6, String status = 'open', bool approval = false}) =>
    ActivityCard.fromJson(activityCardJson(my: my, capacity: capacity, enrolled: enrolled, spotsLeft: spotsLeft, status: status, requiresApproval: approval));

void main() {
  group('who may do what', () {
    test('a student browses and joins; a teacher in charge manages and decides their own; management sees everything', () {
      final s = ActivitiesAccess.of(invMe('student'));
      expect([s.canEnrol, s.canManageSome, s.canDecide, s.isManagement], [true, false, false, false]);
      expect(ActivitiesTab.forAccess(s), [ActivitiesTab.mine, ActivitiesTab.browse, ActivitiesTab.achievements]);

      final t = ActivitiesAccess.of(invMe('teacher'));
      expect([t.canEnrol, t.canManageSome, t.canDecide, t.isManagement], [false, true, true, false]);
      expect(ActivitiesTab.forAccess(t), [ActivitiesTab.inCharge, ActivitiesTab.browse, ActivitiesTab.requests]);

      final p = ActivitiesAccess.of(invMe('principal'));
      expect([p.canEditSchool, p.canDecide, p.isManagement], [true, true, true]);
      expect(ActivitiesTab.forAccess(p), [ActivitiesTab.browse, ActivitiesTab.requests], reason: 'management has no "in my charge" tab: it sees all');
    });

    test('a role with no activities permission gets no tabs', () {
      final n = ActivitiesAccess.of(invMe('parent'));
      expect(n.any, isFalse);
      expect(ActivitiesTab.forAccess(n), isEmpty);
    });

    test('a plain staff role can only browse', () {
      final a = ActivitiesAccess.of(invMe('accountant'));
      expect([a.canView, a.canManageSome, a.canDecide], [true, false, false]);
      expect(ActivitiesTab.forAccess(a), [ActivitiesTab.browse]);
    });
  });

  group('join, waitlist and approval states', () {
    test('an open activity with a place: Join', () {
      final v = joinView(_card(my: myJson()));
      expect(v.action, JoinAction.join);
      expect(v.buttonLabel, 'Join');
      expect(v.title, '6 places left');
    });

    test('approval needed: Ask to join', () {
      final v = joinView(_card(my: myJson(needsApproval: true), approval: true));
      expect(v.action, JoinAction.requestToJoin);
      expect(v.buttonLabel, 'Ask to join');
    });

    test('full: Join the waiting list', () {
      final v = joinView(_card(my: myJson(), capacity: 5, enrolled: 5, spotsLeft: 0));
      expect(v.action, JoinAction.joinWaitlist);
      expect(v.title, 'Full');
    });

    test('unlimited: no places counter', () {
      final v = joinView(_card(my: myJson(), capacity: 0, spotsLeft: null));
      expect(v.action, JoinAction.join);
      expect(v.title, 'Open for sign-up');
    });

    test('pending: the student sees "waiting for approval" and may withdraw', () {
      final v = joinView(
        _card(
          my: myJson(status: 'pending', canJoin: false, canLeave: true, reason: 'ALREADY_JOINED'),
        ),
      );
      expect(v.title, 'Waiting for approval');
      expect(v.action, JoinAction.withdraw);
      expect(v.tone, JoinTone.warning);
    });

    test('waitlisted: shows the position, may leave the list', () {
      final v = joinView(_card(my: myJson(status: 'waitlisted', canJoin: false, canLeave: true, position: 2)));
      expect(v.title, 'On the waiting list, number 2');
      expect(v.action, JoinAction.withdraw);
    });

    test('joined: may leave unless the school forbids it', () {
      expect(joinView(_card(my: myJson(status: 'active', canJoin: false, canLeave: true))).action, JoinAction.leave);
      final stuck = joinView(_card(my: myJson(status: 'active', canJoin: false, canLeave: false)));
      expect(stuck.action, JoinAction.none);
      expect(stuck.detail, contains('teacher in charge'));
    });

    test('blocked: the reason is spoken in words, with no button', () {
      final v = joinView(_card(my: myJson(canJoin: false, reason: 'NOT_ELIGIBLE')));
      expect(v.hasButton, isFalse);
      expect(v.title, 'This activity is not for your class.');
      expect(joinBlockText('LIMIT_REACHED'), contains('as many activities'));
      expect(joinBlockText('NOT_OPEN'), contains('not open'));
    });

    test('after being rejected a student can ask again, and is reminded', () {
      final v = joinView(_card(my: myJson(status: 'rejected', needsApproval: true)));
      expect(v.action, JoinAction.requestToJoin);
      expect(v.detail, contains('not accepted'));
    });

    test('staff cards (no `my`) have no join area', () {
      expect(joinView(_card()).action, JoinAction.none);
      expect(joinView(_card()).title, isEmpty);
    });

    test('catalogue chip text', () {
      expect(cardStatusText(_card(my: myJson(status: 'active', canJoin: false))), 'Joined');
      expect(cardStatusText(_card(my: myJson(status: 'waitlisted', canJoin: false, position: 3))), 'Waiting list: 3');
      expect(cardStatusText(_card(my: myJson(status: 'pending', canJoin: false))), 'Waiting for approval');
      expect(cardStatusText(_card(my: myJson(), capacity: 5, enrolled: 5, spotsLeft: 0)), 'Full');
      expect(cardStatusText(_card(my: myJson())), '6 left');
      expect(cardStatusText(_card(status: 'closed')), 'Closed');
    });
  });

  group('the roll call', () {
    final roster = Roster.fromJson(rosterJson());

    test('everybody is present by default and a class that is all present sends only fillRest', () {
      final body = attendanceBody(roster.students, const {});
      expect(body, {'records': <Object>[], 'fillRest': true});
      expect(rollCounts(roster.students, const {}), (present: 4, absent: 0));
    });

    test('only the absentees are sent', () {
      final changes = {'st1': Attendance.absent, 'st3': Attendance.absent};
      final body = attendanceBody(roster.students, changes);
      expect(body['records'], [
        {'studentId': 'st1', 'status': 'absent'},
        {'studentId': 'st3', 'status': 'absent'},
      ]);
      expect(rollCounts(roster.students, changes), (present: 2, absent: 2));
    });

    test('changing someone back to present after a saved roll call still sends them', () {
      final saved = Roster.fromJson(rosterJson(taken: true, marks: {'st0': 'present', 'st1': 'absent', 'st2': 'present', 'st3': 'present'}));
      final body = attendanceBody(saved.students, {'st1': Attendance.present});
      final recs = (body['records'] as List).cast<Map<String, String>>();
      expect(recs.firstWhere((r) => r['studentId'] == 'st1')['status'], 'present');
      expect(effectiveMark(saved.students[1], const {}), Attendance.absent);
      expect(effectiveMark(saved.students[1], {'st1': Attendance.present}), Attendance.present);
    });

    test('unsaved changes are detected', () {
      expect(rollHasChanges(roster, const {}), isTrue, reason: 'a roll call never saved can always be saved');
      final saved = Roster.fromJson(rosterJson(taken: true, marks: {'st0': 'present', 'st1': 'absent'}));
      expect(rollHasChanges(saved, const {}), isFalse);
      expect(rollHasChanges(saved, {'st0': Attendance.absent}), isTrue);
      expect(rollHasChanges(saved, {'st0': Attendance.present}), isFalse, reason: 'present is what it already was');
    });

    test('attendance opens on the day of the session, not before, and never for a cancelled one', () {
      final today = DateTime(2026, 11, 23);
      SessionBrief s(String date, {bool cancelled = false}) => SessionBrief.fromJson({'id': 's', 'date': date, 'cancelled': cancelled});
      expect(canTakeAttendance(s('2026-11-23'), today), isTrue);
      expect(canTakeAttendance(s('2026-11-20'), today), isTrue);
      expect(canTakeAttendance(s('2026-11-24'), today), isFalse);
      expect(canTakeAttendance(s('2026-11-20', cancelled: true), today), isFalse);
    });
  });

  group('forms', () {
    test('session', () {
      expect(validateSession(date: null), contains('date'));
      expect(validateSession(date: DateTime(2026, 11, 25), start: '17:00', end: '16:00'), contains('after it starts'));
      expect(validateSession(date: DateTime(2026, 11, 25), start: '16:00', end: '17:00'), isNull);
      expect(hhmm(9, 5), '09:05');
    });

    test('achievement', () {
      final d = DateTime(2026, 11, 2);
      expect(validateAchievement(title: 'x', date: d, participants: 1), contains('title'));
      expect(validateAchievement(title: 'District meet', date: null, participants: 1), contains('date'));
      expect(validateAchievement(title: 'District meet', date: d, participants: 0), contains('student'));
      expect(validateAchievement(title: 'District meet', date: d, participants: 2, position: 'first'), contains('position'));
      expect(validateAchievement(title: 'District meet', date: d, participants: 2, position: '1'), isNull);
      expect(ordinal(1), '1st');
      expect(ordinal(12), '12th');
      expect(ordinal(23), '23rd');
    });
  });

  group('repository', () {
    test('the catalogue sends its filters and reads the paged answer', () async {
      final api = activitiesApi();
      final page = await _repo(api).list((q: ' chess ', categoryId: 'cat1', status: ActivityStatus.open, mineOnly: false, inChargeOnly: true, joinableOnly: true), page: 2);
      expect(page.items, hasLength(2));
      expect(api.find('GET', '/activities')!.query, {'page': 2, 'pageSize': 20, 'q': 'chess', 'categoryId': 'cat1', 'status': 'open', 'inCharge': 'true', 'joinable': 'true'});
    });

    test('join answers the activity again, with the student\'s new status', () async {
      final api = activitiesApi();
      api.on('POST /activities/ac1/join', activityDetailJson(my: myJson(status: 'waitlisted', canJoin: false, canLeave: true, position: 1)));
      final d = await _repo(api).join('ac1');
      expect(d.card.my!.status, ParticipantStatus.waitlisted);
      expect(d.card.my!.waitlistPosition, 1);
      expect(d.upcoming.single.topic, 'Endgames');
      expect(d.achievements.single.resultText, 'Winner, 1st');
    });

    test('approve and reject answer the new status', () async {
      final api = activitiesApi();
      api.on('POST /activities/ac1/requests/p7/approve', {'status': 'waitlisted'});
      api.on('POST /activities/ac1/requests/p7/reject', {'status': 'rejected'});
      expect(await _repo(api).approve('ac1', 'p7'), ParticipantStatus.waitlisted);
      expect(await _repo(api).reject('ac1', 'p7', note: ' full '), ParticipantStatus.rejected);
      expect(api.find('POST', '/activities/ac1/requests/p7/reject')!.body, {'note': 'full'});
    });

    test('the roll call is saved with PUT and only the absentees', () async {
      final api = activitiesApi();
      api.on('PUT /activities/ac1/sessions/se1/attendance', rosterJson(taken: true));
      final roster = Roster.fromJson(rosterJson());
      final r = await _repo(api).saveAttendance('ac1', 'se1', attendanceBody(roster.students, {'st2': Attendance.absent}));
      expect(r.session.attendanceTaken, isTrue);
      expect(api.find('PUT', '/activities/ac1/sessions/se1/attendance')!.body, {
        'records': [
          {'studentId': 'st2', 'status': 'absent'},
        ],
        'fillRest': true,
      });
    });

    test('a session, an achievement and adding a class', () async {
      final api = activitiesApi();
      api.on('POST /activities/ac1/sessions', sessionJson(), status: 201);
      api.on('POST /activities/ac1/achievements', achievementJson(), status: 201);
      api.on('POST /activities/ac1/participants', {
        'added': 3,
        'skipped': [
          {'studentId': 'x', 'studentName': 'Zed', 'reason': 'NOT_ELIGIBLE'},
        ],
      });
      final repo = _repo(api);
      await repo.createSession('ac1', date: DateTime(2026, 11, 26), startTime: '16:00', endTime: '17:00', topic: ' Endgames ', venue: '');
      expect(api.find('POST', '/activities/ac1/sessions')!.body, {'date': '2026-11-26', 'startTime': '16:00', 'endTime': '17:00', 'topic': 'Endgames', 'venue': null});
      await repo.createAchievement('ac1', title: ' District meet ', level: ActivityLevel.interSchool, date: DateTime(2026, 11, 2), studentIds: ['st1'], result: 'Winner', position: 1, announce: true);
      final body = api.find('POST', '/activities/ac1/achievements')!.body as Map;
      expect(body['level'], 'inter_school');
      expect(body['announce'], isTrue);
      expect(body['title'], 'District meet');
      final added = await repo.addClasses('ac1', ['sec1']);
      expect(added.added, 3);
      expect(added.skipped.single.reason, 'NOT_ELIGIBLE');
    });

    test('my activities split into current and earlier, with the years', () async {
      final my = await _repo(activitiesApi()).mine();
      expect(my.current.map((a) => a.activity.name), ['Chess club']);
      expect(my.past.map((a) => a.activity.name), ['Quiz team']);
      expect(my.current.single.nextSession!.topic, isNull);
      expect(my.years.single.isCurrent, isTrue);
    });

    test('the requests queue and the member list', () async {
      final api = activitiesApi();
      final q = await _repo(api).requests();
      expect(q.items.single.activityName, 'Chess club');
      expect(q.items.single.participant.status, ParticipantStatus.pending);
      final m = await _repo(api).participants((activityId: 'ac1', status: 'all'));
      expect(m.items.map((p) => p.status), [ParticipantStatus.active, ParticipantStatus.pending]);
      expect(m.items.first.className, 'Grade 6 A');
      expect(api.find('GET', '/activities/ac1/participants')!.query['status'], 'all');
    });

    test('the staff "can" flags and the student "my" block come from the server', () {
      final c = ActivityCard.fromJson(activityCardJson(can: {'manage': true}, pending: 2));
      expect(c.can.manage, isTrue);
      expect(c.can.edit, isFalse);
      expect(c.pendingCount, 2);
      expect(c.my, isNull);
      expect(ActivityCard.fromJson({'id': 'x', 'status': 'from-the-future'}).status, ActivityStatus.draft);
    });
  });
}
