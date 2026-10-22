// lib/core/services/auth_service.dart
// Auth service — login with OTP support, role gating, token persistence.
// Device registration is handled by PostLoginLoadingScreen with retry.

import 'dart:async';
import 'dart:convert';
import 'dart:io'; // For SocketException categorization
import 'package:driver_app/core/services/background_location_service.dart';
import 'package:driver_app/core/services/device_service.dart';
import 'package:driver_app/core/services/kyc_service.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_constants.dart';
import 'user_service.dart';
import 'vehicle_service.dart';

class AuthService {
  // ═══════════════════════════════════════════════════════
  // ERROR TAXONOMY — consumed by the UI layer to map
  // technical failures to human-friendly, actionable copy.
  // ═══════════════════════════════════════════════════════
  static const String errorNetworkUnreachable = 'network_unreachable';
  static const String errorServerTimeout = 'server_timeout';
  static const String errorServerError = 'server_error';
  static const String errorInvalidCredentials = 'invalid_credentials';
  static const String errorTooManyAttempts = 'too_many_attempts';
  static const String errorAccountLocked = 'account_locked';
  static const String errorUnknown = 'unknown';

  /// Login with email/password. Optionally pass [otp] for 2FA flow.
  /// Returns { success, requiresOtp?, message, errorType?, data? }
  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
    String? otp,
  }) async {
    final body = <String, String>{'email': email, 'password': password};

    if (otp != null && otp.isNotEmpty) {
      body['otp'] = otp;
    }

    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.loginEndpoint),
            headers: {
              'accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(ApiConstants.requestTimeout);

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      if (response.statusCode == 200) {
        // ── OTP flow: server wants a verification code ──
        if (data['message']
                ?.toString()
                .toLowerCase()
                .contains('otp sent') ==
            true) {
          return {
            'success': true,
            'requiresOtp': true,
            'message': data['message'],
          };
        }

        final token = data['token'] as String?;
        final user = data['user'] as Map<String, dynamic>?;
        final roleName = (data['role_name'] ?? '').toString().toUpperCase();

        // ── ROLE GATE: only DRIVER and DRIVER_FREELANCE can use this app ──
        final allowedRoles = {'DRIVER', 'DRIVER_FREELANCE'};
        if (!allowedRoles.contains(roleName)) {
          print('[AUTH_SERVICE] Blocked login — role is "$roleName", expected DRIVER or DRIVER_FREELANCE');
          return {
            'success': false,
            'errorType': errorAccountLocked,
            'message':
                'Access denied. This application is restricted to drivers only.',
          };
        }

        // ── Persist auth data ──
        if (token != null) await _saveToken(token);
        if (user != null) await UserService.saveUser(user);
        // ── FIX: drop any previous driver's vehicle cache ──
        await VehicleService.clearVehicleCache();
        await UserService.saveRoleName(roleName);

        // ── Save device info for background location service ──
        final deviceInfo = await DeviceService.getDeviceInfo();
        await UserService.saveDeviceInfo(deviceInfo);

        print('[AUTH_SERVICE] Login successful for DRIVER: ${user?['id']}');

        return {
          'success': true,
          'requiresOtp': false,
          'data': data,
        };
      }

      // ── Categorize HTTP errors so the UI never shows raw status codes ──
      String errorType;
      switch (response.statusCode) {
        case 401:
          errorType = errorInvalidCredentials;
          break;
        case 403:
          errorType = errorAccountLocked;
          break;
        case 429:
          errorType = errorTooManyAttempts;
          break;
        case 500:
        case 502:
        case 503:
        case 504:
          errorType = errorServerError;
          break;
        default:
          errorType = errorUnknown;
      }

      return {
        'success': false,
        'errorType': errorType,
        'message': data['message'] ?? 'Login failed',
      };
    } on TimeoutException catch (_) {
      return {
        'success': false,
        'errorType': errorServerTimeout,
        'message': 'Request timed out',
      };
    } on FormatException catch (_) {
      // Server returned non-JSON (often an HTML error page). Never show HTML to the user.
      return {
        'success': false,
        'errorType': errorServerError,
        'message': 'Invalid server response',
      };
    } catch (e) {
      final errorString = e.toString().toLowerCase();
      final isNetworkError = e is SocketException ||
          errorString.contains('socketexception') ||
          errorString.contains('failed host lookup') ||
          errorString.contains('network is unreachable') ||
          errorString.contains('clientexception');

      if (isNetworkError) {
        return {
          'success': false,
          'errorType': errorNetworkUnreachable,
          'message': 'No internet connection',
        };
      }

      // Log the technical detail for debugging, but never leak it upstairs.
      print('[AUTH_SERVICE] Unhandled error: $e');
      return {
        'success': false,
        'errorType': errorUnknown,
        'message': 'Unexpected error',
      };
    }
  }

  // ── Check KYC status after login (kept for reuse) ──
  static Future<Map<String, dynamic>> checkKycAfterLogin() async {
    print('[AUTH_SERVICE] Checking KYC status after login');

    final token = await getToken();
    final user = await UserService.getUser();
    final driverId = user?['id']?.toString();

    print(
        '[AUTH_SERVICE] driverId: $driverId, token present: ${token != null}');

    if (token == null || driverId == null) {
      return {
        'success': false,
        'needsKyc': false,
        'message': 'Missing auth data',
      };
    }

    final result = await KycService.checkKycStatus(
      driverId: driverId,
      token: token,
    );

    print(
        '[AUTH_SERVICE] KYC check result: success=${result['success']}, hasDocuments=${result['hasDocuments']}');

    if (result['success'] == true) {
      final hasDocuments = result['hasDocuments'] as bool;
      return {
        'success': true,
        'needsKyc': !hasDocuments,
        'message': result['message'],
      };
    }

    return {
      'success': false,
      'needsKyc': false,
      'message': result['message'],
    };
  }

  // ── Token helpers ──

  static Future<void> _saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_token', token);
  }

  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token');
  }

  static Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

    static Future<void> logout() async {
    await BackgroundLocationService.instance.stop();

    // ── FIX: clear vehicle cache so next driver never sees this car ──
    await VehicleService.clearVehicleCache();

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    await UserService.clearUser();
    print('[AUTH_SERVICE] Logout complete — vehicle cache cleared');
  }
}