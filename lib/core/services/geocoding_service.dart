// lib/core/services/geocoding_service.dart
// Reverse geocoding via OpenStreetMap Nominatim (free, max 1 req/s).
//
// FIXES (real-address bug):
//  1. Returns NULL on failure instead of hardcoded English 'Nearby
//     location' — the UI decides the localized fallback.
//  2. Failures are NEVER cached → a later visit retries the network.
//  3. All lookups are serialized through a queue with 1.1 s spacing,
//     so pickup + dropoff resolving concurrently still respects the
//     Nominatim usage policy.
//  4. Proper User-Agent (contact e-mail) + Accept-Language header so
//     addresses come back in the driver's language (EN / FR).
//  5. Invalid coordinates (0,0 / out of range) are rejected BEFORE
//     any network call.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class GeocodingService {
  GeocodingService._();

  static const String _baseUrl = 'https://nominatim.openstreetmap.org/reverse';
  static const String _userAgent =
      'TransitooDriverApp/1.0 (Android; contact: support@digitalissa.com)';
  static const Duration _timeout = Duration(seconds: 10);
  static const Duration _minSpacing = Duration(milliseconds: 1100);

  /// Successful lookups ONLY. Key = "lat,lng:lang" (5 decimals ≈ 1 m).
  static final Map<String, String> _cache = {};

  /// Serializes network lookups (Nominatim policy: max 1 request/second).
  static Future<void> _queue = Future<void>.value();
  static DateTime? _lastRequestAt;

  /// Short human-readable address, or NULL when it could not be resolved.
  /// Never throws. Never caches failures.
  static Future<String?> reverseGeocode(
    double lat,
    double lng, {
    String languageCode = 'en',
  }) {
    if (!_isValid(lat, lng)) return Future.value(null);

    final key = _key(lat, lng, languageCode);
    final cached = _cache[key];
    if (cached != null) return Future.value(cached);

    final completer = Completer<String?>();
    _queue = _queue.then((_) async {
      // A previously queued call may have filled the cache while we waited.
      final hit = _cache[key];
      if (hit != null) {
        completer.complete(hit);
        return;
      }
      try {
        final last = _lastRequestAt;
        if (last != null) {
          final elapsed = DateTime.now().difference(last);
          if (elapsed < _minSpacing) {
            await Future<void>.delayed(_minSpacing - elapsed);
          }
        }
        _lastRequestAt = DateTime.now();

        final address = await _fetch(lat, lng, languageCode);
        if (address != null && address.isNotEmpty) {
          _cache[key] = address; // success only
        }
        completer.complete(address);
      } catch (e) {
        print('[GeocodingService] error ($lat, $lng): $e');
        if (!completer.isCompleted) completer.complete(null);
      }
    });
    return completer.future;
  }

  static Future<String?> _fetch(
    double lat,
    double lng,
    String languageCode,
  ) async {
    final uri = Uri.parse(_baseUrl).replace(queryParameters: {
      'lat': '$lat',
      'lon': '$lng',
      'format': 'jsonv2',
      'addressdetails': '1',
      'zoom': '18',
    });

    final response = await http.get(uri, headers: {
      'User-Agent': _userAgent,
      'Accept': 'application/json',
      'Accept-Language': languageCode,
    }).timeout(_timeout);

    if (response.statusCode != 200) {
      print('[GeocodingService] HTTP ${response.statusCode} for ($lat, $lng)');
      return null;
    }

    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic>) return null;

    final parts = <String>[];
    final address = data['address'];
    if (address is Map<String, dynamic>) {
      final road = address['road']?.toString();
      final house = address['house_number']?.toString();
      final local = (address['neighbourhood'] ??
              address['quarter'] ??
              address['suburb'] ??
              address['city_district'])
          ?.toString();
      final city = (address['city'] ??
              address['town'] ??
              address['village'] ??
              address['municipality'])
          ?.toString();

      if (road != null && road.isNotEmpty) {
        parts.add(house != null && house.isNotEmpty ? '$house $road' : road);
      } else if (local != null && local.isNotEmpty) {
        parts.add(local);
      }
      if (city != null && city.isNotEmpty && !parts.contains(city)) {
        parts.add(city);
      }
    }

    if (parts.isNotEmpty) return parts.join(', ');

    // Fallback: first 3 segments of display_name.
    final display = data['display_name']?.toString() ?? '';
    final fallback = display
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(3)
        .join(', ');
    return fallback.isEmpty ? null : fallback;
  }

  static bool _isValid(double lat, double lng) {
    if (!lat.isFinite || !lng.isFinite) return false;
    if (lat == 0 && lng == 0) return false;
    return lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;
  }

  static String _key(double lat, double lng, String lang) =>
      '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}:$lang';

  static void clearCache() => _cache.clear();
}