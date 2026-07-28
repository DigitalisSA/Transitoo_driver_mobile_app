// lib/core/services/request_manager.dart
import 'package:flutter/foundation.dart';
import '../models/driver_request.dart';

class RequestManager {
  static final RequestManager _instance = RequestManager._();
  static RequestManager get instance => _instance;
  RequestManager._();

  final ValueNotifier<bool> minimizedNotifier = ValueNotifier(false);

  DriverRequest? _request;
  Future<void> Function(DriverRequest)? _onAccept;
  Future<void> Function(DriverRequest)? _onDecline;

  DriverRequest? get request => _request;
  Future<void> Function(DriverRequest)? get onAccept => _onAccept;
  Future<void> Function(DriverRequest)? get onDecline => _onDecline;

  bool get hasPendingRequest => _request != null;

  void minimize({
    required DriverRequest request,
    required Future<void> Function(DriverRequest) onAccept,
    required Future<void> Function(DriverRequest) onDecline,
  }) {
    _request = request;
    _onAccept = onAccept;
    _onDecline = onDecline;
    minimizedNotifier.value = true;
  }

  void dismiss() {
    _request = null;
    _onAccept = null;
    _onDecline = null;
    minimizedNotifier.value = false;
  }
}