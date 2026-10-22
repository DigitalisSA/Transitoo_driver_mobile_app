// lib/core/services/vehicle_service.dart
// Vehicle API service. Fetches the driver's assigned vehicle by ID.
// FIX: Cache is scoped to driver_id so switching accounts never shows
//      another driver's vehicle. Cache is validated against current driver.

import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_constants.dart';
import '../models/vehicle_model.dart';
import 'auth_service.dart';

class VehicleService {
  VehicleService._();

  static const String _vehicleCacheKey = 'cached_vehicle_json';
  static const String _vehicleCacheTimeKey = 'cached_vehicle_time';
  // ── FIX: store which driver the cache belongs to ──
  static const String _vehicleCacheDriverKey = 'cached_vehicle_driver_id';

  // ═══════════════════════════════════════════════════════════
  // Cache helpers
  // ═══════════════════════════════════════════════════════════

  /// Cache raw JSON from /api/vehicules/{id}, tagged with [driverId].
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

  /// Load cached vehicle ONLY if it belongs to [driverId].
  /// Returns null if missing, corrupt, or owned by a different driver.
  static Future<VehicleModel?> getCachedVehicle({String? driverId}) async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_vehicleCacheKey);
    if (json == null || json.isEmpty) return null;

    // ── FIX: reject cache from another driver ──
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

  /// How old is the cache?
  static Future<Duration?> getCacheAge() async {
    final prefs = await SharedPreferences.getInstance();
    final timestamp = prefs.getInt(_vehicleCacheTimeKey);
    if (timestamp == null) return null;
    return DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(timestamp),
    );
  }

  /// Clear cache (logout, unassignment, driver switch).
  static Future<void> clearVehicleCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_vehicleCacheKey);
    await prefs.remove(_vehicleCacheTimeKey);
    await prefs.remove(_vehicleCacheDriverKey);
    print('[VehicleService] Cache cleared');
  }

  // ═══════════════════════════════════════════════════════════
  // API calls
  // ═══════════════════════════════════════════════════════════

  /// GET /api/drivers/assignments?profile_id={driverId}
  ///
  /// Supports both shapes:
  ///  A) { success, type: "ACTIVE_ASSIGNMENT", data: { vehicule_id, ... } }
  ///  B) { success, data: [ { vehicule_id, is_active, ... }, ... ] }
  static Future<Map<String, dynamic>> getDriverAssignments(
    String driverId,
  ) async {
    final token = await AuthService.getToken();
    final uri = Uri.parse(ApiConstants.driverAssignmentsEndpoint(driverId));

    print('[VehicleService] GET assignments profile_id=$driverId');
    print('[VehicleService] URL: $uri');

    try {
      final response = await http
          .get(
            uri,
            headers: {
              'accept': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
          )
          .timeout(ApiConstants.requestTimeout);

      print('[VehicleService] Assignments status: ${response.statusCode}');
      print('[VehicleService] Assignments body: ${response.body}');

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
  /// [driverId] is required so the cache is tagged correctly.
  static Future<Map<String, dynamic>> getVehicleById(
    int vehicleId, {
    required String driverId,
  }) async {
    final token = await AuthService.getToken();
    final uri = Uri.parse(ApiConstants.vehicleEndpoint(vehicleId.toString()));

    print('[VehicleService] GET vehicle id=$vehicleId for driver=$driverId');
    print('[VehicleService] URL: $uri');

    try {
      final response = await http
          .get(
            uri,
            headers: {
              'accept': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
          )
          .timeout(ApiConstants.requestTimeout);

      print('[VehicleService] Vehicle status: ${response.statusCode}');

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200) {
        // Cache tagged with this driver
        await _cacheVehicleJson(response.body, driverId: driverId);
        final vehicle = VehicleModel.fromJson(body);
        print(
          '[VehicleService] Loaded vehicle id=${vehicle.id} '
          'name=${vehicle.displayName} plate=${vehicle.immatriculation}',
        );
        return {'success': true, 'data': vehicle};
      }

      print('[VehicleService] Vehicle error body: ${response.body}');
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