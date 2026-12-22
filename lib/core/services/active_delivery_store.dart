// lib/core/services/active_delivery_store.dart
//
// Persists the ACCEPTED DriverRequest (which carries the client identity
// from the socket payload) so a restart / re-login can restore it.
// TOS order JSON only has clientId — never name/phone — so without this
// store, resuming a delivery always shows "Unknown client".
//
// Driver-scoped key → another account can NEVER read this driver's client.
// Deliberately survives logout (same driver re-logging in must still see
// the client). Cleared only when the delivery reaches a terminal state.
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/driver_request.dart';

class ActiveDeliveryStore {
  ActiveDeliveryStore._();

  static String _key(String driverId) => 'active_delivery_request_$driverId';

  static Future<void> save({
    required String driverId,
    required DriverRequest request,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(driverId), jsonEncode(request.toJson()));
    print('[ActiveDeliveryStore] Saved ${request.requestId} '
        'for driver=$driverId (client=${request.clientName})');
  }

  /// Returns the persisted request ONLY when it matches [orderId].
  static Future<DriverRequest?> read({
    required String driverId,
    required String orderId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(driverId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final request = DriverRequest.fromJson(map);
      if (request.requestId != orderId) return null; // stale entry
      return request;
    } catch (e) {
      print('[ActiveDeliveryStore] Parse error: $e');
      return null;
    }
  }

  static Future<void> clear(String driverId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(driverId));
    print('[ActiveDeliveryStore] Cleared for driver=$driverId');
  }
}