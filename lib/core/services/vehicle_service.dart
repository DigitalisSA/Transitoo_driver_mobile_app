// lib/core/services/vehicle_service.dart
// Vehicle API service. Fetches the driver's assigned vehicle by ID.
// ADDED: SharedPreferences caching to reduce backend requests.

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

  // ═══════════════════════════════════════════════════════════
  // Cache helpers
  // ═══════════════════════════════════════════════════════════

  /// Cache raw JSON response from /api/vehicules/{id}
  static Future<void> _cacheVehicleJson(String jsonString) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_vehicleCacheKey, jsonString);
    await prefs.setInt(
      _vehicleCacheTimeKey,
      DateTime.now().millisecondsSinceEpoch,
    );
    print('[VehicleService] Vehicle cached');
  }

  /// Load cached vehicle model (null if none or corrupt)
  static Future<VehicleModel?> getCachedVehicle() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_vehicleCacheKey);
    if (json == null || json.isEmpty) return null;

    try {
      return VehicleModel.fromJson(jsonDecode(json));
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

  /// Clear cache (e.g. on logout or unassignment)
  static Future<void> clearVehicleCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_vehicleCacheKey);
    await prefs.remove(_vehicleCacheTimeKey);
    print('[VehicleService] Cache cleared');
  }

  // ═══════════════════════════════════════════════════════════
  // API calls
  // ═══════════════════════════════════════════════════════════

  /// GET /api/drivers/assignments?profile_id={driverId}
  static Future<Map<String, dynamic>> getDriverAssignments(String driverId) async {
    final token = await AuthService.getToken();

    try {
      final response = await http
          .get(
            Uri.parse(ApiConstants.driverAssignmentsEndpoint(driverId)),
            headers: {
              'accept': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
          )
          .timeout(ApiConstants.requestTimeout);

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

  /// GET /api/vehicules/{vehicleId}
  static Future<Map<String, dynamic>> getVehicleById(int vehicleId) async {
    final token = await AuthService.getToken();

    try {
      final response = await http
          .get(
            Uri.parse(ApiConstants.vehicleEndpoint(vehicleId.toString())),
            headers: {
              'accept': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
          )
          .timeout(ApiConstants.requestTimeout);

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200) {
        // Cache raw JSON before parsing so we don't need VehicleModel.toJson()
        await _cacheVehicleJson(response.body);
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