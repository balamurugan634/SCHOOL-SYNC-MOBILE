import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import '../../features/accounting/accounting_providers.dart';
import '../../features/announcements/announcements_providers.dart' as learner_announcements;
import '../../features/attendance/attendance_providers.dart';
import '../../features/birthdays/birthdays_card.dart';
import '../../features/claims/claims_providers.dart';
import '../../features/chat/chat_providers.dart';
import '../../features/activities/activity_providers.dart';
import '../../features/complaints/complaint_providers.dart';
import '../../features/dashboard/dashboard_providers.dart';
import '../../features/documents/documents_providers.dart';
import '../../features/driver/driver_providers.dart';
import '../../features/events/events_providers.dart';
import '../../features/exams/exams_providers.dart';
import '../../features/fees/fees_providers.dart';
import '../../features/homework/homework_providers.dart';
import '../../features/inventory/inventory_providers.dart';
import '../../features/leave/leave_providers.dart';
import '../../features/learning/learning_providers.dart';
import '../../features/learning/material_detail_screen.dart';
import '../../features/management/academics/academics_providers.dart';
import '../../features/management/approvals/approvals_providers.dart';
import '../../features/management/attendance/attendance_providers.dart';
import '../../features/management/finance/finance_providers.dart';
import '../../features/management/home/management_home_providers.dart';
import '../../features/management/payroll/payroll_providers.dart';
import '../../features/management/people/people_providers.dart';
import '../../features/meetings/meetings_providers.dart' as learner_meetings;
import '../../features/notifications/inbox_providers.dart';
import '../../features/notifications/notifications_providers.dart';
import '../../features/payslips/payslips_providers.dart';
import '../../features/profile/profile_details_screen.dart';
import '../../features/schedule/schedule_providers.dart';
import '../../features/tasks/tasks_providers.dart';
import '../../features/teacher/attendance/attendance_providers.dart';
import '../../features/teacher/classes/classes_providers.dart';
import '../../features/teacher/home/teacher_home_providers.dart';
import '../../features/teacher/homework/homework_providers.dart';
import '../../features/teacher/marks/marks_providers.dart';
import '../../features/teacher/more/more_providers.dart';
import '../../features/workspace/announcements/announcement_providers.dart' as staff_announcements;
import '../../features/workspace/me/me_providers.dart';
import '../../features/workspace/meetings/meeting_providers.dart' as staff_meetings;
import '../../features/workspace/section_providers.dart';
import '../../features/workspace/student_profile_providers.dart';
import 'realtime_service.dart';

/// A refresh that is not "throw the state away": for a provider that holds local state (a draft, a loaded history) or has its own
/// refresh method. Runs only for the topics it is listed under.
typedef RealtimeAction = void Function(Ref ref);

/// Topic -> what to refetch. THE one place that knows which screens show what: to make a new screen live, add its provider (or
/// family) to the topics it shows.
///
/// * An entry is a provider or a family (`homeworkListProvider`): it is **invalidated**. A screen that is showing it keeps the old data
///   and swaps when the new data arrives (no spinner); a provider nobody listens to is only reset, never fetched, and a screen that
///   is behind another route is not fetched until it is visible again.
/// * Or a [RealtimeAction] for providers that must not be rebuilt (their own state is more than a fetch).
/// * Not listed here on purpose: `rollCallProvider` (the teacher's marks in progress), `chatConversationProvider` and
///   `chatThreadsProvider` (they merge new messages in place; the chat screens listen to the `chat` topic themselves with
///   `realtimeTopicVersionProvider`), `liveBusProvider` (it has its own polling).
///
/// The server's topics are in `apps/api/src/core/realtime/topics.ts`. Someone changing homework gets `homework`, `dashboard` and
/// `calendar` in one message, so a provider usually appears under its own topic only; the dashboards sit under `dashboard`.
final Map<String, List<Object>> realtimeTopicMap = _buildTable();

Map<String, List<Object>> _buildTable() {
  // `marks` and `exams` refresh the same screens. `approvalFeedProvider` (the management approval queues: leave, attendance
  // corrections, mark sheets, concessions, refunds, expenses, admissions) is listed under every topic that can change one.
  final markResults = <Object>[examsProvider, examPapersProvider, resultsProvider, progressProvider, reportCardProvider, mySheetsProvider, approvalFeedProvider];
  final calendar = <Object>[calendarMonthProvider];
  return {
    'homework': [
      // student / parent
      homeworkListProvider, homeworkDetailProvider, homeworkSubmissionProvider,
      // teacher
      teacherHomeworkListProvider, teacherHomeworkProvider, homeworkRosterProvider, submissionProvider,
      // a student's profile as staff see it
      studentHomeworkProvider,
    ],
    'attendance': [
      attendanceSummaryProvider, attendanceRecordsProvider, // student / parent
      attendanceTodayProvider, sectionAttendanceSummaryProvider, correctionsProvider, // teacher (never the roll call in progress)
      schoolAttendanceProvider, sectionAttendanceProvider, studentAttendanceProvider, myStaffAttendanceProvider, // management and staff
      approvalFeedProvider,
    ],
    'marks': markResults,
    'exams': markResults,
    'fees': [invoicesProvider, paymentsProvider, invoiceProvider, financeSummaryProvider, outstandingProvider, collectionProvider, defaultersProvider, studentInvoicesProvider, approvalFeedProvider],
    'timetable': [timetableDayProvider, teacherDayProvider],
    'announcements': [
      learner_announcements.announcementsProvider,
      learner_announcements.announcementDetailProvider,
      staff_announcements.managedAnnouncementsProvider,
      staff_announcements.announcementDetailProvider,
      staff_announcements.announcementStatsProvider,
    ],
    'events': [eventsProvider, eventDetailProvider, ...calendar],
    'calendar': calendar,
    'meetings': [learner_meetings.meetingsProvider, staff_meetings.meetingsProvider, staff_meetings.pendingMeetingRequestsProvider],
    'leave': [leaveListProvider, studentLeaveListProvider, myLeaveProvider, staffLeaveBalanceProvider, myStaffAttendanceProvider, approvalFeedProvider],
    'tasks': [taskFeedProvider],
    'materials': [materialsProvider, materialDetailProvider, syllabusProvider, syllabusTopicsProvider, syllabusCoverageProvider, sectionCoverageProvider, managementCoverageProvider],
    'people': [
      studentSearchProvider,
      staffDirectoryProvider,
      staffDetailProvider,
      staffWorkloadProvider,
      studentDetailProvider,
      sectionStudentsProvider,
      birthdaysThisWeekProvider,
      profileDetailsProvider,
      approvalFeedProvider,
    ],
    'academics': [
      managementGradesProvider,
      managementSectionsProvider,
      sectionDetailProvider,
      attendanceSectionsProvider,
      myClassesProvider,
      myTeachingAssignmentsProvider,
      myAssignmentsProvider,
      staff_announcements.audienceSectionsProvider,
      staff_announcements.audienceGradesProvider,
    ],
    // The inbox and the open conversation merge in place (see above); the badge just asks the server again.
    'chat': [_refreshChatBadge],
    'notifications': [notificationsUnreadProvider, inboxProvider],
    'dashboard': [studentDashboardProvider, parentDashboardProvider, teacherDashboardProvider, managementDashboardProvider],
    'transport': [myBusProvider, driverTodayProvider],
    'library': [libraryLoansProvider],
    'documents': [documentsProvider, documentRequestsProvider],
    // Expense claims: every write under /claims and the `claims.*` notifications (submitted, decided, paid): my claims, the approvers' and accounts' queues, one claim, and the counts.
    'claims': [claimsOverviewProvider, myClaimsProvider, claimQueueProvider, claimDetailProvider],
    // Sent only to the person who raised a complaint and the handlers who may see it (never the staff member it is about).
    'complaints': [complaintsMineProvider, complaintQueueProvider, complaintOverviewProvider, complaintDetailProvider],
    // Every write under /inventory and the `inventory.*` notifications (request decided, asset assigned, low stock): my assets and requests, the overview cards, the register, stock, the request queue, an open asset or request, and stocktakes.
    'inventory': [
      myInventoryProvider,
      inventoryOverviewProvider,
      assetListProvider,
      assetDetailProvider,
      stockListProvider,
      itemMovementsProvider,
      requestListProvider,
      requestDetailProvider,
      stocktakeListProvider,
      stocktakeDetailProvider,
    ],
    // Every write under /activities and the `activity.*` notifications (approved, promoted, new session, achievement): the catalogue, my activities, one activity, members, requests, sessions, the open roll call and achievements. The roll call in progress is never reset by a live refresh of other screens: it is a plain read provider, refetched only when the sheet itself changed.
    'activities': [activityListProvider, activityDetailProvider, myActivitiesProvider, activitiesOverviewProvider, membersProvider, activityRequestsProvider, sessionsProvider, achievementsProvider],
    // "Salary paid" notifications and every write under /payroll: my payslips, and the office's month, run, payslip list and sheet.
    'payroll': [myPayslipsProvider, myPayslipProvider, payrollOverviewProvider, payrollRunProvider, payrollRunsProvider, runPayslipsProvider, payslipDetailProvider],
    // Every write under /accounting (a voucher, a fiscal year, a posting rule, the posting engine): the overview and the home card, the statements, the chart, a ledger, the cash book and an open voucher.
    'accounting': [
      accountingOverviewProvider,
      fiscalYearsProvider,
      trialBalanceProvider,
      profitLossProvider,
      balanceSheetProvider,
      chartProvider,
      ledgerProvider,
      cashBookProvider,
      voucherProvider,
    ],
  };
}

void _refreshChatBadge(Ref ref) {
  if (ref.read(chatAvailableProvider)) ref.read(chatUnreadProvider.notifier).refresh().ignore();
}

/// True when a batch of topics means "refetch whatever is on screen": [allTopics] (reconnect, foreground), `other`, or a word this
/// app version does not know (a newer server).
bool refreshesEverything(Set<String> topics, [Map<String, List<Object>>? table]) {
  final t = table ?? realtimeTopicMap;
  return topics.contains(allTopics) || topics.any((e) => !t.containsKey(e));
}

/// Applies a batch of topics: invalidates (or runs) what the table lists for them, or all of it when [refreshesEverything].
/// Providers nobody is listening to are not fetched, so "everything" costs only what is on screen.
void applyRealtimeTopics(Ref ref, Set<String> topics, {Map<String, List<Object>>? table}) {
  final t = table ?? realtimeTopicMap;
  final wanted = refreshesEverything(topics, t) ? t.values.expand((e) => e) : topics.expand((topic) => t[topic] ?? const <Object>[]);
  final done = <Object>{};
  for (final target in wanted) {
    if (!done.add(target)) continue;
    try {
      switch (target) {
        case final ProviderOrFamily p:
          ref.invalidate(p);
        case final RealtimeAction run:
          run(ref);
      }
    } catch (_) {
      // a screen that is going away, a provider that is not ready: one refresh failing never stops the others
    }
  }
}
