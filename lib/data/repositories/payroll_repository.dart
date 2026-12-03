import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/util/payroll_format.dart';
import '../json.dart';
import '../models/payroll/payroll_run.dart';
import 'payroll_files.dart';

/// Payroll for the people who run it (accountant, principal, administrator): the monthly flow Prepare, Review, Approve, Pay.
/// Every route needs a `payroll:*` permission at school scope. Money is minor units; a month is `YYYY-MM-01` on the wire.
class PayrollRepository {
  PayrollRepository(this._api, this._files);
  final ApiClient _api;
  final PayrollFiles _files;

  /// Home cards for [month]: the run (if any), staff missing a salary, the next action.
  Future<PayrollOverview> overview(DateTime month) async => PayrollOverview.fromJson(jsonMap(await _api.get('/payroll/overview', query: {'month': monthApi(month)})));

  /// Monthly runs, newest first.
  Future<List<PayrollRun>> runs({int? year, int limit = 24}) async => jsonList(jsonMap(await _api.get('/payroll/runs', query: {'limit': limit, 'year': ?year}))['data']).map(PayrollRun.fromJson).toList(growable: false);

  Future<PayrollRunDetail> run(String id) async => PayrollRunDetail.fromJson(jsonMap(await _api.get('/payroll/runs/$id')));

  /// Prepares the payroll of [month] (creates the draft and every payslip). A draft of the month is made again; with [keepEdits] the manual
  /// changes on its payslips (loss of pay days, holds, added lines, notes) are kept. An approved or paid month is refused (`RUN_EXISTS`).
  Future<PayrollRunDetail> createRun(DateTime month, {bool keepEdits = false}) async => PayrollRunDetail.fromJson(jsonMap(await _api.post('/payroll/runs', data: {'month': monthApi(month), 'keepEdits': keepEdits})));

  Future<PayrollRunDetail> approve(String runId) async => PayrollRunDetail.fromJson(jsonMap(await _api.post('/payroll/runs/$runId/approve')));

  /// Takes an approved run back to a draft (only while nothing is paid).
  Future<PayrollRunDetail> reopen(String runId) async => PayrollRunDetail.fromJson(jsonMap(await _api.post('/payroll/runs/$runId/reopen')));

  /// Marks every approved payslip as paid and tells each staff member (without the amount). [mode] omitted = each payslip's own mode.
  Future<PayResult> pay(String runId, {String? mode, required DateTime paidOn, String? reference}) async {
    final ref = reference?.trim();
    return PayResult.fromJson(jsonMap(await _api.post('/payroll/runs/$runId/pay', data: {'mode': ?mode, 'paidOn': isoDay(paidOn), if (ref != null && ref.isNotEmpty) 'reference': ref})));
  }

  Future<void> deleteRun(String runId) async {
    await _api.delete('/payroll/runs/$runId');
  }

  /// The payslips of a run, by name, with search and a status filter (`draft` | `approved` | `paid` | `held`).
  Future<CursorPage<RunPayslip>> payslips(String runId, {String? q, String? status, String? cursor, int limit = 30}) async {
    final search = q?.trim();
    return CursorPage.parse(
      await _api.get('/payroll/runs/$runId/payslips', query: {'limit': limit, if (search != null && search.isNotEmpty) 'q': search, 'status': ?status, 'cursor': ?cursor}),
      RunPayslip.fromJson,
    );
  }

  Future<PayslipDetail> payslip(String id) async => PayslipDetail.fromJson(jsonMap(await _api.get('/payroll/payslips/$id')));

  /// Edits a draft payslip: loss-of-pay days (steps of half a day), or put it on hold / release it. Returns the recomputed payslip.
  Future<PayslipDetail> editPayslip(String id, {double? lopDays, bool? hold, String? heldReason}) async {
    final reason = heldReason?.trim();
    return PayslipDetail.fromJson(jsonMap(await _api.patch('/payroll/payslips/$id', data: {'lopDays': ?lopDays, 'hold': ?hold, if (reason != null && reason.isNotEmpty) 'heldReason': reason})));
  }

  // ── documents (permission payroll:export for the two run documents) ──

  /// The bank advice CSV of an approved or paid run, with FULL account numbers (audited by the server). Returns the local path.
  Future<String> downloadBankAdvice(String runId, {required DateTime month}) => _files.save('/payroll/runs/$runId/bank-advice.csv', fileName: 'bank-advice-${monthKey(month)}.csv');

  /// Every payslip of a run in one PDF. Returns the local path.
  Future<String> downloadRunPayslips(String runId, {required DateTime month}) => _files.save('/payroll/runs/$runId/payslips.pdf', fileName: 'payslips-${monthKey(month)}.pdf');

  /// One payslip as a PDF (permission `payroll:view`). Returns the local path.
  Future<String> downloadPayslip(String id, {required String name, required DateTime month}) => _files.save('/payroll/payslips/$id/pdf', fileName: 'payslip-${PayrollFiles.safeName(name)}-${monthKey(month)}.pdf');
}

final payrollRepositoryProvider = Provider<PayrollRepository>((ref) => PayrollRepository(ref.watch(apiClientProvider), ref.watch(payrollFilesProvider)));
