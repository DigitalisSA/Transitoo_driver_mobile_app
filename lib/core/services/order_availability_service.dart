// lib/core/services/order_availability_service.dart
//
// ORDER AVAILABILITY — "is this offer still claimable by ME?"
//
// Used by TopUpToAcceptScreen while the driver buys points: the order
// stays visible to other drivers during the payment, so we must know,
// before AND after the deposit, whether it is:
//   • available   → unassigned, still open
//   • alreadyMine → assigned to THIS driver (resume without re-assign)
//   • taken       → another driver got it
//   • cancelled   → client cancelled / rejected / expired / completed
//   • notFound    → 404, the order is gone
//   • checkFailed → network/parse problem (retryable, NEVER assume lost)
//
// Reuses the existing TOS endpoint GET /api/orders/{orderId}.
// Never throws. Never caches (availability is inherently volatile).
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';

enum OrderAvailability {
  available,
  alreadyMine,
  taken,
  cancelled,
  notFound,
  checkFailed,
}

class OrderAvailabilityResult {
  final OrderAvailability status;
  final String? rawStatus;
  final Map<String, dynamic>? order;

  const OrderAvailabilityResult(this.status, {this.rawStatus, this.order});

  bool get isLost =>
      status == OrderAvailability.taken ||
      status == OrderAvailability.cancelled ||
      status == OrderAvailability.notFound;
}

class OrderAvailabilityService {
  OrderAvailabilityService._();

  static const Duration _timeout = Duration(seconds: 10);

  /// Terminal "the client / system killed it" statuses.
  static const Set<String> _cancelledStatuses = {
    'CANCELLED', 'CANCELED', 'REJECTED', 'EXPIRED', 'CLOSED', 'FAILED',
  };

  /// Terminal "already finished" statuses (cannot be accepted anymore).
  static const Set<String> _completedStatuses = {'DELIVERED', 'COMPLETED'};

  static Future<OrderAvailabilityResult> check({
    required String orderId,
    required String myDriverId,
    required String token,
  }) async {
    try {
      final response = await http.get(
        Uri.parse(ApiConstants.getOrderEndpoint(orderId)),
        headers: {'accept': '*/*', 'Authorization': 'Bearer $token'},
      ).timeout(_timeout);

      if (response.statusCode == 404) {
        print('[OrderAvailability] $orderId → 404 notFound');
        return const OrderAvailabilityResult(OrderAvailability.notFound);
      }
      if (response.statusCode != 200) {
        print('[OrderAvailability] $orderId → HTTP ${response.statusCode}');
        return const OrderAvailabilityResult(OrderAvailability.checkFailed);
      }

      final body = jsonDecode(response.body);
      if (body is! Map<String, dynamic> ||
          body['data'] is! Map<String, dynamic>) {
        return const OrderAvailabilityResult(OrderAvailability.checkFailed);
      }

      final data = body['data'] as Map<String, dynamic>;
      final rawStatus = (data['status'] ?? '').toString().toUpperCase();
      final assignedDriverId = data['driverId']?.toString();
      final hasDriver = assignedDriverId != null &&
          assignedDriverId.isNotEmpty &&
          assignedDriverId != 'null';

      print('[OrderAvailability] $orderId → status=$rawStatus '
          'driver=$assignedDriverId me=$myDriverId');

      if (_cancelledStatuses.contains(rawStatus)) {
        return OrderAvailabilityResult(OrderAvailability.cancelled,
            rawStatus: rawStatus, order: data);
      }

      if (hasDriver) {
        if (assignedDriverId == myDriverId) {
          // Already ours (e.g. a previous attempt actually succeeded).
          return OrderAvailabilityResult(
            _completedStatuses.contains(rawStatus)
                ? OrderAvailability.cancelled
                : OrderAvailability.alreadyMine,
            rawStatus: rawStatus,
            order: data,
          );
        }
        return OrderAvailabilityResult(OrderAvailability.taken,
            rawStatus: rawStatus, order: data);
      }

      if (_completedStatuses.contains(rawStatus)) {
        return OrderAvailabilityResult(OrderAvailability.cancelled,
            rawStatus: rawStatus, order: data);
      }

      // Unassigned + non-terminal → still claimable.
      return OrderAvailabilityResult(OrderAvailability.available,
          rawStatus: rawStatus, order: data);
    } on TimeoutException {
      return const OrderAvailabilityResult(OrderAvailability.checkFailed);
    } catch (e) {
      print('[OrderAvailability] error: $e');
      return const OrderAvailabilityResult(OrderAvailability.checkFailed);
    }
  }
}