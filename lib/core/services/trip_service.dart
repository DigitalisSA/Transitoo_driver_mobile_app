// lib/core/services/trip_service.dart
// Order-status actions for the driver app — TOS ONLY.
//
// FLOW CONTRACT (simplified):
//  - Arrival at pickup / drop-off is detected LOCALLY via the GPS geofence
//    in ActiveDeliveryScreen (no backend call — the old TDS
//    /api/drivers/{driverId}/trip/start and /trip/finish are GONE).
//  - Status transitions all go to TOS (ORDER-scoped):
//      PATCH /api/orders/{orderId}/pickup   → client sees IN_PROGRESS
//      PATCH /api/orders/{orderId}/deliver  → client sees DELIVERED
//      PATCH /api/orders/{orderId}/cancel
//
// ID CONTRACT (critical):
//  - TOS (tos.digitalissa.com) → ORDER-scoped: /api/orders/{orderId}/…

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';

class TripActionResult {
  final bool success;
  final String? message; // backend message shown as-is (may be localized)
  final dynamic data;
  const TripActionResult({required this.success, this.message, this.data});
}

class DriverCancellationReason {
  final String id;
  final String code;
  final String label;
  final bool isActive;

  const DriverCancellationReason({
    required this.id,
    required this.code,
    required this.label,
    required this.isActive,
  });

  factory DriverCancellationReason.fromJson(Map<String, dynamic> json) =>
      DriverCancellationReason(
        id: json['id']?.toString() ?? '',
        code: json['code']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
        isActive: json['isActive'] == true,
      );
}

class TripService {
  TripService._();

  static Map<String, String> _headers(String? token) => {
    'accept': 'application/json',
    'Content-Type': 'application/json',
    if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  // ═══════════════════════════════════════════════════════
  // TOS — ORDER STATUS (ORDER id in path)
  // ═══════════════════════════════════════════════════════

  /// PATCH /api/orders/{orderId}/pickup  (client sees IN_PROGRESS)
  ///
  /// Called when the driver taps "Confirm Package Pickup" — the arrival
  /// itself was already marked automatically by the GPS geofence.
  static Future<TripActionResult> confirmPickup({
    required String orderId,
    required String token,
  }) => _patch(
    ApiConstants.orderPickupEndpoint(orderId),
    token: token,
    action: 'ORDER_PICKUP (confirm package pickup)',
    fallbackError: 'Could not confirm the package pickup.',
  );

  /// PATCH /api/orders/{orderId}/deliver  (client sees DELIVERED)
  ///
  /// Called when the driver taps "Complete Delivery" — arrival at the
  /// drop-off was already marked automatically by the GPS geofence.
  static Future<TripActionResult> confirmDelivered({
    required String orderId,
    required String token,
  }) => _patch(
    ApiConstants.orderDeliverEndpoint(orderId),
    token: token,
    action: 'ORDER_DELIVER (confirm delivery)',
    fallbackError: 'Could not mark the package as delivered.',
  );

  // ── SHARED ──
  // Every wrapper passes an [action] label so that request AND response
  // logs are fully self-describing: which action, which endpoint, which payload.
  static Future<TripActionResult> _patch(
    String url, {
    required String token,
    required String action,
    Map<String, dynamic>? body,
    required String fallbackError,
  }) async {
    print(
      '[TripService] → PATCH $url '
      '| action: $action '
      '| body: ${body == null ? 'none' : jsonEncode(body)}',
    );
    try {
      final response = await http
          .patch(
            Uri.parse(url),
            headers: _headers(token),
            body: body == null ? null : jsonEncode(body),
          )
          .timeout(ApiConstants.requestTimeout);
      return _parseResponse(
        response,
        fallbackError,
        url: url,
        method: 'PATCH',
        action: action,
        requestBody: body,
      );
    } on TimeoutException {
      print(
        '[TripService] ✗ TIMEOUT | PATCH $url '
        '| action: $action '
        '| after ${ApiConstants.requestTimeout.inSeconds}s',
      );
      return const TripActionResult(
        success: false,
        message: 'The server took too long to respond. Please try again.',
      );
    } catch (e) {
      print(
        '[TripService] ✗ ERROR | PATCH $url '
        '| action: $action '
        '| $e',
      );
      return const TripActionResult(
        success: false,
        message:
            'No internet connection. Please check your network and try again.',
      );
    }
  }

  // ═══════════════════════════════════════════════════════
  // RESPONSE PARSER + LOGGER
  //
  // Receives the full request context (url, method, action, payload) so
  // every response line is self-contained — the line that shows the error
  // also shows WHICH endpoint was touched and WHAT payload was sent.
  // ═══════════════════════════════════════════════════════
  static TripActionResult _parseResponse(
    http.Response response,
    String fallbackError, {
    required String url,
    required String method,
    required String action,
    Map<String, dynamic>? requestBody,
  }) {
    String? message;
    dynamic data;
    bool ok = response.statusCode >= 200 && response.statusCode < 300;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        message = decoded['message']?.toString();
        data = decoded['data'];
        if (decoded['success'] == false) ok = false;
      }
    } catch (_) {}

    // Server text: parsed message, or raw body when the payload isn't JSON.
    final reply =
        message ??
        _clip(response.body.isEmpty ? '(empty body)' : response.body);

    // ── ENHANCED LOG — one self-contained line ──
    //   status · action · METHOD + full endpoint · payload sent · server reply
    print(
      '[TripService] ← ${response.statusCode} '
      '| $action '
      '| $method $url '
      '| request: ${requestBody == null ? 'no body' : jsonEncode(requestBody)} '
      '| response: $reply',
    );

    // 404 = "record not found" → print an endpoint-specific diagnosis.
    if (response.statusCode == 404) {
      final hint = _hintFor404(url);
      if (hint != null) print('[TripService] ⚠ 404 HINT: $hint');
    }

    return TripActionResult(
      success: ok,
      message: message ?? (ok ? 'Success' : fallbackError),
      data: data,
    );
  }

  /// Endpoint-specific diagnosis printed whenever an order call 404s.
  /// Keeps the ID CONTRACT rules visible exactly when they matter.
  static String? _hintFor404(String url) {
    if (url.contains('/orders/') && url.contains('/cancel')) {
      return 'TOS cannot find this order. Verify the path id is the ORDER id '
          '(never the driver id) and that the order is not already cancelled.';
    }
    if (url.contains('/orders/')) {
      return 'TOS cannot find this order. Verify the path id is the ORDER id '
          '(never the driver id) and that the order still exists.';
    }
    return null;
  }

  /// Cap raw (non-JSON) bodies — HTML error pages can flood the log.
  static String _clip(String s, [int max = 300]) =>
      s.length <= max ? s : '${s.substring(0, max)}… [truncated]';

  // ═══════════════════════════════════════════════════════
  // DRIVER ID — decoded from the driver JWT (claim: user_id)
  // {"user_id":"11158c4e-…","tenant_id":"…","role":"DRIVER","exp":…}
  // Still used for the TNOT notification metadata (driverId).
  // ═══════════════════════════════════════════════════════
  static String? extractDriverIdFromToken(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final map = jsonDecode(payload);
      if (map is! Map<String, dynamic>) return null;
      final id = map['user_id'] ?? map['userId'] ?? map['sub'];
      if (id == null || id.toString().isEmpty) return null;
      return id.toString();
    } catch (e) {
      print('[TripService] JWT decode failed: $e');
      return null;
    }
  }

  // ═══════════════════════════════════════════════════════
  // CANCELLATION (TOS) — ORDER-scoped
  // ═══════════════════════════════════════════════════════

  static Future<List<DriverCancellationReason>> getCancellationReasons({
    required String token,
  }) async {
    final response = await http
        .get(
          Uri.parse(ApiConstants.driverCancellationReasonsEndpoint),
          headers: _headers(token),
        )
        .timeout(ApiConstants.requestTimeout);
    if (response.statusCode != 200) {
      throw Exception(
        'Failed to load cancellation reasons: ${response.statusCode}',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic> && decoded['success'] == true) {
      return (decoded['data'] as List? ?? [])
          .map(
            (e) => DriverCancellationReason.fromJson(e as Map<String, dynamic>),
          )
          .where((r) => r.isActive)
          .toList();
    }
    throw Exception('Unexpected cancellation-reasons response');
  }

  /// PATCH /api/orders/{orderId}/cancel — orderId, never the driver id.
  static Future<TripActionResult> cancelOrder({
    required String orderId,
    required String reasonId,
    required String comment,
    required String token,
  }) => _patch(
    ApiConstants.orderCancelEndpoint(orderId),
    token: token,
    action: 'ORDER_CANCEL (driver cancels the order)',
    body: {'reasonId': reasonId, 'comment': comment},
    fallbackError: 'Could not cancel the order.',
  );

  // ═══════════════════════════════════════════════════════
  // CLIENT NOTIFICATION (TNOT) — templated, best-effort.
  // Reuses /notifications/client/order-accepted with a per-event
  // templateName. Never blocks or breaks the driver flow.
  //
  // ★ NEW: optional `stage` — the client's 5-step progress index
  //   (0 Accepted · 1 To Pickup · 2 Picked Up · 3 To Drop-off · 4 Delivered).
  //   Sent in metadata so the client maps the notification deterministically
  //   instead of fuzzy-matching localized title text.
  // ═══════════════════════════════════════════════════════
  static Future<void> notifyClientEvent({
    required String orderId,
    String? driverId,
    String? clientId,
    required String event,
    required String templateName,
    required String title,
    required String message,
    Map<String, String> templateVariables = const {},
    String? token,
    int? stage, // ★ NEW
  }) async {
    if (clientId == null || clientId.isEmpty) {
      print('[TripService] notify($event) skipped — clientId unavailable');
      return;
    }
    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.clientNotificationEndpoint),
            headers: _headers(token),
            body: jsonEncode({
              'clientId': clientId,
              'title': title,
              'message': message,
              'templateName': templateName,
              'templateVariables': templateVariables,
              'metadata': {
                'orderId': orderId,
                'driverId': driverId ?? '',
                'event': event,
                if (stage != null) 'stage': stage, // ★ NEW
              },
            }),
          )
          .timeout(const Duration(seconds: 8));
      print(
        '[TripService] notify($event, stage=$stage) → ${response.statusCode}',
      );
    } catch (e) {
      print('[TripService] notify($event) failed (non-blocking): $e');
    }
  }
}
