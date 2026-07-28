// lib/core/services/notification_service.dart
// Central service that listens for real-time notifications and triggers UI alerts.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import '../models/driver_request.dart';
import '../widgets/request_alert_modal.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService _instance = NotificationService._();
  static NotificationService get instance => _instance;

  IO.Socket? _socket;
  final _requestStreamController = StreamController<DriverRequest>.broadcast();
  Stream<DriverRequest> get requestStream => _requestStreamController.stream;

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
    print('[NotificationService] socketUrl: $socketUrl');
    print('[NotificationService] driverId: $driverId');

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
      print('[NotificationService] socket id: ${_socket!.id}');
      _socket!.emit('driver:connect', {
        'driver_id': driverId,
        'device_id': deviceInfo['device_id'],
        'device_name': deviceInfo['device_name'],
        'device_type': deviceInfo['device_type'],
      });
    });

    _socket!.on('driver:connected', (data) {
      print('[NotificationService] ✅ driver:connected: $data');
    });

    _socket!.on('driver:connect:error', (data) {
      print('[NotificationService] ❌ driver:connect:error: $data');
    });

    _socket!.onDisconnect((_) {
      print('[NotificationService] ⚠ Disconnected');
    });

    _socket!.onConnectError((err) {
      print('[NotificationService] ❌ connect error: $err');
    });

    _socket!.onError((err) {
      print('[NotificationService] ❌ socket error: $err');
    });

    _socket!.onReconnect((attempt) {
      print('[NotificationService] 🔄 reconnect attempt: $attempt');
    });

    _socket!.onReconnectError((err) {
      print('[NotificationService] ❌ reconnect error: $err');
    });

    // ── Listen for driver request events ──
    _socket!.on('driver:request_available', (data) {
      print('[NotificationService] 📩 driver:request_available received');
      _handleRequestAvailable(data, onAccept, onDecline);
    });

    // ── Fallback: generic notification event ──
    _socket!.on('notification:new', (data) {
      print('[NotificationService] 📩 notification:new received');
      final type = _extractType(data);
      if (type == 'driver_request' || type == 'client_new_request') {
        _handleRequestAvailable(data, onAccept, onDecline);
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
      print('[NotificationService] raw payload: $data');

      final request = DriverRequest.fromSocketEvent(data);

      print('[NotificationService] parsed requestId: ${request.requestId}');
      print('[NotificationService] parsed clientName: ${request.clientName}');
      print('[NotificationService] parsed clientPrice: ${request.clientPrice}');

      // ── DEDUPLICATION: skip if this requestId was already shown ──
      if (_shownRequestIds.contains(request.requestId)) {
        print('[NotificationService] ⚠ Request ${request.requestId} already shown — skipping duplicate');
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

  String _extractType(dynamic data) {
    if (data is Map<String, dynamic>) {
      return data['type']?.toString() ?? '';
    }
    return '';
  }

  /// Clear shown request cache (call when driver goes offline or session resets)
  void clearShownRequests() {
    _shownRequestIds.clear();
    print('[NotificationService] Cleared shown request cache');
  }

  void dispose() {
    print('[NotificationService] dispose() called');
    _socket?.disconnect();
    _socket?.dispose();
    _requestStreamController.close();
    _shownRequestIds.clear();
  }
}