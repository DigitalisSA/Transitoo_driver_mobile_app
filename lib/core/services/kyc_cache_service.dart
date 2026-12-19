// lib/core/services/kyc_cache_service.dart
// Driver-scoped KYC status cache (SharedPreferences).
// Prevents a backend call every time the driver opens the Profile screen.
//
// TTL policy:
//   APPROVED                 → 24 h  (terminal state, rarely changes)
//   PENDING / NOT_SUBMITTED  → 2 min (backoffice may approve soon)
//
// Keys are scoped per driverId → switching accounts never reuses
// another driver's KYC state. Role is stored too: if the driver's role
// changed (DRIVER ↔ DRIVER_FREELANCE), the cache is ignored.
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class CachedKyc {
  final String status; // APPROVED | PENDING | NOT_SUBMITTED
  final String role;
  final DateTime cachedAt;
  const CachedKyc({
    required this.status,
    required this.role,
    required this.cachedAt,
  });
}

class KycCacheService {
  KycCacheService._();

  static const String _statusPrefix = 'kyc_cache_status_';
  static const String _rolePrefix = 'kyc_cache_role_';
  static const String _timePrefix = 'kyc_cache_time_';

  static const Duration approvedMaxAge = Duration(hours: 24);
  static const Duration pendingMaxAge = Duration(minutes: 2);

  /// Returns the cached status ONLY if it belongs to [driverId] + [role]
  /// and is still fresh for its status-specific TTL. Null otherwise.
  static Future<CachedKyc?> read(String driverId, String role) async {
    final prefs = await SharedPreferences.getInstance();
    final status = prefs.getString('$_statusPrefix$driverId');
    final cachedRole = prefs.getString('$_rolePrefix$driverId');
    final ts = prefs.getInt('$_timePrefix$driverId');
    if (status == null || cachedRole == null || ts == null) return null;
    if (cachedRole != role.toUpperCase()) return null;

    final cachedAt = DateTime.fromMillisecondsSinceEpoch(ts);
    final age = DateTime.now().difference(cachedAt);
    final maxAge = status == 'APPROVED' ? approvedMaxAge : pendingMaxAge;
    if (age > maxAge) return null;

    return CachedKyc(status: status, role: cachedRole, cachedAt: cachedAt);
  }

  static Future<void> write(String driverId, String role, String status) async {
    final prefs = await SharedPreferences.getInstance();
    final normalized = status.toUpperCase();
    await prefs.setString('$_statusPrefix$driverId', normalized);
    await prefs.setString('$_rolePrefix$driverId', role.toUpperCase());
    await prefs.setInt(
      '$_timePrefix$driverId',
      DateTime.now().millisecondsSinceEpoch,
    );
    print('[KycCache] Cached $normalized for driver=$driverId role=$role');
  }

  /// Drop the cache (documents submitted, admin action, forced refresh).
  static Future<void> invalidate(String driverId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_statusPrefix$driverId');
    await prefs.remove('$_rolePrefix$driverId');
    await prefs.remove('$_timePrefix$driverId');
    print('[KycCache] Invalidated for driver=$driverId');
  }
}