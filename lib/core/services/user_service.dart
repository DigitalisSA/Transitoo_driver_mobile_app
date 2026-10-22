// lib/core/services/user_service.dart
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class UserService {
  UserService._();

  static const String _userDataKey = 'user_data';
  static const String _roleNameKey = 'role_name';
  static const String _driverIdKey = 'driver_id';
  static const String _deviceInfoKey = 'device_info';

  static Future<void> saveUser(Map<String, dynamic> user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userDataKey, jsonEncode(user));

    // Also save driver_id explicitly for reliable retrieval
    final driverId = user['id']?.toString();
    if (driverId != null && driverId.isNotEmpty) {
      await prefs.setString(_driverIdKey, driverId);
    }
  }

  static Future<void> saveRoleName(String roleName) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_roleNameKey, roleName.toUpperCase());
  }

  static Future<String?> getRoleName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_roleNameKey);
  }

  static Future<Map<String, dynamic>?> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    final userJson = prefs.getString(_userDataKey);
    if (userJson == null) return null;

    try {
      return jsonDecode(userJson) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Get driver ID from explicit storage first, fallback to user JSON
  static Future<String?> getDriverId() async {
    final prefs = await SharedPreferences.getInstance();
    final explicitId = prefs.getString(_driverIdKey);
    if (explicitId != null && explicitId.isNotEmpty) return explicitId;

    final user = await getUser();
    return user?['id']?.toString();
  }

  // ── Device Info persistence for background service ──
  static Future<void> saveDeviceInfo(Map<String, dynamic> deviceInfo) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_deviceInfoKey, jsonEncode(deviceInfo));
    print('[UserService] Device info saved: ${deviceInfo['device_id']}');
  }

  static Future<Map<String, dynamic>?> getDeviceInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final deviceJson = prefs.getString(_deviceInfoKey);
    if (deviceJson == null) return null;

    try {
      return jsonDecode(deviceJson) as Map<String, dynamic>;
    } catch (e) {
      print('[UserService] Failed to parse device info: $e');
      return null;
    }
  }

  static Future<String?> getFirstName() async {
    final user = await getUser();
    return user?['first_name'] as String?;
  }

  static Future<String?> getLastName() async {
    final user = await getUser();
    return user?['last_name'] as String?;
  }

  static Future<String?> getEmail() async {
    final user = await getUser();
    return user?['email'] as String?;
  }

  static Future<String?> getPhone() async {
    final user = await getUser();
    return user?['phone'] as String?;
  }

  static Future<String?> getFullName() async {
    final user = await getUser();
    if (user == null) return null;

    // Prefer composite keys if the payload provides them
    final displayName =
        (user['displayName'] ?? user['full_name'] ?? user['name'])
            ?.toString()
            .trim();
    if (displayName != null && displayName.isNotEmpty) return displayName;

    final first = user['first_name'] ?? '';
    final last = user['last_name'] ?? '';
    return '${first.toString().trim()} ${last.toString().trim()}'.trim();
  }

  // ═══════════════════════════════════════════════════════════════
  // COMPANY ID — sourced from the TIAM `/login` response
  //
  //   user.company_id   (snake_case — current IDP convention)
  //   user.companyId    (camelCase — fallback in case the IDP changes)
  //
  // Returns null when:
  //   • no user is saved (logged out / first launch)
  //   • the user object has no `company_id` / `companyId` field
  //     (e.g. DRIVER_FREELANCE who isn't tied to a company)
  //   • the value is empty / "null" string
  //
  // The null value is then forwarded AS-IS to OrderService.assignDriver,
  // which sends `"companyId": null` in the JSON body — the backend
  // must accept this and treat it as "no company".
  // ═══════════════════════════════════════════════════════════════
  static Future<String?> getCompanyId() async {
    final user = await getUser();
    if (user == null) return null;

    // Accept both snake_case (current) and camelCase (defensive) shapes.
    final raw = user['company_id'] ?? user['companyId'];
    if (raw == null) return null;

    final s = raw.toString().trim();
    if (s.isEmpty || s == 'null') return null;
    return s;
  }

  static Future<void> clearUser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userDataKey);
    await prefs.remove(_roleNameKey);
    await prefs.remove(_driverIdKey);
    await prefs.remove(_deviceInfoKey);
  }
}
