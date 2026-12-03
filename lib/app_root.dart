import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'app.dart';
import 'core/app_reset.dart';

/// The root of the running app: one [ProviderScope] that can be replaced.
///
/// [appResetProvider] disposes the whole scope (every provider, the router, the live-sync socket) and builds a new one that starts
/// again from the saved session. That is how a switch to another child of the family guarantees a clean slate.
class AppRoot extends StatefulWidget {
  const AppRoot({super.key, this.overrides = const [], this.child = const SchoolSyncApp()});

  /// Overrides every scope gets (preferences and device facts, which are read once at start).
  final List<Override> overrides;
  final Widget child;

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> {
  int _epoch = 0;
  String? _openRoute;

  void _reset({String? openRoute}) {
    if (!mounted) return;
    setState(() {
      _epoch++;
      _openRoute = openRoute;
    });
  }

  @override
  Widget build(BuildContext context) => ProviderScope(
    key: ValueKey<int>(_epoch),
    // Riverpod 3 retries failed providers automatically; our repositories handle retry explicitly.
    retry: (retryCount, error) => null,
    overrides: [
      ...widget.overrides,
      appResetProvider.overrideWithValue(_reset),
      if (_epoch > 0) restartedProvider.overrideWithValue(true),
      bootRouteProvider.overrideWithValue(_openRoute),
    ],
    child: widget.child,
  );
}
