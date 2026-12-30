// lib/core/services/access_control_service.dart
// Account + device kill switch — same mechanism as the client_app,
// rebuilt for the driver_app's architecture:
//   • Auth token from AuthService (SharedPreferences), identity from
//     UserService, navigation via NavigationService.navigatorKey.
//   • Registers every device the driver uses (linked to their account).
//   • Checks the block list on launch, login, resume and via socket push.
//   • A blocked state is PERSISTED so airplane mode cannot bypass it.
//   • Blocking is account-level → survives switching to a new phone
//     (ANDROID_ID is sent as the reinstall-proof secondary identity).
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_constants.dart';
import 'navigation_service.dart';
import '../../screens/account_blocked_screen.dart';
import 'auth_service.dart';
import 'device_service.dart';
import 'user_service.dart';

enum AccessVerdict { allowed, blocked, unreachable }

class AccessControlService extends ChangeNotifier with WidgetsBindingObserver {
  AccessControlService._();
  static final AccessControlService instance = AccessControlService._();

  static const String _prefsKey = 'access_block_state';

  bool _blocked = false;
  String? _reason;
  bool _screenShown = false;
  bool _observing = false;
  DateTime? _lastCheck;

  bool get isBlocked => _blocked;
  String? get blockReason => _reason;

  /// Resume checks (the driver app has no AppLifecycleService, so the
  /// service observes the lifecycle itself). Call once from main().
  void start() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) checkNow();
  }

  Map<String, String> _headers(String? token, String deviceId) => {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'X-Device-Id': deviceId,
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  /// Restore persisted block (call from splash before anything else).
  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final j = jsonDecode(raw);
        _blocked = true;
        _reason = j is Map ? j['reason']?.toString() : null;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// App launch: persisted block wins; otherwise register + evaluate.
  Future<bool> onAppStart() async {
    await restore();
    if (_blocked) {
      _showBlockedScreen();
      return true;
    }
    if (!await AuthService.isLoggedIn()) return false;
    return _registerAndEvaluate();
  }

  /// Right after login / post-login tasks succeed.
  Future<bool> onLogin() => _registerAndEvaluate();

  Future<bool> _registerAndEvaluate() async {
    try {
      final token = await AuthService.getToken();
      final profile = await DeviceService.getDeviceProfile();
      final user = await UserService.getUser();
      final pkg = await PackageInfo.fromPlatform();
      final body = <String, dynamic>{
        ...profile,
        'app_version': pkg.version,
        'app_version_code': int.tryParse(pkg.buildNumber) ?? 0,
        // Driver app is socket-only (no FCM) — field kept for registry parity.
        'fcm_token': null,
        'role': await UserService.getRoleName(),
        'driver_id': user?['id']?.toString(),
        'driver_phone': user?['phone']?.toString(),
        'driver_email': user?['email']?.toString(),
        'driver_name': await UserService.getFullName(),
      };

      final res = await http
          .post(
            Uri.parse(ApiConstants.deviceRegisterEndpoint),
            headers: _headers(token, profile['device_id'] as String),
            body: jsonEncode(body),
          )
          .timeout(ApiConstants.requestTimeout);

      final decoded = jsonDecode(res.body);
      final data = decoded is Map ? decoded['data'] : null;
      if (res.statusCode == 200 && data is Map && data['allowed'] == false) {
        await _engage(data['reason']?.toString());
        return true;
      }
      await _clear();
      return false;
    } catch (e) {
      print('[AccessControl] Register/check failed (offline?): $e');
      return _blocked; // keep persisted block; fail-open only when never blocked
    }
  }

  /// Throttled resume check (60 s).
  Future<void> checkNow({bool force = false}) async {
    if (_blocked) return;
    if (!await AuthService.isLoggedIn()) return;
    if (!force &&
        _lastCheck != null &&
        DateTime.now().difference(_lastCheck!) < const Duration(seconds: 60)) {
      return;
    }
    _lastCheck = DateTime.now();
    try {
      final token = await AuthService.getToken();
      final deviceId = await DeviceService.getStableDeviceId();
      final androidId = await DeviceService.getAndroidId();
      final uri = Uri.parse(ApiConstants.accessCheckEndpoint).replace(
        queryParameters: {
          'device_id': deviceId,
          if (androidId != null) 'android_id': androidId,
        },
      );
      final res = await http
          .get(uri, headers: _headers(token, deviceId))
          .timeout(ApiConstants.requestTimeout);
      final decoded = jsonDecode(res.body);
      final data = decoded is Map ? decoded['data'] : null;
      if (res.statusCode == 200 && data is Map) {
        if (data['allowed'] == false) {
          await _engage(data['reason']?.toString());
        } else {
          await _clear();
        }
      }
    } catch (e) {
      print('[AccessControl] Check failed: $e');
    }
  }

  /// Forced live verify — used by the blocked screen's "Check again".
  Future<AccessVerdict> verifyNow() async {
    if (!await AuthService.isLoggedIn()) return AccessVerdict.unreachable;
    try {
      final token = await AuthService.getToken();
      final deviceId = await DeviceService.getStableDeviceId();
      final androidId = await DeviceService.getAndroidId();
      final uri = Uri.parse(ApiConstants.accessCheckEndpoint).replace(
        queryParameters: {
          'device_id': deviceId,
          if (androidId != null) 'android_id': androidId,
        },
      );
      final res = await http
          .get(uri, headers: _headers(token, deviceId))
          .timeout(ApiConstants.requestTimeout);
      final decoded = jsonDecode(res.body);
      final data = decoded is Map ? decoded['data'] : null;
      if (res.statusCode == 200 && data is Map) {
        if (data['allowed'] == false) {
          _reason = data['reason']?.toString() ?? _reason;
          notifyListeners();
          return AccessVerdict.blocked;
        }
        await _clear();
        return AccessVerdict.allowed;
      }
      return AccessVerdict.unreachable;
    } catch (_) {
      return AccessVerdict.unreachable;
    }
  }

  /// Called by the socket when the admin blocks this account live.
  Future<void> handleServerBlock(String? reason) async {
    await _engage(reason);
  }

  Future<void> _engage(String? reason) async {
    _blocked = true;
    _reason = reason ?? _reason;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({'reason': _reason, 'at': DateTime.now().toIso8601String()}),
      );
    } catch (_) {}
    notifyListeners();
    _showBlockedScreen();
  }

  Future<void> _clear() async {
    if (!_blocked) return;
    _blocked = false;
    _reason = null;
    _screenShown = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
    notifyListeners();
  }

  /// Sign-out path from the blocked screen.
  Future<void> clearLocal() async {
    _screenShown = false;
    await _clear();
  }

  void _showBlockedScreen() {
    if (_screenShown) return;
    final nav = NavigationService.navigatorKey.currentState;
    if (nav == null) return;
    _screenShown = true;
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AccountBlockedScreen()),
      (route) => false,
    );
  }

  /// Called when leaving the blocked screen (restored / signed out).
  void screenClosed() => _screenShown = false;

  @override
  void dispose() {
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}