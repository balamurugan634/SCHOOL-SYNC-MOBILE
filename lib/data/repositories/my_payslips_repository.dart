import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/util/payroll_format.dart';
import '../json.dart';
import '../models/payroll/my_payslips.dart';
import 'payroll_files.dart';

/// My own paid payslips (`/payroll/me/*`, permission `payslips:view` at scope own). The person always comes from the login.
class MyPayslipsRepository {
  MyPayslipsRepository(this._api, this._files);
  final ApiClient _api;
  final PayrollFiles _files;

  /// Newest month first. [year] omitted = the school's current year; the answer carries the year it covers, the years to choose from
  /// and that year's totals. [cursor] is the `nextCursor` of the previous page.
  Future<MyPayslipPage> list({int? year, String? cursor, int limit = 24}) async => MyPayslipPage.fromJson(await _api.get('/payroll/me/payslips', query: {'limit': limit, 'year': ?year, 'cursor': ?cursor}));

  Future<MyPayslipDetail> detail(String id) async => MyPayslipDetail.fromJson(jsonMap(await _api.get('/payroll/me/payslips/$id')));

  String pdfPath(String id) => '/payroll/me/payslips/$id/pdf';

  /// Downloads the payslip PDF and returns its local path.
  Future<String> downloadPdf(String id, {required DateTime month}) => _files.save(pdfPath(id), fileName: 'payslip-${monthKey(month)}.pdf');
}

final myPayslipsRepositoryProvider = Provider<MyPayslipsRepository>((ref) => MyPayslipsRepository(ref.watch(apiClientProvider), ref.watch(payrollFilesProvider)));
