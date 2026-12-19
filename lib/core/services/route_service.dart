// lib/core/services/route_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class RouteResult {
  final List<LatLng> points;
  final double distanceKm;
  final double durationMinutes;
  final List<RouteStep> steps;
  const RouteResult({
    required this.points,
    required this.distanceKm,
    required this.durationMinutes,
    this.steps = const [],
  });
}

/// A single maneuver in the route (turn, merge, arrive, etc.)
class RouteStep {
  final String instruction;
  final String maneuverType;
  final String? maneuverModifier;
  final String? roadName;
  final double distanceMeters;
  final double durationSeconds;
  final LatLng location;

  const RouteStep({
    required this.instruction,
    required this.maneuverType,
    this.maneuverModifier,
    this.roadName,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.location,
  });

  @override
  String toString() =>
      'RouteStep($maneuverType: $instruction, ${distanceMeters.toStringAsFixed(0)}m, road=$roadName)';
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
    // steps=true → returns turn-by-turn instructions for voice navigation.
    final url = '$_osrmBase/route/v1/driving/'
        '${origin.longitude.toStringAsFixed(6)},${origin.latitude.toStringAsFixed(6)};'
        '${destination.longitude.toStringAsFixed(6)},${destination.latitude.toStringAsFixed(6)}'
        '?overview=full&geometries=geojson&steps=true&alternatives=false';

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

      // ── Parse turn-by-turn steps for voice navigation ──
      final steps = <RouteStep>[];
      final legs = route['legs'] as List?;
      if (legs != null) {
        for (final leg in legs) {
          if (leg is! Map<String, dynamic>) continue;
          final legSteps = leg['steps'] as List?;
          if (legSteps == null) continue;
          for (final s in legSteps) {
            if (s is! Map<String, dynamic>) continue;
            final maneuver = s['maneuver'] as Map<String, dynamic>? ?? {};
            final loc = maneuver['location'];
            LatLng? stepLoc;
            if (loc is List && loc.length == 2) {
              final lng = (loc[0] as num).toDouble();
              final lat = (loc[1] as num).toDouble();
              if (_isFiniteLatLng(LatLng(lat, lng))) {
                stepLoc = LatLng(lat, lng);
              }
            }
            if (stepLoc == null) continue;

            final instruction = _buildInstruction(s, maneuver);
            steps.add(RouteStep(
              instruction: instruction,
              maneuverType: maneuver['type']?.toString() ?? 'turn',
              maneuverModifier: maneuver['modifier']?.toString(),
              roadName: s['name']?.toString(),
              distanceMeters:
                  (s['distance'] as num?)?.toDouble() ?? 0.0,
              durationSeconds:
                  (s['duration'] as num?)?.toDouble() ?? 0.0,
              location: stepLoc,
            ));
          }
        }
      }

      final result = RouteResult(
        points: points,
        distanceKm: distanceM / 1000.0,
        durationMinutes: durationS / 60.0,
        steps: steps,
      );
      _cache[key] = result;

      print(
        '[RouteService] OK => ${points.length} pts, '
        '${result.distanceKm.toStringAsFixed(2)} km, '
        '${result.durationMinutes.toStringAsFixed(0)} min, '
        '${steps.length} voice steps',
      );
      return result;
    } catch (e, st) {
      print('[RouteService] error => $e');
      print(st);
      return null;
    }
  }

  /// Builds a human-readable instruction from an OSRM step.
  /// Falls back to OSRM's own instruction if present.
  static String _buildInstruction(
    Map<String, dynamic> step,
    Map<String, dynamic> maneuver,
  ) {
    final type = maneuver['type']?.toString() ?? '';
    final modifier = maneuver['modifier']?.toString() ?? '';
    final road = step['name']?.toString() ?? '';

    switch (type) {
      case 'depart':
        return road.isNotEmpty ? 'Head towards $road' : 'Start route';
      case 'arrive':
        return 'You have arrived at your destination';
      case 'turn':
        final dir = _modifierToDirection(modifier);
        return road.isNotEmpty
            ? 'Turn $dir onto $road'
            : 'Turn $dir';
      case 'continue':
        return road.isNotEmpty
            ? 'Continue onto $road'
            : 'Continue straight';
      case 'roundabout':
      case 'rotary':
        final exit = maneuver['exit']?.toString() ?? '';
        return exit.isNotEmpty
            ? 'At the roundabout, take exit $exit'
            : 'At the roundabout, follow the signs';
      case 'merge':
        final dir = _modifierToDirection(modifier);
        return 'Merge $dir';
      case 'fork':
        final dir = _modifierToDirection(modifier);
        return 'At the fork, take the $dir route';
      case 'off ramp':
      case 'on ramp':
        final dir = _modifierToDirection(modifier);
        return 'Take the ramp $dir';
      case 'end of road':
        final dir = _modifierToDirection(modifier);
        return road.isNotEmpty
            ? 'Turn $dir onto $road'
            : 'Turn $dir at the end of the road';
      case 'new name':
        return road.isNotEmpty ? 'Continue on $road' : 'Continue';
      case 'notification':
        return road.isNotEmpty ? 'Continue on $road' : 'Continue';
      default:
        if (road.isNotEmpty) return 'Continue on $road';
        return 'Continue';
    }
  }

  static String _modifierToDirection(String modifier) {
    switch (modifier) {
      case 'left':
        return 'left';
      case 'right':
        return 'right';
      case 'sharp left':
        return 'sharp left';
      case 'sharp right':
        return 'sharp right';
      case 'slight left':
        return 'slightly left';
      case 'slight right':
        return 'slightly right';
      case 'straight':
        return 'straight';
      case 'uturn':
        return 'around for a U-turn';
      default:
        return modifier.isNotEmpty ? modifier : 'straight';
    }
  }

  static String _cacheKey(LatLng a, LatLng b) {
    return '${a.latitude.toStringAsFixed(5)},${a.longitude.toStringAsFixed(5)}_'
        '${b.latitude.toStringAsFixed(5)},${b.longitude.toStringAsFixed(5)}';
  }

  static void clearCache() => _cache.clear();
}