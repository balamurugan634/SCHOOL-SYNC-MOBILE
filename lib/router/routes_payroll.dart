import 'package:go_router/go_router.dart';

import '../features/payslips/my_payslip_screen.dart';
import '../features/payslips/my_payslips_screen.dart';

/// "My payslips" (every staff role). `/payroll/me/payslips/<id>` is the route the server puts in the "Salary paid" notification.
/// The office's payroll (`payroll:view`) lives under the management routes (`ManagementRoutes.payroll`).
abstract final class PayrollRoutes {
  static const myPayslips = '/payroll/me/payslips';
  static const myPayslipPattern = '/payroll/me/payslips/:id';
  static String myPayslip(String id) => '/payroll/me/payslips/$id';
}

/// Pushed screens of "my payslips", registered for every role by `routes_shared_list.dart` (a screen checks `payslips:view` itself).
final List<RouteBase> payslipRoutes = <RouteBase>[
  GoRoute(path: PayrollRoutes.myPayslips, builder: (c, s) => const MyPayslipsScreen()),
  GoRoute(path: PayrollRoutes.myPayslipPattern, builder: (c, s) => MyPayslipScreen(payslipId: s.pathParameters['id']!)),
];
