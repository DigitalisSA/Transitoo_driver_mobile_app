// lib/core/services/stats_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';

class StatsService {
  StatsService._();

  /// Fetch total trips count for a driver from the order service.
  /// Counts all orders where driverId matches.
  static Future<int> getTripCount({
    required String driverId,
    required String token,
  }) async {
    try {
      final uri = Uri.parse(ApiConstants.ordersByDriverEndpoint(driverId));
      print('[StatsService] GET $uri');

      final response = await http.get(
        uri,
        headers: {
          'accept': '*/*',
          'Authorization': 'Bearer $token',
        },
      ).timeout(ApiConstants.requestTimeout);

      print('[StatsService] Orders status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);

        List<dynamic> orders;
        if (decoded is Map<String, dynamic> && decoded['data'] is List) {
          orders = decoded['data'] as List<dynamic>;
        } else if (decoded is List) {
          orders = decoded;
        } else {
          print('[StatsService] Unexpected orders response structure');
          return 0;
        }

        // Count orders assigned to this driver
        final count = orders.where((o) {
          if (o is Map<String, dynamic>) {
            final oid = o['driverId']?.toString();
            return oid == driverId;
          }
          return false;
        }).length;

        print('[StatsService] Trip count for driver $driverId: $count (total orders: ${orders.length})');
        return count;
      }

      print('[StatsService] Orders fetch failed: ${response.statusCode}');
      return 0;
    } catch (e) {
      print('[StatsService] getTripCount error: $e');
      return 0;
    }
  }

  /// Fetch average rating for a driver from the ratings/stats endpoint.
  static Future<double?> getAverageRating({
    required String driverId,
    required String token,
  }) async {
    try {
      final uri = Uri.parse(ApiConstants.driverRatingsStatsEndpoint(driverId));
      print('[StatsService] GET $uri');

      final response = await http.get(
        uri,
        headers: {
          'accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(ApiConstants.requestTimeout);

      print('[StatsService] Rating stats status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);

        if (decoded is Map<String, dynamic> && decoded['data'] is Map) {
          final data = decoded['data'] as Map<String, dynamic>;
          final avg = data['average_rating'];
          if (avg != null) {
            final rating = (avg is double) ? avg : double.tryParse(avg.toString()) ?? 0.0;
            print('[StatsService] Average rating: $rating (${data['total_ratings']} total)');
            return rating;
          }
        }
      }

      print('[StatsService] Rating stats fetch failed: ${response.statusCode}');
      return null;
    } catch (e) {
      print('[StatsService] getAverageRating error: $e');
      return null;
    }
  }
}