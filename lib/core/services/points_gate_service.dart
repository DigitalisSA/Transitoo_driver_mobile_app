// lib/core/services/points_gate_service.dart
//
// POINTS GATE — pre-acceptance check for DRIVER_FREELANCE.
//
// Rule (mirrors TWS pointService.validateForOrder):
//   requiredPoints = orderPriceFCFA / fcfaPerPoint   (rounded UP to 2 dp)
//   canAccept      = wallet.status == ACTIVE && pointsBalance >= required
//
// Reuses the ALREADY IMPLEMENTED client code:
//   • WalletService.getPointsConfig    → GET /api/points/config
//   • WalletService.checkWalletExists  → GET /api/wallets/owner/{driverId}
// Both calls run in PARALLEL (≤10 s worst case, covered by the Accept spinner).
//
// Fail-closed: if the check cannot be performed (network/config error),
// the result is `checkFailed` → the UI offers Retry / Close, never a
// silent pass. Regular DRIVER (company) accounts are NOT gated.
//
// NOTE: this is a UX pre-check. The backend order-deduction endpoint
// remains the authoritative, idempotent enforcement at charge time.
import '../models/driver_request.dart';
import 'auth_service.dart';
import 'user_service.dart';
import 'wallet_service.dart';

enum PointsCheckStatus {
  allowed,
  insufficientPoints,
  noWallet,
  walletInactive,
  checkFailed,
}

class PointsCheckResult {
  final PointsCheckStatus status;
  final double requiredPoints;
  final double availablePoints;
  final double fcfaPerPoint;
  final double? orderAmount; // FCFA, null when the payload had no price
  final String? backendMessage;

  const PointsCheckResult({
    required this.status,
    this.requiredPoints = 0,
    this.availablePoints = 0,
    this.fcfaPerPoint = 1,
    this.orderAmount,
    this.backendMessage,
  });

  bool get canAccept => status == PointsCheckStatus.allowed;
  bool get isRetryable => status == PointsCheckStatus.checkFailed;
}

class PointsGateService {
  PointsGateService._();

  static Future<PointsCheckResult> checkBeforeAccept({
    required DriverRequest request,
  }) async {
    // ── 0) Only freelance drivers hold/spend points ──
    final role = (await UserService.getRoleName() ?? 'DRIVER').toUpperCase();
    if (role != 'DRIVER_FREELANCE') {
      print('[PointsGate] role=$role → gate skipped');
      return const PointsCheckResult(status: PointsCheckStatus.allowed);
    }

    final token = await AuthService.getToken();
    final driverId = await UserService.getDriverId();
    if (token == null || token.isEmpty || driverId == null || driverId.isEmpty) {
      return const PointsCheckResult(status: PointsCheckStatus.checkFailed);
    }

    final price = _parsePrice(request.clientPrice);

    // ── 1) Rate + wallet in parallel (both endpoints already exist) ──
    final results = await Future.wait([
      WalletService.getPointsConfig(token: token),
      WalletService.checkWalletExists(ownerId: driverId, token: token),
    ]);
    final configRes = results[0];
    final walletRes = results[1];

    // ── 2) No wallet at all → dedicated modal (WalletScreen auto-creates) ──
    if (walletRes['notFound'] == true) {
      print('[PointsGate] no wallet for driver=$driverId');
      return PointsCheckResult(
        status: PointsCheckStatus.noWallet,
        orderAmount: price,
      );
    }

    // ── 3) Conversion rate (fail-closed if unavailable) ──
    double rate = 0;
    if (configRes['success'] == true && configRes['data'] is Map) {
      rate = _toNum(configRes['data']['fcfaPerPoint']) ?? 0;
    }
    if (rate <= 0) {
      print('[PointsGate] config unavailable: ${configRes['message']}');
      return PointsCheckResult(
        status: PointsCheckStatus.checkFailed,
        orderAmount: price,
        backendMessage: configRes['message']?.toString(),
      );
    }

    // ── 4) Wallet reachable? ──
    if (walletRes['success'] != true || walletRes['data'] is! Map) {
      print('[PointsGate] wallet check failed: ${walletRes['message']}');
      return PointsCheckResult(
        status: PointsCheckStatus.checkFailed,
        fcfaPerPoint: rate,
        orderAmount: price,
        backendMessage: walletRes['message']?.toString(),
      );
    }

    final wallet = Map<String, dynamic>.from(walletRes['data'] as Map);
    // TWS sends DECIMAL as STRING ("12000.00") — never .toDouble() raw.
    final available = _toNum(wallet['pointsBalance']) ?? 0;
    final walletStatus =
        (wallet['status'] ?? 'ACTIVE').toString().toUpperCase();

    // ── 5) Required points: price / rate, rounded UP to 2 dp so we never
    //       under-require (backend deducts with >= on the exact value).
    //       Unknown price → 1 point (same default as backend validate). ──
    final double required = (price != null && price > 0)
        ? ((price / rate) * 100).ceilToDouble() / 100
        : 1.0;

    print('[PointsGate] price=$price rate=$rate '
        'required=$required available=$available status=$walletStatus');

    if (walletStatus != 'ACTIVE') {
      return PointsCheckResult(
        status: PointsCheckStatus.walletInactive,
        requiredPoints: required,
        availablePoints: available,
        fcfaPerPoint: rate,
        orderAmount: price,
      );
    }

    // Tiny epsilon absorbs binary-float noise on 2-decimal values only.
    if (available + 0.000001 < required) {
      return PointsCheckResult(
        status: PointsCheckStatus.insufficientPoints,
        requiredPoints: required,
        availablePoints: available,
        fcfaPerPoint: rate,
        orderAmount: price,
      );
    }

    return PointsCheckResult(
      status: PointsCheckStatus.allowed,
      requiredPoints: required,
      availablePoints: available,
      fcfaPerPoint: rate,
      orderAmount: price,
    );
  }

  // ── Helpers ──

  /// Same cleaning rule the request card uses for display, so the gated
  /// amount always equals the shown price ("15 000 FCFA" → 15000).
  static double? _parsePrice(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.replaceAll(RegExp(r'[^\d.]'), '');
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }

  static double? _toNum(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.replaceAll(',', '').trim());
    return null;
  }

  /// "15000" / "7500.5" — no trailing ".00" noise.
  static String formatPoints(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}