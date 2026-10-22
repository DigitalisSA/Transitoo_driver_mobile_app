// lib/core/services/driver_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';
import 'device_service.dart';

class DriverService {
  DriverService._();

  static Future<Map<String, dynamic>> registerDevice({
    required String driverId,
    required String token,
  }) async {
    final deviceInfo = await DeviceService.getDeviceInfo();

    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.driverDeviceEndpoint(driverId)),
            headers: {
              'accept': 'application/json',
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(deviceInfo),
          )
          .timeout(ApiConstants.requestTimeout);

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200 || response.statusCode == 201) {
        return {'success': true, 'data': body};
      }
      print('DriverService.registerDevice: ${response.statusCode} - ${response.body}');

      return {
        'success': false,
        'message':
            body is Map<String, dynamic>
                ? (body['message'] ?? 'Failed to register device')
                : 'Failed to register device',
      };
    } catch (e) {
      print('DriverService.registerDevice error: $e');
      return {'success': false, 'message': 'Device registration error: $e'};

    }
  }

  static Future<Map<String, dynamic>> updateOnlineStatus({
    required String driverId,
    required String token,
    required bool isOnline,
  }) async {
    try {
      final response = await http
          .patch(
            Uri.parse(ApiConstants.driverOnlineStatusEndpoint(driverId)),
            headers: {
              'accept': 'application/json',
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'is_online': isOnline}),
          )
          .timeout(const Duration(seconds: 10));

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200) {
        return {'success': true, 'data': body};
      }

      return {
        'success': false,
        'message':
            body is Map<String, dynamic>
                ? (body['message'] ?? 'Failed to update status')
                : 'Failed to update status',
      };
    } catch (e) {
      return {'success': false, 'message': 'Online status error: $e'};
    }
  }

    /// GET /api/drivers/data_devices?profile_id=...
  static Future<Map<String, dynamic>?> fetchDeviceStatus({
    required String driverId,
    required String token,
  }) async {
    try {
      final uri = Uri.parse(
        '${ApiConstants.driverbaseUrl}/api/drivers/data_devices'
        '?profile_id=$driverId&page=1&limit=10',
      );
      final response = await http.get(
        uri,
        headers: {
          'accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      final list = body['data'];
      if (list is List && list.isNotEmpty) {
        return Map<String, dynamic>.from(list.first as Map);
      }
      return null;
    } catch (e) {
      print('[DriverService] fetchDeviceStatus error: $e');
      return null;
    }
  }

  static Future<Map<String, dynamic>> updateAvailabilityStatus({
    required String driverId,
    required String token,
    required String availabilityStatus,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.driverAvailabilityEndpoint(driverId)),
            headers: {
              'accept': 'application/json',
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'availability_status': availabilityStatus}),
          )
          .timeout(const Duration(seconds: 10));

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200) {
        return {'success': true, 'data': body};
      }

      return {
        'success': false,
        'message':
            body is Map<String, dynamic>
                ? (body['message'] ?? 'Failed to update availability')
                : 'Failed to update availability',
      };
    } catch (e) {
      return {'success': false, 'message': 'Availability status error: $e'};
    }
  }

    // ═══════════════════════════════════════════════════════
  // DISPATCH ACCEPT (TDS)
  // Claims a dispatch offer on behalf of the driver.
  // ⚠️ profile_id = DRIVER id (never the order id); order_id in body.
  // ═══════════════════════════════════════════════════════
  static Future<Map<String, dynamic>> acceptDispatch({
    required String orderId,
    required String profileId,
    required double amount,
    required String token,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.dispatchAcceptEndpoint),
            headers: {
              'accept': 'application/json',
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'order_id': orderId,
              'profile_id': profileId, // ← DRIVER id
              // Send as int when whole (matches the API example: 15000)
              'amount':
                  amount == amount.roundToDouble() ? amount.round() : amount,
            }),
          )
          .timeout(ApiConstants.requestTimeout);

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200 || response.statusCode == 201) {
        return {'success': true, 'data': body};
      }

      print(
        'DriverService.acceptDispatch: ${response.statusCode} - ${response.body}',
      );
      return {
        'success': false,
        'message':
            body is Map<String, dynamic>
                ? (body['message'] ?? 'Failed to accept the request')
                : 'Failed to accept the request',
      };
    } catch (e) {
      print('DriverService.acceptDispatch error: $e');
      return {'success': false, 'message': 'Could not accept the request: $e'};
    }
  }
}
