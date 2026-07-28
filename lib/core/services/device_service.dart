// lib/core/services/device_service.dart
import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'location_service.dart';

class DeviceService {
  DeviceService._();

  static final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();
  static final NetworkInfo _networkInfo = NetworkInfo();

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