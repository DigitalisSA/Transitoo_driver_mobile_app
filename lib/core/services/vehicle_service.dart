// lib/core/services/vehicle_service.dart
// Vehicle API service. Fetches the driver's assigned vehicle by ID.
// FIX: Cache is scoped to driver_id so switching accounts never shows
//      another driver's vehicle. Cache is validated against current driver.
// NEW: Assignment check is ALSO cached — including the NEGATIVE result
//      ("no vehicle assigned"), so unassigned drivers don't hit TDS on
//      every screen visit. TTL: assigned 3 min, unassigned 60 s.
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_constants.dart';
import '../models/vehicle_model.dart';
import 'auth_service.dart';

/// Result of the assignment check. [fromCache] tells the caller whether
/// the backend was actually contacted.
class AssignmentStatus {
  final bool hasVehicle;
  final int? vehiculeId;
  final bool fromCache;
  const AssignmentStatus({
    required this.hasVehicle,
    this.vehiculeId,
    required this.fromCache,
  });
}

class VehicleService {
  VehicleService._();

  static const String _vehicleCacheKey = 'cached_vehicle_json';
  static const String _vehicleCacheTimeKey = 'cached_vehicle_time';
  static const String _vehicleCacheDriverKey = 'cached_vehicle_driver_id';

  // ── NEW: assignment cache keys (per driver) ──
  static const String _assignHasPrefix = 'assign_cache_has_';
  static const String _assignVidPrefix = 'assign_cache_vid_';
  static const String _assignTimePrefix = 'assign_cache_time_';

  static const Duration assignPositiveMaxAge = Duration(minutes: 3);
  static const Duration assignNegativeMaxAge = Duration(seconds: 60);

  // ═══════════════════════════════════════════════════════════
  // Vehicle cache helpers (unchanged)
  // ═══════════════════════════════════════════════════════════
  static Future<void> _cacheVehicleJson(
    String jsonString, {
    required String driverId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_vehicleCacheKey, jsonString);
    await prefs.setString(_vehicleCacheDriverKey, driverId);
    await prefs.setInt(
      _vehicleCacheTimeKey,
      DateTime.now().millisecondsSinceEpoch,
    );
    print('[VehicleService] Vehicle cached for driver=$driverId');
  }

  static Future<VehicleModel?> getCachedVehicle({String? driverId}) async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_vehicleCacheKey);
    if (json == null || json.isEmpty) return null;

    final cachedDriverId = prefs.getString(_vehicleCacheDriverKey);
    if (driverId != null &&
        driverId.isNotEmpty &&
        cachedDriverId != null &&
        cachedDriverId != driverId) {
      print(
        '[VehicleService] Cache belongs to driver=$cachedDriverId, '
        'current=$driverId — discarding',
      );
      await clearVehicleCache();
      return null;
    }
    try {
      final model = VehicleModel.fromJson(jsonDecode(json));
      print(
        '[VehicleService] Cache hit: vehicle id=${model.id} '
        'name=${model.displayName} driver=$cachedDriverId',
      );
      return model;
    } catch (e) {
      print('[VehicleService] Failed to parse cached vehicle: $e');
      return null;
    }
  }

  static Future<Duration?> getCacheAge() async {
    final prefs = await SharedPreferences.getInstance();
    final timestamp = prefs.getInt(_vehicleCacheTimeKey);
    if (timestamp == null) return null;
    return DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(timestamp),
    );
  }

  /// Clears VEHICLE data only. The assignment cache is separate on purpose:
  /// the "no vehicle assigned" result must survive this call.
  static Future<void> clearVehicleCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_vehicleCacheKey);
    await prefs.remove(_vehicleCacheTimeKey);
    await prefs.remove(_vehicleCacheDriverKey);
    print('[VehicleService] Vehicle cache cleared');
  }

  // ═══════════════════════════════════════════════════════════
  // NEW: cached assignment check
  // ═══════════════════════════════════════════════════════════
  /// Cache-first assignment check.
  /// - Fresh cache hit → returned WITHOUT any network call.
  /// - [forceRefresh] → always hits TDS (used by the home-screen ping
  ///   and pull-to-refresh).
  /// - Network failure → falls back to ANY cached entry (even stale).
  /// - Returns null ONLY when the backend is unreachable AND nothing
  ///   was ever cached → callers must show a connection error, NOT
  ///   "no vehicle assigned".
  static Future<AssignmentStatus?> checkAssignment(
    String driverId, {
    bool forceRefresh = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();

    if (!forceRefresh) {
      final cached = _readAssignment(prefs, driverId);
      if (cached != null) {
        print(
          '[VehicleService] Assignment cache hit: '
          'has=${cached.hasVehicle} vid=${cached.vehiculeId}',
        );
        return cached;
      }
    }

    final result = await getDriverAssignments(driverId);
    if (result['success'] != true) {
      print('[VehicleService] Assignment check failed — stale fallback');
      return _readAssignment(prefs, driverId, ignoreTtl: true);
    }

    final body = result['data'];
    int? vid;
    if (body is Map<String, dynamic>) {
      vid = extractVehiculeId(body);
    }
    final has = vid != null;

    await prefs.setBool('$_assignHasPrefix$driverId', has);
    if (has) {
      await prefs.setInt('$_assignVidPrefix$driverId', vid!);
    } else {
      await prefs.remove('$_assignVidPrefix$driverId');
    }
    await prefs.setInt(
      '$_assignTimePrefix$driverId',
      DateTime.now().millisecondsSinceEpoch,
    );
    print('[VehicleService] Assignment cached: has=$has vid=$vid');
    return AssignmentStatus(hasVehicle: has, vehiculeId: vid, fromCache: false);
  }

  static AssignmentStatus? _readAssignment(
    SharedPreferences prefs,
    String driverId, {
    bool ignoreTtl = false,
  }) {
    final has = prefs.getBool('$_assignHasPrefix$driverId');
    final ts = prefs.getInt('$_assignTimePrefix$driverId');
    if (has == null || ts == null) return null;

    final age = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(ts),
    );
    final maxAge = has ? assignPositiveMaxAge : assignNegativeMaxAge;
    if (!ignoreTtl && age > maxAge) return null;

    final vid = has ? prefs.getInt('$_assignVidPrefix$driverId') : null;
    if (has && vid == null) return null;
    return AssignmentStatus(hasVehicle: has, vehiculeId: vid, fromCache: true);
  }

  static Future<void> invalidateAssignmentCache(String driverId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_assignHasPrefix$driverId');
    await prefs.remove('$_assignVidPrefix$driverId');
    await prefs.remove('$_assignTimePrefix$driverId');
    print('[VehicleService] Assignment cache invalidated for $driverId');
  }

  // ═══════════════════════════════════════════════════════════
  // API calls (unchanged)
  // ═══════════════════════════════════════════════════════════
  /// GET /api/drivers/assignments?profile_id={driverId}
  static Future<Map<String, dynamic>> getDriverAssignments(
    String driverId,
  ) async {
    final token = await AuthService.getToken();
    final uri = Uri.parse(ApiConstants.driverAssignmentsEndpoint(driverId));
    print('[VehicleService] GET assignments profile_id=$driverId');
    try {
      final response = await http.get(
        uri,
        headers: {
          'accept': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      ).timeout(ApiConstants.requestTimeout);
      print('[VehicleService] Assignments status: ${response.statusCode}');
      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};
      if (response.statusCode == 200) {
        return {'success': true, 'data': body};
      }
      return {
        'success': false,
        'message': body is Map<String, dynamic>
            ? (body['message'] ?? 'Failed to load assignments')
            : 'Failed to load assignments',
      };
    } catch (e) {
      print('[VehicleService] getDriverAssignments error: $e');
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// Extract vehicule_id from either response shape. Returns null if none.
  static int? extractVehiculeId(Map<String, dynamic> body) {
    // Shape A: type + nested data object
    final type = body['type']?.toString();
    if (type == 'ACTIVE_ASSIGNMENT' && body['data'] is Map<String, dynamic>) {
      final data = body['data'] as Map<String, dynamic>;
      final id = data['vehicule_id'] ?? data['vehicle_id'];
      if (id is int) return id;
      if (id is String) return int.tryParse(id);
      if (id is num) return id.toInt();
    }
    // Shape B: data is a list of assignments — pick first active
    final raw = body['data'];
    if (raw is List && raw.isNotEmpty) {
      for (final item in raw) {
        if (item is! Map<String, dynamic>) continue;
        final active = item['is_active'] == true ||
            item['is_active'] == 1 ||
            item['is_active'] == 'true';
        if (!active && item.containsKey('is_active')) continue;
        final id = item['vehicule_id'] ?? item['vehicle_id'];
        if (id is int) return id;
        if (id is String) return int.tryParse(id);
        if (id is num) return id.toInt();
      }
    }
    // Shape C: data is a single map without type
    if (raw is Map<String, dynamic>) {
      final id = raw['vehicule_id'] ?? raw['vehicle_id'];
      if (id is int) return id;
      if (id is String) return int.tryParse(id);
      if (id is num) return id.toInt();
    }
    return null;
  }

  /// GET /api/vehicules/{vehicleId}
  static Future<Map<String, dynamic>> getVehicleById(
    int vehicleId, {
    required String driverId,
  }) async {
    final token = await AuthService.getToken();
    final uri = Uri.parse(ApiConstants.vehicleEndpoint(vehicleId.toString()));
    print('[VehicleService] GET vehicle id=$vehicleId for driver=$driverId');
    try {
      final response = await http.get(
        uri,
        headers: {
          'accept': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      ).timeout(ApiConstants.requestTimeout);
      print('[VehicleService] Vehicle status: ${response.statusCode}');
      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};
      if (response.statusCode == 200) {
        await _cacheVehicleJson(response.body, driverId: driverId);
        final vehicle = VehicleModel.fromJson(body);
        return {'success': true, 'data': vehicle};
      }
      return {
        'success': false,
        'message': body is Map<String, dynamic>
            ? (body['message'] ?? 'Failed to load vehicle')
            : 'Failed to load vehicle',
      };
    } catch (e) {
      print('[VehicleService] getVehicleById error: $e');
      return {'success': false, 'message': 'Network error: $e'};
    }
  }
}