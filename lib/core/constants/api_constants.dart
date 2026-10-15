// lib/core/constants/api_constants.dart
class ApiConstants {
  ApiConstants._();

  // ═══════════════════════════════════════════════════════════
  // BASE URL
  // ═══════════════════════════════════════════════════════════

  // static const String driverbaseUrl = 'http://192.168.1.83:40';
  static const String driverbaseUrl = 'https://tds.digitalissa.com';
  static const String vehiclebaseUrl = 'https://tvs.digitalissa.com';
  static const String authbaseUrl = 'http://tiam.digitalissa.com';
  // static const String authbaseUrl = 'http://10.112.6.13:4000';
  static const String profilerUrl = 'https://tps.digitalissa.com';
  static const String ordersBaseUrl = 'https://tos.digitalissa.com';

  // ═══════════════════════════════════════════════════════════
// AUTH / TIAM KYC ENDPOINTS
// ═══════════════════════════════════════════════════════════

/// GET /api/driver-applications/{driverId}/kyc/documents
/// Returns complete + identity_complete flags (used as secondary KYC gate).
static String driverApplicationKycDocumentsEndpoint(String driverId) =>
    '$authbaseUrl/api/driver-applications/$driverId/kyc/documents';

  static const String loginEndpoint = '$authbaseUrl/login';

  // ═══════════════════════════════════════════════════════════
  // DRIVER ENDPOINTS
  // ═══════════════════════════════════════════════════════════

  /// POST /api/drivers/{driverId}/device
  static String driverDeviceEndpoint(String driverId) =>
      '$driverbaseUrl/api/drivers/$driverId/driver_device';

  /// GET /api/drivers/assignments?profile_id={driverId}
  static String driverAssignmentsEndpoint(String driverId) =>
      '$driverbaseUrl/api/drivers/assignments?profile_id=$driverId&page=1&limit=10';

  /// GET /api/vehicules/{vehicleId}
  static String vehicleEndpoint(String vehicleId) =>
      '$vehiclebaseUrl/api/vehicules/$vehicleId';

  /// PATCH /api/drivers/{driverId}/online-status
  static String driverOnlineStatusEndpoint(String driverId) =>
      '$driverbaseUrl/api/drivers/$driverId/online-status';

  /// POST /api/drivers/{driverId}/availability
  static String driverAvailabilityEndpoint(String driverId) =>
      '$driverbaseUrl/api/drivers/$driverId/availability';

  // ═══════════════════════════════════════════════════════════
  // PROFILER ENDPOINTS
  // ═══════════════════════════════════════════════════════════

  /// KYC documents
  static String checkDriverkycStatus(String driverId) =>
      '$profilerUrl/api/documents/check-driver-documents/$driverId';

  // ═══════════════════════════════════════════════════════════
  // ORDER ENDPOINTS
  // ═══════════════════════════════════════════════════════════

  /// GET /api/orders?driverId={driverId}
  static String ordersByDriverEndpoint(String driverId) =>
      '$ordersBaseUrl/api/orders?driverId=$driverId';

  static String getOrderEndpoint(String orderId) =>
      '$ordersBaseUrl/api/orders/$orderId';

  /// PATCH /api/orders/{orderId}/assign-driver
  static String assignDriverEndpoint(String orderId) =>
      '$ordersBaseUrl/api/orders/$orderId/assign-driver';

  // ═══════════════════════════════════════════════════════════
  // RATING ENDPOINTS
  // ═══════════════════════════════════════════════════════════

  /// GET /api/drivers/{driverId}/ratings/stats
  static String driverRatingsStatsEndpoint(String driverId) =>
      '$driverbaseUrl/api/drivers/$driverId/ratings/stats';

  // ═══════════════════════════════════════════════════════
  // TRIP ENDPOINTS (TDS) — REMOVED
  //
  // PATCH /api/drivers/{driverId}/trip/start and /trip/finish are no
  // longer called: arrival at pickup / drop-off is detected locally via
  // the GPS geofence in ActiveDeliveryScreen. The only status
  // transitions are the TOS ORDER-scoped endpoints below.
  // ═══════════════════════════════════════════════════════

  /// POST /api/drivers/dispatch/accept
  /// Driver claims a dispatch offer. ⚠️ Body-scoped: order_id + profile_id
  /// (= DRIVER id) + amount go in the JSON body — nothing in the path.
  static const String dispatchAcceptEndpoint =
      '$driverbaseUrl/api/drivers/dispatch/accept';

  // ═══════════════════════════════════════════════════════
  // ORDER STATUS ENDPOINTS (TOS) — ORDER-scoped
  // ⚠️ The path id is ALWAYS the ORDER id, never the driver id.
  // ═══════════════════════════════════════════════════════

  /// PATCH /api/orders/{orderId}/pickup  → client sees IN_PROGRESS
  static String orderPickupEndpoint(String orderId) =>
      '$ordersBaseUrl/api/orders/$orderId/pickup';

  /// PATCH /api/orders/{orderId}/deliver → client sees DELIVERED
  static String orderDeliverEndpoint(String orderId) =>
      '$ordersBaseUrl/api/orders/$orderId/deliver';

  /// PATCH /api/orders/{orderId}/cancel   (⚠️ ORDER-scoped — never the driver id)
  static String orderCancelEndpoint(String orderId) =>
      '$ordersBaseUrl/api/orders/$orderId/cancel';

  /// GET /api/orders/cancellation-reasons?type=CANCELLATION&actor=DRIVER
  static const String driverCancellationReasonsEndpoint =
      '$ordersBaseUrl/api/orders/cancellation-reasons?type=CANCELLATION&actor=DRIVER';

  // ═══════════════════════════════════════════════════════
  // NOTIFICATIONS (TNOT) — FIXED path (no /api prefix)
  // One endpoint for all trip events; templateName selects the template.
  // ═══════════════════════════════════════════════════════

  static const String notiBaseUrl = 'https://tnot.digitalissa.com';

  static const String clientNotificationEndpoint =
      '$notiBaseUrl/notifications/client/order-accepted';

  static const Duration requestTimeout = Duration(seconds: 30);
}