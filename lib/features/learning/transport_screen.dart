import 'package:flutter/material.dart';

import '../bus/live_bus_screen.dart';

/// The school bus (students and parents): where the bus is right now with an arrival estimate for the child's stop,
/// the stop timeline, and the static route facts. The live part lives in `lib/features/bus/`.
class TransportScreen extends StatelessWidget {
  const TransportScreen({super.key, this.studentId});

  /// A notification deep link names the child (`/transport/live?studentId=`); parents are switched to that child.
  final String? studentId;

  @override
  Widget build(BuildContext context) => LiveBusScreen(studentId: studentId);
}
