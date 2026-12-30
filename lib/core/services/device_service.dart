// lib/core/services/device_service.dart
import 'dart:io';
import 'dart:math';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'location_service.dart';

class DeviceService {
  DeviceService._();

  static final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();
  static final NetworkInfo _networkInfo = NetworkInfo();

  // Stable install-scoped identity for the TNOT device registry.
  // (Driver app has no flutter_secure_storage / uuid — SharedPreferences
  //  + a secure random hex id give the same guarantee without new deps.)
  static const String _stableIdKey = 'app_device_id';
  static const MethodChannel _native =
      MethodChannel('com.transitoo.driver/app_update');

  /// Persisted device id — survives restarts, unique per install.
  static Future<String> getStableDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_stableIdKey);
    if (id == null || id.isEmpty) {
      final rnd = Random.secure();
      final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
      id = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      await prefs.setString(_stableIdKey, id);
      print('[DeviceService] Generated stable deviceId: $id');
    }
    return id;
  }

  /// ANDROID_ID (SSAID) — survives app reinstall on the same phone.
  /// Resets only on factory reset. Secondary device identity.
  static Future<String?> getAndroidId() async {
    if (!Platform.isAndroid) return null;
    try {
      final id = await _native.invokeMethod<String>('getAndroidId');
      return (id == null || id.isEmpty) ? null : id;
    } catch (e) {
      print('[DeviceService] getAndroidId error: $e');
      return null;
    }
  }

  static Future<String> getDeviceName() async {
    try {
      if (Platform.isAndroid) {
        final info = await _deviceInfo.androidInfo;
        return '${info.manufacturer} ${info.model}'.trim();
      } else if (Platform.isIOS) {
        final info = await _deviceInfo.iosInfo;
        return info.name;
      }
    } catch (e) {
      print('[DeviceService] getDeviceName error: $e');
    }
    return 'Unknown Device';
  }

  static Future<String> getDeviceType() async {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return 'unknown';
  }

  /// Full hardware profile sent to the TNOT device registry
  /// (same shape as the client_app).
  static Future<Map<String, dynamic>> getDeviceProfile() async {
    final deviceId = await getStableDeviceId();
    final androidId = await getAndroidId();
    final map = <String, dynamic>{
      'device_id': deviceId,
      'android_id': androidId,
      'platform': await getDeviceType(),
      'device_name': await getDeviceName(),
    };
    try {
      if (Platform.isAndroid) {
        final info = await _deviceInfo.androidInfo;
        final sig =
            '${info.brand}|${info.manufacturer}|${info.model}|${info.device}|${info.hardware}';
        map.addAll({
          'brand': info.brand,
          'model': info.model,
          'manufacturer': info.manufacturer,
          'os_version': info.version.release,
          'sdk_int': info.version.sdkInt,
          'hardware_signature': sig.length > 250 ? sig.substring(0, 250) : sig,
        });
      } else if (Platform.isIOS) {
        final info = await _deviceInfo.iosInfo;
        map.addAll({
          'brand': 'Apple',
          'model': info.model,
          'manufacturer': 'Apple',
          'os_version': info.systemVersion,
          'hardware_signature': info.identifierForVendor ?? '',
        });
      }
    } catch (e) {
      print('[DeviceService] getDeviceProfile error: $e');
    }
    return map;
  }

  // ═══════════════════════════════════════════════════════
  // EXISTING TDS HEARTBEAT CONTRACT — UNCHANGED
  // ═══════════════════════════════════════════════════════
  static Future<Map<String, dynamic>> getDeviceInfo() async {
    String deviceId = 'unknown';
    String deviceName = 'Unknown Device';
    String deviceType = 'UNKNOWN';
    String ipAddress = '0.0.0.0';
    try {
      ipAddress = await _networkInfo.getWifiIP() ?? '0.0.0.0';
    } catch (_) {
      // keep fallback
    }

    final result = <String, dynamic>{
      'device_id': deviceId,
      'device_name': deviceName,
      'device_type': deviceType,
      'ip_address': ipAddress,
    };

    // Get location and add as doubles
    try {
      final position = await LocationService.getCurrentPosition();
      if (position != null) {
        result['latitude'] = position.latitude;
        result['longitude'] = position.longitude;
      }
    } catch (e) {
      print('[DeviceService] Location fetch failed: $e');
    }

    if (Platform.isAndroid) {
      final androidInfo = await _deviceInfo.androidInfo;
      result['device_id'] = 'android-${androidInfo.id}';
      result['device_name'] = '${androidInfo.manufacturer} ${androidInfo.model}';
      result['device_type'] = 'ANDROID';
    } else if (Platform.isIOS) {
      final iosInfo = await _deviceInfo.iosInfo;
      result['device_id'] = 'ios-${iosInfo.identifierForVendor ?? 'unknown'}';
      result['device_name'] = '${iosInfo.name} ${iosInfo.model}';
      result['device_type'] = 'IOS';
    }
    return result;
  }
}