// lib/core/services/route_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class RouteResult {
  final List<LatLng> points;
  final double distanceKm;
  final double durationMinutes;

  const RouteResult({
    required this.points,
    required this.distanceKm,
    required this.durationMinutes,
  });
}

/// Returns true if a LatLng is safe to feed into FlutterMap.
bool _isFiniteLatLng(LatLng p) {
  return p.latitude.isFinite &&
      p.longitude.isFinite &&
      p.latitude >= -90 &&
      p.latitude <= 90 &&
      p.longitude >= -180 &&
      p.longitude <= 180 &&
      !(p.latitude == 0 && p.longitude == 0);
}

class RouteService {
  RouteService._();

  /// Public OSRM demo server. For production, self-host OSRM and point this
  /// to your own instance. No API key required.
  static const String _osrmBase = 'https://router.project-osrm.org';

  static final Map<String, RouteResult> _cache = {};

  static Future<RouteResult?> getRoute({
    required LatLng origin,
    required LatLng destination,
  }) async {
    // ── Reject invalid inputs immediately ───────────────────────────
    if (!_isFiniteLatLng(origin) || !_isFiniteLatLng(destination)) {
      print(
        '[RouteService] invalid input => '
        'origin=(${origin.latitude}, ${origin.longitude}) '
        'dest=(${destination.latitude}, ${destination.longitude})',
      );
      return null;
    }

    final key = _cacheKey(origin, destination);
    if (_cache.containsKey(key)) {
      print('[RouteService] cache hit => $key');
      return _cache[key];
    }

    print(
      '[RouteService] fetching => '
      'origin=(${origin.latitude}, ${origin.longitude}) '
      'dest=(${destination.latitude}, ${destination.longitude})',
    );

    // OSRM expects lng,lat pairs (note reversed order).
    final url = '$_osrmBase/route/v1/driving/'
        '${origin.longitude.toStringAsFixed(6)},${origin.latitude.toStringAsFixed(6)};'
        '${destination.longitude.toStringAsFixed(6)},${destination.latitude.toStringAsFixed(6)}'
        '?overview=full&geometries=geojson&steps=false&alternatives=false';

    try {
      final res = await http.get(Uri.parse(url)).timeout(
        const Duration(seconds: 15),
      );

      if (res.statusCode != 200) {
        print('[RouteService] HTTP ${res.statusCode} body=${res.body}');
        return null;
      }

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final code = data['code']?.toString();
      if (code != 'Ok') {
        print('[RouteService] OSRM code=$code msg=${data['message']}');
        return null;
      }

      final routes = data['routes'] as List?;
      if (routes == null || routes.isEmpty) {
        print('[RouteService] no routes returned');
        return null;
      }

      final route = routes[0] as Map<String, dynamic>;
      final distanceM = (route['distance'] as num?)?.toDouble() ?? 0.0;
      final durationS = (route['duration'] as num?)?.toDouble() ?? 0.0;

      final geometry = route['geometry'] as Map<String, dynamic>?;
      final coords = geometry?['coordinates'] as List?;
      if (coords == null || coords.isEmpty) {
        print('[RouteService] geometry empty');
        return null;
      }

      final points = <LatLng>[];
      for (final c in coords) {
        if (c is List && c.length == 2) {
          final lng = (c[0] as num).toDouble();
          final lat = (c[1] as num).toDouble();
          final p = LatLng(lat, lng);
          if (_isFiniteLatLng(p)) points.add(p);
        }
      }

      if (points.length < 2) {
        print('[RouteService] not enough valid points (${points.length})');
        return null;
      }

      final result = RouteResult(
        points: points,
        distanceKm: distanceM / 1000.0,
        durationMinutes: durationS / 60.0,
      );

      _cache[key] = result;

      print(
        '[RouteService] OK => ${points.length} pts, '
        '${result.distanceKm.toStringAsFixed(2)} km, '
        '${result.durationMinutes.toStringAsFixed(0)} min',
      );

      return result;
    } catch (e, st) {
      print('[RouteService] error => $e');
      print(st);
      return null;
    }
  }

  static String _cacheKey(LatLng a, LatLng b) {
    return '${a.latitude.toStringAsFixed(5)},${a.longitude.toStringAsFixed(5)}_'
        '${b.latitude.toStringAsFixed(5)},${b.longitude.toStringAsFixed(5)}';
  }

  static void clearCache() => _cache.clear();
}
