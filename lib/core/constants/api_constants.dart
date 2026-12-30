// lib/core/constants/api_constants.dart
class ApiConstants {
  ApiConstants._();

    // ═══════════════════════════════════════════════════════════
  // APP SELF-UPDATE (TNOT) — same public manifest the client uses
  // ═══════════════════════════════════════════════════════════
  static const String appVersionEndpoint = '$notiBaseUrl/api/app/version';
    // ── Device registry + access control (TNOT) — same as client_app ──
  static const String deviceRegisterEndpoint =
      '$notiBaseUrl/api/app/devices/register';
  static const String accessCheckEndpoint = '$notiBaseUrl/api/app/access';

  // ═══════════════════════════════════════════════════════════
  // BASE URL
  // ═══════════════════════════════════════════════════════════
  static const String driverbaseUrl = 'https://tds.digitalissa.com';
  static const String vehiclebaseUrl = 'https://tvs.digitalissa.com';
  static const String authbaseUrl = 'http://tiam.digitalissa.com';
  static const String profilerUrl = 'https://tps.digitalissa.com';
  static const String ordersBaseUrl = 'https://tos.digitalissa.com';
  
  // ═══════════════════════════════════════════════════════════
  // WALLET ENDPOINTS (TWS)
  // ═══════════════════════════════════════════════════════════
  static const String walletBaseUrl = 'https://tws.digitalissa.com';
  static String checkWalletEndpoint(String ownerId) => '$walletBaseUrl/api/wallets/owner/$ownerId';
  static const String createWalletEndpoint = '$walletBaseUrl/api/wallets';
  static const String pointsConfigEndpoint = '$walletBaseUrl/api/points/config';
  
  // UPDATED: Using Transaction Deposit instead of Points Purchase
  static const String depositEndpoint = '$walletBaseUrl/api/transactions/deposit';
  
  // Legacy (kept for reference, but not used in the new flow)
  // static const String purchasePointsEndpoint = '$walletBaseUrl/api/points/purchase';

  // ═══════════════════════════════════════════════════════════
  // AUTH / TIAM KYC ENDPOINTS
  // ═══════════════════════════════════════════════════════════
  static String driverApplicationKycDocumentsEndpoint(String driverId) =>
      '$authbaseUrl/api/driver-applications/$driverId/kyc/documents';
  static const String loginEndpoint = '$authbaseUrl/login';

  // ═══════════════════════════════════════════════════════════
  // DRIVER ENDPOINTS
  // ═══════════════════════════════════════════════════════════
  static String driverDeviceEndpoint(String driverId) =>
      '$driverbaseUrl/api/drivers/$driverId/driver_device';
  static String driverAssignmentsEndpoint(String driverId) =>
      '$driverbaseUrl/api/drivers/assignments?profile_id=$driverId&page=1&limit=10';
  static String vehicleEndpoint(String vehicleId) =>
      '$vehiclebaseUrl/api/vehicules/$vehicleId';
  static String driverOnlineStatusEndpoint(String driverId) =>
      '$driverbaseUrl/api/drivers/$driverId/online-status';
  static String driverAvailabilityEndpoint(String driverId) =>
      '$driverbaseUrl/api/drivers/$driverId/availability';

  // ═══════════════════════════════════════════════════════════
  // PROFILER ENDPOINTS
  // ═══════════════════════════════════════════════════════════
  static String checkDriverkycStatus(String driverId) =>
      '$profilerUrl/api/documents/check-driver-documents/$driverId';

  // ═══════════════════════════════════════════════════════════
  // ORDER ENDPOINTS
  // ═══════════════════════════════════════════════════════════
  static String ordersByDriverEndpoint(String driverId) =>
      '$ordersBaseUrl/api/orders?driverId=$driverId';
  static String getOrderEndpoint(String orderId) =>
      '$ordersBaseUrl/api/orders/$orderId';
  static String assignDriverEndpoint(String orderId) =>
      '$ordersBaseUrl/api/orders/$orderId/assign-driver';

  // ═══════════════════════════════════════════════════════════
  // RATING ENDPOINTS
  // ═══════════════════════════════════════════════════════════
  static String driverRatingsStatsEndpoint(String driverId) =>
      '$driverbaseUrl/api/drivers/$driverId/ratings/stats';

  // ═══════════════════════════════════════════════════════════
  // DISPATCH & ORDER STATUS ENDPOINTS
  // ═══════════════════════════════════════════════════════════
  static const String dispatchAcceptEndpoint =
      '$driverbaseUrl/api/drivers/dispatch/accept';
  static String orderPickupEndpoint(String orderId) =>
      '$ordersBaseUrl/api/orders/$orderId/pickup';
  static String orderDeliverEndpoint(String orderId) =>
      '$ordersBaseUrl/api/orders/$orderId/deliver';
  static String orderCancelEndpoint(String orderId) =>
      '$ordersBaseUrl/api/orders/$orderId/cancel';
  static const String driverCancellationReasonsEndpoint =
      '$ordersBaseUrl/api/orders/cancellation-reasons?type=CANCELLATION&actor=DRIVER';

  // ═══════════════════════════════════════════════════════════
  // NOTIFICATIONS (TNOT)
  // ═══════════════════════════════════════════════════════════
  static const String notiBaseUrl = 'https://tnot.digitalissa.com';
  static const String clientNotificationEndpoint =
      '$notiBaseUrl/notifications/client/order-accepted';
  static const Duration requestTimeout = Duration(seconds: 30);
}