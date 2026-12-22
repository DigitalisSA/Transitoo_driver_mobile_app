// lib/core/services/wallet_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';

class WalletService {
  WalletService._();

  static Future<Map<String, dynamic>> checkWalletExists({
    required String ownerId,
    required String token,
  }) async {
    try {
      final response = await http.get(
        Uri.parse(ApiConstants.checkWalletEndpoint(ownerId)),
        headers: {
          'accept': '*/*',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        return {'success': true, 'data': body['data']};
      } else if (response.statusCode == 404) {
        return {'success': false, 'notFound': true, 'message': 'Wallet not found'};
      } else {
        return {'success': false, 'notFound': false, 'message': 'Failed to check wallet'};
      }
    } catch (e) {
      return {'success': false, 'notFound': false, 'message': 'Network error: $e'};
    }
  }

  /// Reads the driver's CURRENT points balance (single GET).
  /// TWS sends DECIMAL as STRING ("12000.00") — parsed defensively.
  /// Returns null when the wallet cannot be read (network / not found),
  /// so the caller keeps waiting instead of assuming a zero balance.
  static Future<double?> getPointsBalance({
    required String ownerId,
    required String token,
  }) async {
    final res = await checkWalletExists(ownerId: ownerId, token: token);
    if (res['success'] == true && res['data'] is Map) {
      return _toNum((res['data'] as Map)['pointsBalance']);
    }
    return null;
  }

  static double? _toNum(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.replaceAll(',', '').trim());
    return null;
  }

  static Future<Map<String, dynamic>> createWallet({
    required String ownerId,
    required String ownerType,
    required String phoneNumber,
    required String token,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(ApiConstants.createWalletEndpoint),
        headers: {
          'accept': '*/*',
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'ownerId': ownerId,
          'ownerType': ownerType,
          'phoneNumber': phoneNumber,
        }),
      ).timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body);
      if (response.statusCode == 201 || response.statusCode == 200) {
        return {'success': true, 'data': body['data']};
      } else {
        return {'success': false, 'notFound': false, 'message': body['message'] ?? 'Failed to create wallet'};
      }
    } catch (e) {
      return {'success': false, 'notFound': false, 'message': 'Network error: $e'};
    }
  }

  static Future<Map<String, dynamic>> getPointsConfig({required String token}) async {
    try {
      final response = await http.get(
        Uri.parse(ApiConstants.pointsConfigEndpoint),
        headers: {
          'accept': '*/*',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));

      final body = jsonDecode(response.body);
      if (response.statusCode == 200 && body['success'] == true) {
        return {'success': true, 'data': body['data']};
      }
      return {'success': false, 'message': body['message'] ?? 'Failed to fetch points config'};
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// NEW: Initiates a Mobile Money Deposit (DigiPay)
  /// This replaces the old 'purchasePoints' logic.
  /// Returns: { success, status, message, data }
  static Future<Map<String, dynamic>> depositFunds({
    required String walletId,
    required double amount,
    required String phoneNumber,
    required String operator, // "MTNCM" or "ORANGECM"
    required String token,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(ApiConstants.depositEndpoint),
        headers: {
          'accept': '*/*',
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'wallet_id': walletId,
          'amount': amount,
          'phone_number': phoneNumber,
          'operator': operator,
        }),
      ).timeout(const Duration(seconds: 30)); // Longer timeout for payment initiation

      final body = jsonDecode(response.body);
      
      if (response.statusCode == 200 || response.statusCode == 201) {
        // Backend returns { success: true/false, message: "...", data: { ... } }
        // We check the 'success' field inside the body as per your API structure
        if (body['success'] == true) {
           return {
            'success': true, 
            'status': 'SUCCESS',
            'message': body['message'] ?? 'Deposit successful',
            'data': body['data']
          };
        } else {
          // Handle PENDING or FAILED from backend logic
          return {
            'success': false,
            'status': body['data']?['transaction']?['status'] ?? 'UNKNOWN',
            'message': body['message'] ?? 'Deposit failed or pending',
            'data': body['data']
          };
        }
      } else {
        return {
          'success': false,
          'status': 'ERROR',
          'message': body['message'] ?? 'Server error ${response.statusCode}',
        };
      }
    } catch (e) {
      return {'success': false, 'status': 'NETWORK_ERROR', 'message': 'Network error: $e'};
    }
  }
}