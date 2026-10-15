// lib/core/services/kyc_service.dart
// KYC document checking, requirements fetching, and upload service.

import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import '../constants/api_constants.dart';
import 'user_service.dart';

class KycService {
  KycService._();

  // ── Check if driver has submitted KYC documents ──
  static Future<Map<String, dynamic>> checkKycStatus({
    required String driverId,
    required String token,
  }) async {
    print('[KYC_SERVICE] Checking KYC status for driverId: $driverId');

    try {
      final response = await http
          .get(
            Uri.parse(ApiConstants.checkDriverkycStatus(driverId)),
            headers: {
              'accept': '*/*',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(ApiConstants.requestTimeout);

      print('[KYC_SERVICE] checkKycStatus response: ${response.statusCode}');
      print('[KYC_SERVICE] checkKycStatus body: ${response.body}');

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200) {
        return {
          'success': true,
          'data': body['data'] ?? {},
          'hasDocuments': body['data']?['has_documents'] ?? false,
          'documentsCount': body['data']?['documents_count'] ?? 0,
          'message': body['data']?['message'] ?? 'No KYC profile found',
        };
      }

      return {
        'success': false,
        'message': body['message'] ?? 'Failed to check KYC status',
      };
    } catch (e) {
      print('[KYC_SERVICE] checkKycStatus error: $e');
      return {'success': false, 'message': 'KYC check error: $e'};
    }
  }

  // ── Fetch required document types for DRIVER ──
  static Future<Map<String, dynamic>> getDocumentRequirements({
    required String token,
  }) async {
    print('[KYC_SERVICE] Fetching document requirements for DRIVER');

    try {
      final response = await http
          .get(
            Uri.parse(
              '${ApiConstants.profilerUrl}/api/document-requirements?owner_type=DRIVER',
            ),
            headers: {
              'accept': '*/*',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(ApiConstants.requestTimeout);

      print('[KYC_SERVICE] getDocumentRequirements response: ${response.statusCode}');
      print('[KYC_SERVICE] getDocumentRequirements body: ${response.body}');

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200) {
        final List<dynamic> requirements = body['data'] ?? [];
        print('[KYC_SERVICE] Found ${requirements.length} document requirements');

        return {
          'success': true,
          'data': requirements,
          'requirements': requirements,
        };
      }

      return {
        'success': false,
        'message': body['message'] ?? 'Failed to fetch requirements',
      };
    } catch (e) {
      print('[KYC_SERVICE] getDocumentRequirements error: $e');
      return {'success': false, 'message': 'Requirements fetch error: $e'};
    }
  }

  // ── Upload KYC documents (multipart) ──
  static Future<Map<String, dynamic>> uploadDocuments({
    String? driverId,
    required List<Map<String, dynamic>> documents, // {requirement_id, file}
    required String token,
  }) async {
    // Resolve driver_id from param or UserService
    final resolvedDriverId = driverId ?? await UserService.getDriverId();
    if (resolvedDriverId == null || resolvedDriverId.isEmpty) {
      return {
        'success': false,
        'message': 'Driver ID not found. Please log in again.',
      };
    }

    print('[KYC_SERVICE] Uploading ${documents.length} documents for driverId: $resolvedDriverId');

    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${ApiConstants.profilerUrl}/api/drivers/upload-documents'),
      );

      // Headers
      request.headers['accept'] = 'application/json';
      request.headers['Authorization'] = 'Bearer $token';

      // Add driver_id field
      request.fields['driver_id'] = resolvedDriverId;

      // Add each document file
      for (int i = 0; i < documents.length; i++) {
        final doc = documents[i];
        final requirementId = doc['requirement_id'] as String;
        final file = doc['file'] as File;

        print('[KYC_SERVICE] Adding document[$i]: requirement_id=$requirementId, file=${file.path}');

        request.fields['documents[$i].requirement_id'] = requirementId;

        final fileStream = http.ByteStream(file.openRead());
        final fileLength = await file.length();

        final multipartFile = http.MultipartFile(
          'documents[$i].file',
          fileStream,
          fileLength,
          filename: file.path.split('/').last,
          contentType: MediaType('image', 'jpeg'),
        );

        request.files.add(multipartFile);
      }

      print('[KYC_SERVICE] Sending multipart request...');
      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 60),
      );

      final response = await http.Response.fromStream(streamedResponse);
      print('[KYC_SERVICE] uploadDocuments response: ${response.statusCode}');
      print('[KYC_SERVICE] uploadDocuments body: ${response.body}');

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200 || response.statusCode == 201) {
        return {
          'success': true,
          'data': body,
          'message': body['message'] ?? 'Documents uploaded successfully',
        };
      }

      return {
        'success': false,
        'message': body['message'] ?? 'Failed to upload documents',
      };
    } catch (e) {
      print('[KYC_SERVICE] uploadDocuments error: $e');
      return {'success': false, 'message': 'Upload error: $e'};
    }
  }

  // ── Fetch pending KYC profiles ──
  static Future<Map<String, dynamic>> getPendingKycProfiles({
    required String token,
  }) async {
    print('[KYC_SERVICE] Fetching pending KYC profiles');

    try {
      final response = await http
          .get(
            Uri.parse('${ApiConstants.profilerUrl}/api/kyc/pending'),
            headers: {
              'accept': '*/*',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(ApiConstants.requestTimeout);

      print('[KYC_SERVICE] getPendingKycProfiles response: ${response.statusCode}');

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200) {
        return {
          'success': true,
          'data': body['data'] ?? [],
        };
      }

      return {
        'success': false,
        'message': body['message'] ?? 'Failed to fetch pending KYC profiles',
      };
    } catch (e) {
      print('[KYC_SERVICE] getPendingKycProfiles error: $e');
      return {'success': false, 'message': 'Fetch error: $e'};
    }
  }

  // Uses /api/kyc/pending to find the real kyc_status (PENDING, APPROVED, etc.)
  static Future<Map<String, dynamic>> getDriverKycStatus({
    required String driverId,
    required String token,
  }) async {
    print('[KYC_SERVICE] Getting real KYC status for driver: $driverId');

    try {
      final response = await http
          .get(
            Uri.parse('${ApiConstants.profilerUrl}/api/kyc/pending'),
            headers: {
              'accept': '*/*',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(ApiConstants.requestTimeout);

      print('[KYC_SERVICE] getDriverKycStatus response: ${response.statusCode}');

      final body = response.body.isNotEmpty ? jsonDecode(response.body) : {};

      if (response.statusCode == 200) {
        final List<dynamic> profiles = body['data'] ?? [];

        // Find the driver's profile
        final profile = profiles.cast<Map<String, dynamic>>().firstWhere(
          (p) => p['owner_type'] == 'DRIVER' && p['owner_id'] == driverId,
          orElse: () => {},
        );

        if (profile.isNotEmpty) {
          final kycStatus = profile['kyc_status'] ?? 'PENDING';
          final documents = profile['documents'] as List? ?? [];
          
          print('[KYC_SERVICE] Found KYC status: $kycStatus, docs: ${documents.length}');

          return {
            'success': true,
            'kycStatus': kycStatus,
            'hasDocuments': documents.isNotEmpty,
            'documentsCount': documents.length,
            'profile': profile,
          };
        }

        // No profile found - driver hasn't submitted any KYC
        print('[KYC_SERVICE] No KYC profile found for driver');
        return {
          'success': true,
          'kycStatus': 'NOT_SUBMITTED',
          'hasDocuments': false,
          'documentsCount': 0,
          'profile': null,
        };
      }

      return {
        'success': false,
        'message': body['message'] ?? 'Failed to fetch KYC status',
      };
    } catch (e) {
      print('[KYC_SERVICE] getDriverKycStatus error: $e');
      return {'success': false, 'message': 'KYC status error: $e'};
    }
  }

  // ── Secondary KYC check (TIAM driver-applications) ──
// Used when the primary profiler check is missing/empty/failed.
// complete == true && identity_complete == true → KYC is done.
static Future<Map<String, dynamic>> checkDriverApplicationKyc({
  required String driverId,
  required String token,
}) async {
  print('[KYC_SERVICE] Checking TIAM driver-application KYC for: $driverId');

  try {
    final response = await http
        .get(
          Uri.parse(ApiConstants.driverApplicationKycDocumentsEndpoint(driverId)),
          headers: {
            'accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        )
        .timeout(ApiConstants.requestTimeout);

    print('[KYC_SERVICE] checkDriverApplicationKyc status: ${response.statusCode}');
    print('[KYC_SERVICE] checkDriverApplicationKyc body: ${response.body}');

    if (response.statusCode != 200 || response.body.isEmpty) {
      return {
        'success': false,
        'complete': false,
        'identityComplete': false,
        'message': 'No KYC documents response',
      };
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final data = body['data'] as Map<String, dynamic>? ?? {};

    final complete = data['complete'] == true;
    final identityComplete = data['identity_complete'] == true;

    print(
      '[KYC_SERVICE] TIAM KYC → complete=$complete, identity_complete=$identityComplete',
    );

    return {
      'success': true,
      'complete': complete,
      'identityComplete': identityComplete,
      'licenseComplete': data['license_complete'] == true,
      'submitted': data['submitted'] == true,
      'driverStatus': data['driver_status']?.toString(),
      'data': data,
      'message': complete && identityComplete
          ? 'KYC complete'
          : 'KYC incomplete',
    };
  } catch (e) {
    print('[KYC_SERVICE] checkDriverApplicationKyc error: $e');
    return {
      'success': false,
      'complete': false,
      'identityComplete': false,
      'message': 'TIAM KYC check error: $e',
    };
  }
}
}

  