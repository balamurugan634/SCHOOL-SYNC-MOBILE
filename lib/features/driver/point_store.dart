import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../data/json.dart';
import '../../data/models/bus.dart';
import 'trip_uploader.dart';

/// The offline queue as a small JSON file in the app's private cache folder (not backed up, not visible to other apps).
/// It exists only while points are waiting to be sent and is deleted when the trip ends, on sign-out and once everything is sent.
class FilePointStore implements PointStore {
  FilePointStore({Future<Directory> Function()? directory}) : _directory = directory ?? getApplicationCacheDirectory;
  final Future<Directory> Function() _directory;

  Future<File> _file() async => File('${(await _directory()).path}/bus_points.json');

  @override
  Future<List<TripPoint>> load(String tripId) async {
    try {
      final f = await _file();
      if (!await f.exists()) return const [];
      final j = jsonMap(jsonDecode(await f.readAsString()));
      if (j['tripId'] != tripId) {
        await f.delete();
        return const [];
      }
      return [for (final p in (j['points'] as List? ?? const [])) ?TripPoint.fromWire(p)];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> save(String tripId, List<TripPoint> points) async {
    final f = await _file();
    await f.writeAsString(jsonEncode({'tripId': tripId, 'points': [for (final p in points) p.toWire()]}), flush: true);
  }

  @override
  Future<void> clear() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
