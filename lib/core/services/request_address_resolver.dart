// lib/core/services/request_address_resolver.dart
//
// SINGLE SOURCE OF TRUTH for "which address do we SHOW for an order point".
//
// Priority:
//   1. Explicit, USABLE address fields from the payload / API
//      (placeholders like 'Pickup Location' and raw coordinate strings
//      like '3.86661, 11.538 -> 3.89707, 11.5038' are rejected).
//   2. Reverse geocoding of the point's coordinates (cached, EN/FR).
//   3. null → the caller displays its own localized fallback.
//
// Used by: MultiRequestAlertModal, RequestAlertModal (legacy),
// ActiveDeliveryScreen, HomeScreen (recent orders).
import 'package:latlong2/latlong.dart';

import '../models/driver_request.dart';
import 'geocoding_service.dart';

class ResolvedOrderAddresses {
  final String? pickup;
  final String? dropoff;
  const ResolvedOrderAddresses({this.pickup, this.dropoff});
}

class RequestAddressResolver {
  RequestAddressResolver._();

  /// Known placeholder / fallback strings that must NEVER be shown
  /// as if they were a real address (EN + FR, case-insensitive).
  static const Set<String> _placeholders = {
    'pickup location',
    'drop-off location',
    'dropoff location',
    'pickup',
    'drop-off',
    'dropoff',
    'n/a',
    'unknown',
    'null',
    'string',
    'nearby location',
    'unknown location',
    'current location',
    'loading address...',
    'loading pickup...',
    'loading drop-off...',
    'point de départ',
    'point d\'arrivée',
    'prise en charge',
    'livraison',
    'emplacement à proximité',
    'emplacement inconnu',
  };

  static final RegExp _coordPair =
      RegExp(r'^-?\d{1,3}(\.\d+)?\s*,\s*-?\d{1,3}(\.\d+)?$');

  /// True for 'lat,lng', 'lat,lng -> lat,lng', 'lat,lng|lat,lng',
  /// 'lat,lng,lat,lng' and empty strings.
  static bool looksLikeCoordinates(String value) {
    final t = value.trim();
    if (t.isEmpty) return true;
    final segments = t.split(RegExp(r'->|\|'));
    if (segments.every((s) => _coordPair.hasMatch(s.trim()))) return true;
    final nums = t.split(',');
    if (nums.length == 4 &&
        nums.every((n) => double.tryParse(n.trim()) != null)) {
      return true;
    }
    return false;
  }

  /// A displayable place name: not empty, not a placeholder,
  /// not a bare number, not coordinates.
  static bool isUsableName(String? value) {
    if (value == null) return false;
    final t = value.trim();
    if (t.length < 3) return false;
    if (_placeholders.contains(t.toLowerCase())) return false;
    if (double.tryParse(t) != null) return false;
    if (looksLikeCoordinates(t)) return false;
    return true;
  }

  /// Joins the usable parts into "name, street, city" (deduplicated).
  /// Returns null when NOTHING is usable.
  static String? buildAddress({String? name, String? street, String? city}) {
    final parts = <String>[];
    for (final p in [name, street, city]) {
      if (isUsableName(p)) {
        final v = p!.trim();
        if (!parts.any((e) => e.toLowerCase() == v.toLowerCase())) {
          parts.add(v);
        }
      }
    }
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// Resolves ONE point: explicit address → geocode → null.
  static Future<String?> resolvePoint({
    String? name,
    String? street,
    String? city,
    LatLng? point,
    String languageCode = 'en',
  }) async {
    final explicit = buildAddress(name: name, street: street, city: city);
    if (explicit != null) return explicit;
    if (point == null) return null;
    return GeocodingService.reverseGeocode(
      point.latitude,
      point.longitude,
      languageCode: languageCode,
    );
  }

  /// Resolves BOTH points of a request. Overrides let the delivery
  /// screen prefer the authoritative TOS order coordinates / addresses
  /// over the (possibly partial) socket payload.
  static Future<ResolvedOrderAddresses> resolveForRequest(
    DriverRequest request, {
    LatLng? pickupPointOverride,
    LatLng? dropoffPointOverride,
    String? pickupNameOverride,
    String? dropoffNameOverride,
    String languageCode = 'en',
  }) async {
    final results = await Future.wait([
      resolvePoint(
        name: isUsableName(pickupNameOverride)
            ? pickupNameOverride
            : request.pickupAddressName,
        street: request.pickupAddressStreet,
        city: request.pickupAddressCity,
        point: pickupPointOverride ?? request.pickupLocation,
        languageCode: languageCode,
      ),
      resolvePoint(
        name: isUsableName(dropoffNameOverride)
            ? dropoffNameOverride
            : request.dropoffAddressName,
        street: request.dropoffAddressStreet,
        city: request.dropoffAddressCity,
        point: dropoffPointOverride ?? request.dropoffLocation,
        languageCode: languageCode,
      ),
    ]);
    return ResolvedOrderAddresses(pickup: results[0], dropoff: results[1]);
  }
}