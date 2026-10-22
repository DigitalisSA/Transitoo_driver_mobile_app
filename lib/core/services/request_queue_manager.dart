// lib/core/services/request_queue_manager.dart
//
// Single source of truth for the pending ride requests currently waiting
// for the driver's decision.
//
// WHY THIS EXISTS
// ───────────────
// The previous flow opened ONE [RequestAlertModal] per incoming request.
// When several requests arrived in quick succession, multiple dialogs
// stacked on top of each other and the driver had no way to compare them.
//
// This manager holds the live queue. The [MultiRequestAlertModal] listens
// to [queueNotifier] and rebuilds whenever a request is added or removed,
// so the driver can see every offer side-by-side and pick the best one.

import 'package:flutter/foundation.dart';
import '../models/driver_request.dart';

/// Callback signature — mirrors the one used by NotificationService and
/// the original RequestAlertModal.
typedef RequestAction = Future<void> Function(DriverRequest);

class RequestQueueManager {
  static final RequestQueueManager _instance = RequestQueueManager._();
  static RequestQueueManager get instance => _instance;
  RequestQueueManager._();

  /// The live queue. New requests are appended; actioned requests removed.
  final ValueNotifier<List<DriverRequest>> queueNotifier =
      ValueNotifier<List<DriverRequest>>([]);

  /// The requestId currently expanded in the UI (the one the driver is
  /// examining). Null when the queue is empty.
  final ValueNotifier<String?> expandedRequestNotifier = ValueNotifier(null);

  /// Callbacks registered by [NotificationService.initialize]. These are
  /// the same callbacks that used to be passed to [RequestAlertModal.show].
  RequestAction? _onAccept;
  RequestAction? _onDecline;

  List<DriverRequest> get requests => List.unmodifiable(queueNotifier.value);
  int get length => queueNotifier.value.length;
  bool get isEmpty => queueNotifier.value.isEmpty;
  bool get isNotEmpty => queueNotifier.value.isNotEmpty;

  /// Called once by [NotificationService.initialize] so the modal can
  /// invoke the caller's accept/decline hooks after the API calls succeed.
  void registerCallbacks({
    required RequestAction onAccept,
    required RequestAction onDecline,
  }) {
    _onAccept = onAccept;
    _onDecline = onDecline;
  }

  /// Add a request to the queue. Duplicates (same requestId) are ignored.
  /// If this is the first request, it becomes the expanded one automatically.
  void addRequest(DriverRequest request) {
    final current = List<DriverRequest>.from(queueNotifier.value);
    if (current.any((r) => r.requestId == request.requestId)) {
      print('[RequestQueueManager] Duplicate ${request.requestId} ignored');
      return;
    }
    current.add(request);
    queueNotifier.value = current;
    // Auto-expand when there's only one request — driver can act immediately.
    if (current.length == 1) {
      expandedRequestNotifier.value = request.requestId;
    }
    print('[RequestQueueManager] + ${request.requestId} '
        '(size=${current.length})');
  }

  /// Remove a request from the queue (after accept, decline, or client cancel).
  /// If the removed request was expanded, the first remaining one takes over.
  void removeRequest(String requestId) {
    final current = List<DriverRequest>.from(queueNotifier.value);
    current.removeWhere((r) => r.requestId == requestId);
    queueNotifier.value = current;
    if (expandedRequestNotifier.value == requestId) {
      expandedRequestNotifier.value =
          current.isNotEmpty ? current.first.requestId : null;
    }
    print('[RequestQueueManager] - $requestId '
        '(size=${current.length})');
  }

  /// Mark a request as the one the driver is currently examining.
  void expand(String requestId) {
    if (queueNotifier.value.any((r) => r.requestId == requestId)) {
      expandedRequestNotifier.value = requestId;
    }
  }

  /// Clear the entire queue. Used after a request is accepted — the driver
  /// is now busy and the remaining offers are no longer valid.
  void clear() {
    queueNotifier.value = [];
    expandedRequestNotifier.value = null;
    print('[RequestQueueManager] queue cleared');
  }

  /// Invoke the caller's accept hook (registered via [registerCallbacks]).
  /// Does NOT touch the queue — the modal is responsible for removing the
  /// request after this returns.
  Future<void> invokeAccept(DriverRequest request) async {
    await _onAccept?.call(request);
  }

  /// Invoke the caller's decline hook.
  Future<void> invokeDecline(DriverRequest request) async {
    await _onDecline?.call(request);
  }
}