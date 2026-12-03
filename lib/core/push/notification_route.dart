/// A child id as the API issues them (a UUID): letters, digits and dashes only, so nothing odd ends up in a route.
final _idPattern = RegExp(r'^[A-Za-z0-9-]{8,64}$');

/// The live school bus screen (`data.route` of the bus notifications is `/transport/live`).
const busLiveRoute = '/transport/live';

/// "My payslips": the "Salary paid" notification opens `/payroll/me/payslips/<id>`. The list, or one payslip with a plain id
/// (letters, digits and dashes), and nothing else under `/payroll`.
final _myPayslipPath = RegExp(r'^/payroll/me/payslips(?:/[A-Za-z0-9-]{8,64})?$');

bool isMyPayslipRoute(String path) => _myPayslipPath.hasMatch(path);

/// Adds the child a notification is about to its route. Only the live bus uses it: the server sends
/// `data: { route: '/transport/live', studentId }` and the screen must open for that child
/// (`/transport/live?studentId=<uuid>`). Any other route, and a missing or odd-looking id, pass through unchanged.
String? withStudentContext(String? route, String? studentId) {
  if (route == null) return null;
  final path = Uri.tryParse(route)?.path;
  if (path != busLiveRoute) return route;
  if (studentId == null || !_idPattern.hasMatch(studentId)) return busLiveRoute;
  return '$busLiveRoute?studentId=${Uri.encodeQueryComponent(studentId)}';
}
