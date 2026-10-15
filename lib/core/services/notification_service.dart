// lib/core/services/notification_service.dart
// Central service that listens for real-time notifications and triggers UI alerts.
// UPDATED: listens for `driver:request_cancelled` so an open request modal
// (or the minimized chip) closes automatically when the CLIENT cancels.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import '../models/driver_request.dart';
import '../services/request_manager.dart';
import '../widgets/request_alert_modal.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService _instance = NotificationService._();
  static NotificationService get instance => _instance;

  IO.Socket? _socket;

  final _requestStreamController = StreamController<DriverRequest>.broadcast();
  Stream<DriverRequest> get requestStream => _requestStreamController.stream;

  // NEW: stream of requestIds that the CLIENT cancelled
  final _requestCancelledController = StreamController<String>.broadcast();
  Stream<String> get requestCancelledStream => _requestCancelledController.stream;

  // ── DEDUPLICATION: track shown request IDs to prevent duplicate modals ──
  final Set<String> _shownRequestIds = {};

  void initialize({
    required String socketUrl,
    required String authToken,
    required String driverId,
    required Map<String, dynamic> deviceInfo,
    required Future<void> Function(DriverRequest) onAccept,
    required Future<void> Function(DriverRequest) onDecline,
  }) {
    print('[NotificationService] initialize() called');
    _socket = IO.io(socketUrl, <String, dynamic>{
      'transports': ['websocket'],
      'autoConnect': true,
      'reconnection': true,
      'reconnectionAttempts': 10,
      'reconnectionDelay': 2000,
      'auth': {'token': authToken},
    });

    _socket!.onConnect((_) {
      print('[NotificationService] ✅ Connected');
      _socket!.emit('driver:connect', {
        'driver_id': driverId,
        'device_id': deviceInfo['device_id'],
        'device_name': deviceInfo['device_name'],
        'device_type': deviceInfo['device_type'],
      });
    });
    _socket!.on('driver:connected', (data) =>
        print('[NotificationService] ✅ driver:connected: $data'));
    _socket!.on('driver:connect:error', (data) =>
        print('[NotificationService] ❌ driver:connect:error: $data'));
    _socket!.onDisconnect((_) => print('[NotificationService] ⚠ Disconnected'));
    _socket!.onConnectError((err) =>
        print('[NotificationService] ❌ connect error: $err'));
    _socket!.onError((err) => print('[NotificationService] ❌ socket error: $err'));
    _socket!.onReconnect((attempt) =>
        print('[NotificationService] 🔄 reconnect attempt: $attempt'));
    _socket!.onReconnectError((err) =>
        print('[NotificationService] ❌ reconnect error: $err'));

    // ── New request available ──
    _socket!.on('driver:request_available', (data) {
      print('[NotificationService] 📩 driver:request_available received');
      _handleRequestAvailable(data, onAccept, onDecline);
    });

    // ── NEW: client cancelled the order → close modal / chip ──
    _socket!.on('driver:request_cancelled', (data) {
      print('[NotificationService] 🚫 driver:request_cancelled received');
      _handleRequestCancelled(data);
    });

    // ── Fallback: generic notification event ──
    _socket!.on('notification:new', (data) {
      print('[NotificationService] 📩 notification:new received');
      final type = _extractType(data);
      if (type == 'driver_request' || type == 'client_new_request') {
        _handleRequestAvailable(data, onAccept, onDecline);
      } else if (type == 'client_cancelled_request' ||
          type == 'request_cancelled') {
        _handleRequestCancelled(data);
      }
    });
  }

  /// Central handler with deduplication and error handling
  void _handleRequestAvailable(
    dynamic data,
    Future<void> Function(DriverRequest) onAccept,
    Future<void> Function(DriverRequest) onDecline,
  ) {
    try {
      final request = DriverRequest.fromSocketEvent(data);
      print('[NotificationService] parsed requestId: ${request.requestId}');
      if (_shownRequestIds.contains(request.requestId)) {
        print('[NotificationService] ⚠ Already shown/cancelled — skipping');
        return;
      }
      _shownRequestIds.add(request.requestId);
      _requestStreamController.add(request);
      RequestAlertModal.show(
        request: request,
        onAccept: onAccept,
        onDecline: onDecline,
      );
    } catch (e, stack) {
      print('[NotificationService] ❌ Error handling request: $e');
      print(stack);
    }
  }

  // ───────────────────────────────────────────────────────────
  // NEW: CLIENT cancelled → never (re)open the modal, clear the
  // minimized chip, and tell any open modal to close itself.
  // ───────────────────────────────────────────────────────────
  void _handleRequestCancelled(dynamic data) {
    String? requestId;
    if (data is Map<String, dynamic>) {
      requestId = data['requestId']?.toString() ??
          data['metadata']?['requestId']?.toString() ??
          data['orderId']?.toString() ??
          data['metadata']?['orderId']?.toString();
    }
    if (requestId == null || requestId.isEmpty) {
      print('[NotificationService] request_cancelled without requestId — ignored');
      return;
    }
    print('[NotificationService] Request $requestId cancelled by client');

    // Block any late `request_available` from reopening this request
    _shownRequestIds.add(requestId);

    // Clear the minimized floating chip if it holds this request
    if (RequestManager.instance.request?.requestId == requestId) {
      print('[NotificationService] Dismissing minimized request chip');
      RequestManager.instance.dismiss();
    }

    // Notify any open RequestAlertModal so it can close itself
    _requestCancelledController.add(requestId);
  }

  String _extractType(dynamic data) {
    if (data is Map<String, dynamic>) {
      return data['type']?.toString() ?? '';
    }
    return '';
  }

  void clearShownRequests() {
    _shownRequestIds.clear();
    print('[NotificationService] Cleared shown request cache');
  }

  void dispose() {
    print('[NotificationService] dispose() called');
    _socket?.disconnect();
    _socket?.dispose();
    _requestStreamController.close();
    _requestCancelledController.close();
    _shownRequestIds.clear();
  }
}