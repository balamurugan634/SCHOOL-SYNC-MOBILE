import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync/core/config/env.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/data/models/bus.dart';
import 'package:schoolsync/features/bus/live_map.dart';

import 'support/bus_support.dart';
import 'support/fonts.dart';

BusMapData _data({double lat = 11.0035, double lng = 76.977, bool stale = false}) {
  final live = BusLive.fromJson(busLiveJson());
  return BusMapData(
    stops: live.stops,
    bus: BusPosition(lat: lat, lng: lng, recordedAt: busNow, ageSeconds: 2, stale: stale),
    busStale: stale,
    myStopId: 's5',
  );
}

/// A tile source that always fails, like a dead tile server.
class _DeadTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) => _FailingImage(coordinates.toString());
}

class _FailingImage extends ImageProvider<_FailingImage> {
  _FailingImage(this.key);
  final String key;

  @override
  Future<_FailingImage> obtainKey(ImageConfiguration configuration) async => this;

  @override
  ImageStreamCompleter loadImage(_FailingImage key, ImageDecoderCallback decode) => OneFrameImageStreamCompleter(Future<ImageInfo>.error(StateError('tile server down')));

  @override
  bool operator ==(Object other) => other is _FailingImage && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

Widget _host(ValueNotifier<BusMapData> data, {bool reduceMotion = false, Brightness brightness = Brightness.light, double scale = 1, TileProvider? tiles}) => MaterialApp(
  theme: buildTheme(kDefaultBrand, brightness),
  home: MediaQuery(
    data: MediaQueryData(size: const Size(360, 800), disableAnimations: reduceMotion, textScaler: TextScaler.linear(scale)),
    child: Scaffold(
      body: ValueListenableBuilder<BusMapData>(valueListenable: data, builder: (_, d, _) => Padding(padding: const EdgeInsets.all(16), child: BusMap(data: d, tileProvider: tiles))),
    ),
  ),
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
  });

  test('the tile source is the OSM default unless MAP_TILE_URL is set, and it is https', () {
    expect(Env.mapTileUrl, 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
    expect(Env.mapTileUrl, contains('{z}/{x}/{y}'));
    expect(Env.mapUserAgentPackage, isNotEmpty);
    expect(Env.mapAttribution, isNotEmpty);
  });

  testWidgets('draws the bus, the child\'s stop and the stops, with the attribution and a 48 dp recentre button', (tester) async {
    final data = ValueNotifier(_data());
    await tester.pumpWidget(_host(data));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.directions_bus_rounded), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget, reason: 'the child\'s own stop');
    expect(find.textContaining('OpenStreetMap'), findsWidgets, reason: 'attribution');
    expect(tester.getSize(find.byTooltip('Show the whole route')).shortestSide, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel(RegExp('Map of the bus route')), findsOneWidget, reason: 'one label for the map, the stop list has the details');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('tiles that cannot load degrade to a message; the markers stay', (tester) async {
    final data = ValueNotifier(_data());
    await tester.pumpWidget(_host(data, tiles: _DeadTiles()));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('map picture is not loading'), findsOneWidget);
    expect(find.byIcon(Icons.directions_bus_rounded), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  Future<(Offset, Offset, Offset)> move(WidgetTester tester, {required bool reduceMotion}) async {
    final data = ValueNotifier(_data());
    await tester.pumpWidget(_host(data, reduceMotion: reduceMotion));
    await tester.pump(const Duration(seconds: 2));
    final before = tester.getCenter(find.byIcon(Icons.directions_bus_rounded));
    data.value = _data(lat: 11.0075, lng: 76.9735);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final mid = tester.getCenter(find.byIcon(Icons.directions_bus_rounded));
    await tester.pump(const Duration(seconds: 2));
    final after = tester.getCenter(find.byIcon(Icons.directions_bus_rounded));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    return (before, mid, after);
  }

  testWidgets('the bus glides to its new fix', (tester) async {
    final (before, mid, after) = await move(tester, reduceMotion: false);
    expect(after, isNot(before), reason: 'it moved');
    expect(mid, isNot(after), reason: 'still on its way after 250 ms');
    expect(mid, isNot(before), reason: 'and already moving');
  });

  testWidgets('with reduced motion the bus jumps, it does not animate', (tester) async {
    final (before, mid, after) = await move(tester, reduceMotion: true);
    expect(after, isNot(before));
    expect(mid, after, reason: 'no in-between positions');
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('light and dark, stale and live, at ${(scale * 100).round()}% text', (tester) async {
      for (final b in [Brightness.light, Brightness.dark]) {
        for (final stale in [false, true]) {
          final data = ValueNotifier(_data(stale: stale));
          await tester.pumpWidget(_host(data, brightness: b, scale: scale));
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byIcon(Icons.directions_bus_rounded), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
