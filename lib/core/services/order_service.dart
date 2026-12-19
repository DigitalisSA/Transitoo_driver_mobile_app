// lib/core/services/order_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';

class OrderService {
  OrderService._();

  /// GET /api/orders
  static Future<Map<String, dynamic>> getOrders({required String token}) async {
    try {
      final response = await http
          .get(
            Uri.parse('${ApiConstants.ordersBaseUrl}/api/orders'),
            headers: {'accept': '*/*', 'Authorization': 'Bearer $token'},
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
  ///
  /// Body: { "driverId": "...", "companyId": "..." | null }
  ///
  /// `companyId` comes from the logged-in driver's user object
  /// (`user.company_id` in the TIAM `/login` response). It is nullable:
  ///   • when present  → sent as a string UUID
  ///   • when null    → sent as JSON `null` (the backend must accept it;
  ///     this is the "continue with null" behavior the user explicitly asked for).
  ///
  /// The caller is expected to fetch companyId via
  /// `UserService.getCompanyId()` and pass it through unchanged.
  static Future<Map<String, dynamic>> assignDriver({
    required String orderId,
    required String driverId,
    required String token,
    String? companyId,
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
            body: jsonEncode({
              'driverId': driverId,
              'companyId': companyId,
            }),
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

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};
      return {
        'success': false,
        'message':
            body is Map<String, dynamic>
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
            headers: {'accept': '*/*', 'Authorization': 'Bearer $token'},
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
        'message': 'Failed to fetch order details (${response.statusCode})',
      };
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// GET /api/orders/cancellation-reasons
  static Future<Map<String, dynamic>> getCancellationReasons({
    required String token,
  }) async {
    print('[OrderService] Fetching cancellation reasons...');
    try {
      final url =
          '${ApiConstants.ordersBaseUrl}/api/orders/cancellation-reasons?type=CANCELLATION&actor=DRIVER';
      print('[OrderService] URL: $url');

      final response = await http
          .get(
            Uri.parse(url),
            headers: {'accept': '*/*', 'Authorization': 'Bearer $token'},
          )
          .timeout(ApiConstants.requestTimeout);

      print(
        '[OrderService] Cancellation reasons status: ${response.statusCode}',
      );
      print('[OrderService] Response body: ${response.body}');

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body is Map<String, dynamic> && body['success'] == true) {
          final data = body['data'] as List;
          print('[OrderService] Found ${data.length} cancellation reasons');
          return {'success': true, 'data': data};
        }
      }

      print('[OrderService] Failed to fetch cancellation reasons');
      return {
        'success': false,
        'message': 'Failed to fetch cancellation reasons',
      };
    } catch (e) {
      print('[OrderService] getCancellationReasons error: $e');
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// PATCH /api/orders/{orderId}/cancel
  static Future<Map<String, dynamic>> cancelOrder({
    required String orderId,
    required String reasonId,
    required String comment,
    required String token,
  }) async {
    print('[OrderService] Cancelling order: $orderId with reason: $reasonId');
    try {
      final response = await http
          .patch(
            Uri.parse(
              '${ApiConstants.ordersBaseUrl}/api/orders/$orderId/reject',
            ),
            headers: {
              'accept': '*/*',
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'reasonId': reasonId, 'comment': comment}),
          )
          .timeout(ApiConstants.requestTimeout);

      print('[OrderService] Cancel order status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 204) {
        print('[OrderService] Order cancelled successfully');
        return {'success': true};
      }

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};
      print('[OrderService] Cancel failed: ${body['message']}');
      return {
        'success': false,
        'message':
            body is Map<String, dynamic>
                ? (body['message'] ?? 'Failed to cancel order')
                : 'Failed to cancel order',
      };
    } catch (e) {
      print('[OrderService] cancelOrder error: $e');
      return {'success': false, 'message': 'Network error: $e'};
    }
  }
}
