// lib/core/services/geocoding_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;

class GeocodingService {
  GeocodingService._();

  static final Map<String, String> _cache = {};
  static DateTime? _lastRequestTime;

  /// Converts coordinates to a short human-readable address
  /// using OpenStreetMap Nominatim (free, max 1 req/sec).
  static Future<String> reverseGeocode(double lat, double lng) async {
    final key = '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}';

    // Return cached result
    final cached = _cache[key];
    if (cached != null) return cached;

    // Rate limiting: Nominatim max 1 request/sec
    if (_lastRequestTime != null) {
      final elapsed = DateTime.now().difference(_lastRequestTime!);
      if (elapsed.inMilliseconds < 1100) {
        await Future.delayed(
          Duration(milliseconds: 1100 - elapsed.inMilliseconds),
        );
      }
    }

    try {
      _lastRequestTime = DateTime.now();

      final url = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?lat=$lat&lon=$lng&format=jsonv2&addressdetails=1',
      );

      final response = await http.get(url, headers: {
        'User-Agent': 'TransitooDriverApp/1.0',
      }).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final address =
            data['address'] as Map<String, dynamic>? ?? {};

        final parts = <String>[];

        // Street-level name
        final road = address['road']?.toString();
        final neighbourhood = address['neighbourhood']?.toString();
        final quarter = address['quarter']?.toString();
        final suburb = address['suburb']?.toString();

        if (road != null && road.isNotEmpty) {
          parts.add(road);
        } else if (neighbourhood != null && neighbourhood.isNotEmpty) {
          parts.add(neighbourhood);
        } else if (quarter != null && quarter.isNotEmpty) {
          parts.add(quarter);
        } else if (suburb != null && suburb.isNotEmpty) {
          parts.add(suburb);
        }

        // City-level
        final city = address['city']?.toString() ??
            address['town']?.toString() ??
            address['village']?.toString();
        if (city != null && city.isNotEmpty) {
          parts.add(city);
        }

        String result;
        if (parts.isNotEmpty) {
          result = parts.join(', ');
        } else {
          // Fallback: first 3 segments of display_name
          final displayName = data['display_name']?.toString() ?? '';
          final segments = displayName.split(',');
          result = segments.take(3).join(',').trim();
          if (result.isEmpty) result = 'Unknown location';
        }

        _cache[key] = result;
        return result;
      }
    } catch (e) {
      print('[GeocodingService] Error for ($lat, $lng): $e');
    }

    _cache[key] = 'Nearby location';
    return 'Nearby location';
  }

  static void clearCache() => _cache.clear();
}