import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/env.dart';
import '../../core/design/design.dart';
import '../../data/models/bus.dart';

/// What the map draws: the run's stops (those with coordinates), the bus, and which stop is the child's.
class BusMapData {
  const BusMapData({required this.stops, this.bus, this.busStale = false, this.myStopId});
  final List<LiveStop> stops;
  final BusPosition? bus;
  final bool busStale;
  final String? myStopId;

  List<LiveStop> get drawableStops => [for (final s in stops) if (s.hasLocation) s];
  List<LatLng> get points => [for (final s in drawableStops) LatLng(s.lat!, s.lng!), if (bus != null) LatLng(bus!.lat, bus!.lng)];
  bool get canDraw => points.isNotEmpty;
}

typedef BusMapBuilder = Widget Function(BuildContext context, BusMapData data);

/// The live screen builds its map through this provider; widget tests replace it with a plain box (tiles cannot load there).
final busMapBuilderProvider = Provider<BusMapBuilder>((ref) => (context, data) => BusMap(data: data));

const double busMapHeight = 260;

/// OpenStreetMap-style raster tiles (`MAP_TILE_URL`), the route as a line, the stops as dots, the child's stop highlighted
/// and the bus marker moving smoothly (not at all when the system asks for reduced motion). If tiles cannot load the map
/// says so and the screen below it still has the stop list and the arrival estimate.
class BusMap extends StatefulWidget {
  const BusMap({super.key, required this.data, @visibleForTesting this.tileProvider});
  final BusMapData data;

  /// Only tests pass one (to make tiles fail on purpose); the app uses flutter_map's network provider.
  final TileProvider? tileProvider;

  @override
  State<BusMap> createState() => _BusMapState();
}

class _BusMapState extends State<BusMap> {
  final _controller = MapController();
  int _tileErrors = 0;
  Key _tileKey = UniqueKey();

  CameraFit _fit() => CameraFit.coordinates(coordinates: widget.data.points, padding: const EdgeInsets.fromLTRB(48, 56, 48, 48), maxZoom: 16);

  void _onTileError(TileImage tile, Object error, StackTrace? stackTrace) {
    // Three failed tiles in a row of this view is "the map is not loading"; a single 404 at the edge is not.
    if (!mounted) return;
    if (++_tileErrors == 3) setState(() {});
  }

  void _retryTiles() => setState(() {
    _tileErrors = 0;
    _tileKey = UniqueKey();
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final d = widget.data;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final line = [for (final s in d.drawableStops) LatLng(s.lat!, s.lng!)];
    final failed = _tileErrors >= 3;

    final tiles = TileLayer(
      key: _tileKey,
      tileProvider: widget.tileProvider,
      urlTemplate: Env.mapTileUrl,
      userAgentPackageName: Env.mapUserAgentPackage,
      maxNativeZoom: 19,
      errorTileCallback: _onTileError,
      // Dark mode: dim the bright raster tiles so the map does not glare against the dark UI (the web app does the same).
      tileBuilder: t.dark ? (context, tile, _) => ColorFiltered(colorFilter: const ColorFilter.matrix(_dim), child: tile) : null,
    );

    return Semantics(
      container: true,
      label: 'Map of the bus route. The stop list below has the same information.',
      child: ClipRRect(
        borderRadius: Radii.card,
        child: SizedBox(
          height: busMapHeight,
          child: Stack(
            children: [
              ExcludeSemantics(
                child: FlutterMap(
                  mapController: _controller,
                  options: MapOptions(
                    initialCameraFit: _fit(),
                    backgroundColor: t.sunken,
                    interactionOptions: const InteractionOptions(flags: InteractiveFlag.drag | InteractiveFlag.pinchZoom | InteractiveFlag.doubleTapZoom | InteractiveFlag.flingAnimation),
                  ),
                  children: [
                    tiles,
                    if (line.length > 1)
                      PolylineLayer(polylines: [
                        Polyline(points: line, strokeWidth: 8, color: t.surface.withValues(alpha: .9)),
                        Polyline(points: line, strokeWidth: 4.5, color: t.brand.solid.withValues(alpha: .85), strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                      ]),
                    MarkerLayer(markers: [for (final s in d.drawableStops) _stopMarker(t, s, mine: s.id == d.myStopId || s.isMine)]),
                    if (d.bus != null)
                      TweenAnimationBuilder<LatLng>(
                        tween: LatLngTween(begin: LatLng(d.bus!.lat, d.bus!.lng), end: LatLng(d.bus!.lat, d.bus!.lng)),
                        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 1000),
                        curve: Curves.easeOutCubic,
                        builder: (context, p, _) => MarkerLayer(markers: [Marker(point: p, width: 44, height: 44, child: _BusDot(stale: d.busStale))]),
                      ),
                    RichAttributionWidget(
                      showFlutterMapAttribution: false,
                      attributions: [TextSourceAttribution(Env.mapAttribution, onTap: () => launchUrl(Uri.parse(Env.mapAttributionUrl), mode: LaunchMode.externalApplication))],
                    ),
                  ],
                ),
              ),
              Positioned(
                left: Gaps.sm,
                top: Gaps.sm,
                child: Material(
                  color: t.surface,
                  shape: const CircleBorder(),
                  elevation: t.dark ? 0 : 1,
                  child: IconButton(tooltip: 'Show the whole route', constraints: const BoxConstraints(minWidth: 48, minHeight: 48), onPressed: () => _controller.fitCamera(_fit()), icon: const Icon(Icons.my_location_rounded, size: 22)),
                ),
              ),
              if (failed)
                Positioned(
                  left: Gaps.sm,
                  right: Gaps.sm,
                  bottom: 32,
                  child: Semantics(
                    liveRegion: true,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.sm, Gaps.sm),
                      decoration: BoxDecoration(color: t.warningTint, borderRadius: Radii.field),
                      child: Row(
                        children: [
                          Icon(Icons.map_outlined, size: 18, color: t.warning),
                          const SizedBox(width: Gaps.sm),
                          Expanded(child: Text('The map picture is not loading. The stops and the arrival estimate below still work.', style: context.text.labelMedium?.copyWith(color: t.warning))),
                          TextButton(onPressed: _retryTiles, child: const Text('Retry')),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Marker _stopMarker(SchoolSyncTheme t, LiveStop s, {required bool mine}) {
    if (mine) return Marker(point: LatLng(s.lat!, s.lng!), width: 40, height: 40, child: const _MyStopDot());
    final (fill, ring) = switch (s.status) {
      StopStatus.departed || StopStatus.skipped => (t.textTertiary, t.surface),
      StopStatus.atStop || StopStatus.next => (t.brand.solid, t.surface),
      StopStatus.upcoming => (t.surface, t.brand.solid),
    };
    return Marker(
      point: LatLng(s.lat!, s.lng!),
      width: 18,
      height: 18,
      child: DecoratedBox(
        decoration: BoxDecoration(color: fill, shape: BoxShape.circle, border: Border.all(color: ring, width: 2.5)),
      ),
    );
  }

  /// Multiplies the colour channels by 0.72.
  static const List<double> _dim = [.72, 0, 0, 0, 0, 0, .72, 0, 0, 0, 0, 0, .72, 0, 0, 0, 0, 0, 1, 0];
}

class _BusDot extends StatelessWidget {
  const _BusDot({required this.stale});
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tone = stale ? t.textTertiary : t.brand.solid;
    // A soft halo (static, decorative) around the bus so it reads at a glance on a busy map.
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        Container(width: 44, height: 44, decoration: BoxDecoration(color: tone.withValues(alpha: .18), shape: BoxShape.circle)),
        DecoratedBox(
          decoration: BoxDecoration(color: tone, shape: BoxShape.circle, border: Border.all(color: t.surface, width: 3), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1))]),
          child: SizedBox(width: 34, height: 34, child: Icon(Icons.directions_bus_rounded, size: 20, color: stale ? t.surface : t.brand.onSolid)),
        ),
      ],
    );
  }
}

/// The one vermilion mark on the screen (design.md 2.3): the child's own stop.
class _MyStopDot extends StatelessWidget {
  const _MyStopDot();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle, border: Border.all(color: t.surface, width: 3)),
      child: Icon(Icons.home_rounded, size: 20, color: t.dark ? const Color(0xFF1C1A17) : Colors.white),
    );
  }
}
