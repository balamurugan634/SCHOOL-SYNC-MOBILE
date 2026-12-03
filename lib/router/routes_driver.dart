import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../data/models/me.dart';
import '../features/driver/driver_home_screen.dart';
import '../features/driver/running_trip_screen.dart';
import '../features/profile/settings_screen.dart';
import '../features/shell/role_nav.dart';
import 'role_module.dart';

/// Paths owned by the driver experience.
abstract final class DriverRoutes {
  static const prefix = '/driver';
  static const tripPattern = '/driver/trip/:tripId';
  static String trip(String tripId) => '/driver/trip/$tripId';
}

/// Driver experience (a staff account whose only transport permission is `transport:drive`): Trips and Account.
/// There is nothing else for a driver: no student data, no dashboards.
final driverModule = RoleModule(
  experience: Experience.driver,
  tabs: [
    TabSpec(
      label: 'Trips',
      icon: Icons.directions_bus_outlined,
      selectedIcon: Icons.directions_bus_rounded,
      title: 'Trips',
      subtitle: 'Your runs for today.',
      kind: TabKind.feature,
      siteFeature: 'transport',
      anyPermission: const ['transport:drive'],
      builder: (_) => const DriverHomeScreen(),
    ),
    TabSpec(
      label: 'Account',
      icon: Icons.person_outline_rounded,
      selectedIcon: Icons.person_rounded,
      title: 'Account',
      subtitle: '',
      kind: TabKind.feature,
      sensitive: true,
      builder: (_) => const SettingsScreen(embedded: true),
    ),
  ],
  routes: <RouteBase>[GoRoute(path: DriverRoutes.tripPattern, builder: (context, state) => RunningTripScreen(tripId: state.pathParameters['tripId']!))],
);
