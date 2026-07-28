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
}
