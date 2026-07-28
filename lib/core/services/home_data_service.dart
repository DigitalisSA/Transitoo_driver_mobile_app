// lib/core/services/home_data_service.dart
// SharedPreferences cache for HomeScreen data to avoid excessive API calls.

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class HomeDataService {
  HomeDataService._();

  static const String _userKey = 'home_cached_user';
  static const String _statsKey = 'home_cached_stats';
  static const String _ordersKey = 'home_cached_orders';
  static const String _availabilityKey = 'home_cached_availability';

  static const String _statsTimeKey = 'home_stats_cached_at';
  static const String _ordersTimeKey = 'home_orders_cached_at';

  static const Duration maxCacheAge = Duration(minutes: 2);

  // ═══════════════════════════════════════════════════════════
  // User (first name / full name)
  // ═══════════════════════════════════════════════════════════

  static Future<void> cacheUser(String firstName, String fullName) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode({
      'firstName': firstName,
      'fullName': fullName,
    }));
  }

  static Future<Map<String, String>?> getCachedUser() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_userKey);
    if (json == null) return null;
    try {
      final map = jsonDecode(json) as Map<String, dynamic>;
      return {
        'firstName': map['firstName']?.toString() ?? '',
        'fullName': map['fullName']?.toString() ?? '',
      };
    } catch (_) {
      return null;
    }
  }

  // ═══════════════════════════════════════════════════════════
  // Stats (trips + rating)
  // ═══════════════════════════════════════════════════════════

  static Future<void> cacheStats(int trips, double rating) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_statsKey, jsonEncode({'trips': trips, 'rating': rating}));
    await prefs.setInt(_statsTimeKey, DateTime.now().millisecondsSinceEpoch);
  }

  static Future<Map<String, dynamic>?> getCachedStats() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_statsKey);
    if (json == null) return null;
    try {
      return jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Future<DateTime?> getStatsCacheTime() async {
    final prefs = await SharedPreferences.getInstance();
    final ts = prefs.getInt(_statsTimeKey);
    if (ts == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ts);
  }

  static Future<bool> isStatsCacheStale() async {
    final time = await getStatsCacheTime();
    if (time == null) return true;
    return DateTime.now().difference(time) > maxCacheAge;
  }

  // ═══════════════════════════════════════════════════════════
  // Recent Orders
  // ═══════════════════════════════════════════════════════════

  static Future<void> cacheOrders(List<Map<String, dynamic>> orders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_ordersKey, jsonEncode(orders));
    await prefs.setInt(_ordersTimeKey, DateTime.now().millisecondsSinceEpoch);
  }

  static Future<List<Map<String, dynamic>>?> getCachedOrders() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_ordersKey);
    if (json == null) return null;
    try {
      final list = jsonDecode(json) as List;
      return list.cast<Map<String, dynamic>>();
    } catch (_) {
      return null;
    }
  }

  static Future<DateTime?> getOrdersCacheTime() async {
    final prefs = await SharedPreferences.getInstance();
    final ts = prefs.getInt(_ordersTimeKey);
    if (ts == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ts);
  }

  static Future<bool> isOrdersCacheStale() async {
    final time = await getOrdersCacheTime();
    if (time == null) return true;
    return DateTime.now().difference(time) > maxCacheAge;
  }

  // ═══════════════════════════════════════════════════════════
  // Availability
  // ═══════════════════════════════════════════════════════════

  static Future<void> cacheAvailability(bool isAvailable) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_availabilityKey, isAvailable);
  }

  static Future<bool?> getCachedAvailability() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_availabilityKey);
  }

  // ═══════════════════════════════════════════════════════════
  // Clear
  // ═══════════════════════════════════════════════════════════

  static Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userKey);
    await prefs.remove(_statsKey);
    await prefs.remove(_ordersKey);
    await prefs.remove(_availabilityKey);
    await prefs.remove(_statsTimeKey);
    await prefs.remove(_ordersTimeKey);
  }
}