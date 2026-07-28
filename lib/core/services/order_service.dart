// lib/core/services/order_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';

class OrderService {
  OrderService._();

  /// GET /api/orders
  static Future<Map<String, dynamic>> getOrders({
    required String token,
  }) async {
    try {
      final response = await http
          .get(
            Uri.parse('${ApiConstants.ordersBaseUrl}/api/orders'),
            headers: {
              'accept': '*/*',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(ApiConstants.requestTimeout);

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body is Map<String, dynamic> &&
            body['success'] == true &&
            body['data'] is List) {
          return {'success': true, 'data': body['data'] as List};
        }
      }

      return {
        'success': false,
        'message': 'Failed to fetch orders (${response.statusCode})',
      };
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// PATCH /api/orders/{orderId}/assign-driver
  static Future<Map<String, dynamic>> assignDriver({
    required String orderId,
    required String driverId,
    required String token,
  }) async {
    try {
      final response = await http
          .patch(
            Uri.parse(ApiConstants.assignDriverEndpoint(orderId)),
            headers: {
              'accept': '*/*',
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'driverId': driverId}),
          )
          .timeout(ApiConstants.requestTimeout);

      if (response.statusCode == 200 ||
          response.statusCode == 201 ||
          response.statusCode == 204) {
        return {
          'success': true,
          'data': response.body.isNotEmpty ? jsonDecode(response.body) : null,
        };
      }

      final body =
          response.body.isNotEmpty ? jsonDecode(response.body) : {};
      return {
        'success': false,
        'message': body is Map<String, dynamic>
            ? (body['message'] ?? 'Failed to accept request')
            : 'Failed to accept request',
      };
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// GET /api/orders/{orderId}
  static Future<Map<String, dynamic>> getOrderDetails({
    required String orderId,
    required String token,
  }) async {
    try {
      final response = await http
          .get(
            Uri.parse(ApiConstants.getOrderEndpoint(orderId)),
            headers: {
              'accept': '*/*',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(ApiConstants.requestTimeout);

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body is Map<String, dynamic> &&
            body['success'] == true &&
            body['data'] != null) {
          return {'success': true, 'data': body['data']};
        }
      }

      return {
        'success': false,
        'message':
            'Failed to fetch order details (${response.statusCode})',
      };
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }
}