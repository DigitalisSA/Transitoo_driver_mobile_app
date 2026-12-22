// lib/core/models/driver_request.dart
//
// FIXES (real-address bug):
//  1. Address parsing accepts EVERY key shape the backend uses:
//     pickup_address / pickupAddress / pickup_address_name / nested
//     pickup{name,address,street,city} — same for dropoff / delivery /
//     destination.
//  2. Missing names default to NULL (not a placeholder string) so
//     downstream code knows it must geocode.
//  3. If an "address" string is actually a coordinate pair, it is used
//     as a coordinate fallback instead of being displayed as a name.
//  4. copyWith carries RESOLVED address names forward (modal →
//     ActiveDeliveryScreen) without re-geocoding.
//
// ★ RESUME FIX (unknown-client bug):
//  5. copyWith can now also carry clientName / clientPhone — the resume
//     flow (HomeScreen + ActiveDeliveryStore) restores the client
//     identity captured at accept time. TOS order JSON only has
//     clientId, never name/phone.
//  6. fromJson reads client/user via _nestedMap (SAFE). The old
//     json['client']?['name'] THROWS when 'client' is a String
//     (String's [] operator takes an int). Also accepts full_name /
//     phone_number shapes → if the backend ever adds a client object
//     to the order payload, it is picked up with zero app changes.
//  7. fromJson reads 'receivedAt' as a fallback for 'createdAt', so a
//     toJson → fromJson round-trip (ActiveDeliveryStore persistence)
//     keeps the original timestamp instead of resetting it to now.
import 'dart:convert';
import 'package:latlong2/latlong.dart';

class DriverRequest {
  final String eventType;
  final String requestId;
  final String clientName;
  final String clientPhone;
  final String clientPrice;
  final String deliveryLocation;
  final String? serviceType;
  final String? city;
  final DateTime? receivedAt;
  final LatLng? pickupLocation;
  final LatLng? dropoffLocation;
  final String? pickupAddressName;
  final String? pickupAddressStreet;
  final String? pickupAddressCity;
  final String? dropoffAddressName;
  final String? dropoffAddressStreet;
  final String? dropoffAddressCity;
  final String? packageType;
  final String? packageWeight;
  final String? packageSize;
  final double? distanceKm;
  final int? etaMinutes;

  const DriverRequest({
    required this.eventType,
    required this.requestId,
    required this.clientName,
    required this.clientPhone,
    required this.clientPrice,
    required this.deliveryLocation,
    this.serviceType,
    this.city,
    this.receivedAt,
    this.pickupLocation,
    this.dropoffLocation,
    this.pickupAddressName,
    this.pickupAddressStreet,
    this.pickupAddressCity,
    this.dropoffAddressName,
    this.dropoffAddressStreet,
    this.dropoffAddressCity,
    this.packageType,
    this.packageWeight,
    this.packageSize,
    this.distanceKm,
    this.etaMinutes,
  });

  DriverRequest copyWith({
    LatLng? pickupLocation,
    LatLng? dropoffLocation,
    double? distanceKm,
    int? etaMinutes,
    String? clientPrice,
    String? clientName, // ★ NEW — restore client identity on resume
    String? clientPhone, // ★ NEW — restore client identity on resume
    String? pickupAddressName,
    String? pickupAddressStreet,
    String? pickupAddressCity,
    String? dropoffAddressName,
    String? dropoffAddressStreet,
    String? dropoffAddressCity,
  }) {
    return DriverRequest(
      eventType: eventType,
      requestId: requestId,
      clientName: clientName ?? this.clientName, // ★ NEW
      clientPhone: clientPhone ?? this.clientPhone, // ★ NEW
      clientPrice: clientPrice ?? this.clientPrice,
      deliveryLocation: deliveryLocation,
      serviceType: serviceType,
      city: city,
      receivedAt: receivedAt,
      pickupLocation: pickupLocation ?? this.pickupLocation,
      dropoffLocation: dropoffLocation ?? this.dropoffLocation,
      pickupAddressName: pickupAddressName ?? this.pickupAddressName,
      pickupAddressStreet: pickupAddressStreet ?? this.pickupAddressStreet,
      pickupAddressCity: pickupAddressCity ?? this.pickupAddressCity,
      dropoffAddressName: dropoffAddressName ?? this.dropoffAddressName,
      dropoffAddressStreet:
          dropoffAddressStreet ?? this.dropoffAddressStreet,
      dropoffAddressCity: dropoffAddressCity ?? this.dropoffAddressCity,
      packageType: packageType,
      packageWeight: packageWeight,
      packageSize: packageSize,
      distanceKm: distanceKm ?? this.distanceKm,
      etaMinutes: etaMinutes ?? this.etaMinutes,
    );
  }

  factory DriverRequest.fromPayload(Map<String, dynamic> payload) {
    print('[DriverRequest] fromPayload called');

    final metadata = payload['metadata'] as Map<String, dynamic>? ?? {};
    final templateVars =
        metadata['templateVariables'] as Map<String, dynamic>? ??
            payload['templateVariables'] as Map<String, dynamic>? ??
            {};

    final String clientName = _pickFirstNotEmpty([
          templateVars['client_name']?.toString(),
          templateVars['clientName']?.toString(),
          metadata['clientName']?.toString(),
          metadata['client_name']?.toString(),
          payload['clientName']?.toString(),
          payload['client_name']?.toString(),
        ]) ??
        'Unknown';

    final String clientPhone = _pickFirstNotEmpty([
          templateVars['client_phone']?.toString(),
          templateVars['clientPhone']?.toString(),
          metadata['clientPhone']?.toString(),
          metadata['client_phone']?.toString(),
          payload['clientPhone']?.toString(),
          payload['client_phone']?.toString(),
        ]) ??
        'N/A';

    final String clientPrice = _pickFirstNotEmpty([
          templateVars['client_price']?.toString(),
          templateVars['clientPrice']?.toString(),
          metadata['clientPrice']?.toString(),
          metadata['client_price']?.toString(),
          payload['clientPrice']?.toString(),
          payload['client_price']?.toString(),
        ]) ??
        'N/A';

    final String deliveryLocation = _pickFirstNotEmpty([
          templateVars['delivery_location']?.toString(),
          templateVars['deliveryLocation']?.toString(),
          metadata['deliveryLocation']?.toString(),
          metadata['delivery_location']?.toString(),
          payload['deliveryLocation']?.toString(),
          payload['delivery_location']?.toString(),
        ]) ??
        'N/A';

    // ── Coordinates ──
    LatLng? pickupLoc = _extractCoordinate(templateVars, 'pickup') ??
        _extractCoordinate(metadata, 'pickup') ??
        _extractCoordinate(payload, 'pickup');

    LatLng? dropoffLoc = _extractCoordinate(templateVars, 'dropoff') ??
        _extractCoordinate(metadata, 'dropoff') ??
        _extractCoordinate(payload, 'dropoff');

    if (pickupLoc == null && dropoffLoc == null) {
      final parsed = _parseLocationString(deliveryLocation);
      pickupLoc = parsed.$1;
      dropoffLoc = parsed.$2;
    }

    // ── Nested address objects (if the backend sends them) ──
    final pickupObj = _nestedMap(templateVars, 'pickup') ??
        _nestedMap(metadata, 'pickup') ??
        _nestedMap(payload, 'pickup');

    final dropoffObj = _nestedMap(templateVars, 'dropoff') ??
        _nestedMap(metadata, 'dropoff') ??
        _nestedMap(payload, 'dropoff') ??
        _nestedMap(templateVars, 'destination') ??
        _nestedMap(metadata, 'destination') ??
        _nestedMap(payload, 'destination');

    // ── Address fields — EVERY key shape the backend uses ──
    // NULL when unknown (never a placeholder) → the UI geocodes.
    final String? pickupAddressName = _pickFirstNotEmpty([
      templateVars['pickup_address_name']?.toString(),
      templateVars['pickupAddressName']?.toString(),
      templateVars['pickup_address']?.toString(),
      templateVars['pickupAddress']?.toString(),
      metadata['pickupAddressName']?.toString(),
      metadata['pickup_address_name']?.toString(),
      metadata['pickup_address']?.toString(),
      metadata['pickupAddress']?.toString(),
      payload['pickupAddressName']?.toString(),
      payload['pickup_address_name']?.toString(),
      payload['pickup_address']?.toString(),
      payload['pickupAddress']?.toString(),
      pickupObj?['name']?.toString(),
      pickupObj?['address']?.toString(),
      pickupObj?['formatted_address']?.toString(),
    ]);

    final String pickupAddressStreet = _pickFirstNotEmpty([
          templateVars['pickup_address_street']?.toString(),
          templateVars['pickupAddressStreet']?.toString(),
          templateVars['pickup_street']?.toString(),
          templateVars['pickupStreet']?.toString(),
          metadata['pickupAddressStreet']?.toString(),
          metadata['pickup_address_street']?.toString(),
          payload['pickupAddressStreet']?.toString(),
          payload['pickup_address_street']?.toString(),
          pickupObj?['street']?.toString(),
        ]) ??
        '';

    final String pickupAddressCity = _pickFirstNotEmpty([
          templateVars['pickup_address_city']?.toString(),
          templateVars['pickupAddressCity']?.toString(),
          templateVars['pickup_city']?.toString(),
          templateVars['pickupCity']?.toString(),
          metadata['pickupAddressCity']?.toString(),
          metadata['pickup_address_city']?.toString(),
          payload['pickupAddressCity']?.toString(),
          payload['pickup_address_city']?.toString(),
          pickupObj?['city']?.toString(),
        ]) ??
        '';

    final String? dropoffAddressName = _pickFirstNotEmpty([
      templateVars['dropoff_address_name']?.toString(),
      templateVars['dropoffAddressName']?.toString(),
      templateVars['dropoff_address']?.toString(),
      templateVars['dropoffAddress']?.toString(),
      templateVars['delivery_address']?.toString(),
      templateVars['deliveryAddress']?.toString(),
      metadata['dropoffAddressName']?.toString(),
      metadata['dropoff_address_name']?.toString(),
      metadata['dropoff_address']?.toString(),
      metadata['dropoffAddress']?.toString(),
      payload['dropoffAddressName']?.toString(),
      payload['dropoff_address_name']?.toString(),
      payload['dropoff_address']?.toString(),
      payload['dropoffAddress']?.toString(),
      dropoffObj?['name']?.toString(),
      dropoffObj?['address']?.toString(),
      dropoffObj?['formatted_address']?.toString(),
    ]);

    final String dropoffAddressStreet = _pickFirstNotEmpty([
          templateVars['dropoff_address_street']?.toString(),
          templateVars['dropoffAddressStreet']?.toString(),
          templateVars['dropoff_street']?.toString(),
          templateVars['dropoffStreet']?.toString(),
          metadata['dropoffAddressStreet']?.toString(),
          metadata['dropoff_address_street']?.toString(),
          payload['dropoffAddressStreet']?.toString(),
          payload['dropoff_address_street']?.toString(),
          dropoffObj?['street']?.toString(),
        ]) ??
        '';

    final String dropoffAddressCity = _pickFirstNotEmpty([
          templateVars['dropoff_address_city']?.toString(),
          templateVars['dropoffAddressCity']?.toString(),
          templateVars['dropoff_city']?.toString(),
          templateVars['dropoffCity']?.toString(),
          metadata['dropoffAddressCity']?.toString(),
          metadata['dropoff_address_city']?.toString(),
          payload['dropoffAddressCity']?.toString(),
          payload['dropoff_address_city']?.toString(),
          dropoffObj?['city']?.toString(),
        ]) ??
        '';

    // ── An "address" that is really a coordinate pair becomes a
    //    coordinate fallback (it will be geocoded into a real name). ──
    pickupLoc ??= _coordFromText(pickupAddressName);
    dropoffLoc ??= _coordFromText(dropoffAddressName);

    final String packageType = _pickFirstNotEmpty([
          templateVars['package_type']?.toString(),
          templateVars['packageType']?.toString(),
          templateVars['serviceType']?.toString(),
          metadata['packageType']?.toString(),
          metadata['package_type']?.toString(),
          metadata['serviceType']?.toString(),
          payload['packageType']?.toString(),
          payload['package_type']?.toString(),
          payload['serviceType']?.toString(),
        ]) ??
        'Package';

    final String packageWeight = _pickFirstNotEmpty([
          templateVars['package_weight']?.toString(),
          templateVars['packageWeight']?.toString(),
          metadata['packageWeight']?.toString(),
          metadata['package_weight']?.toString(),
          payload['packageWeight']?.toString(),
          payload['package_weight']?.toString(),
        ]) ??
        '';

    final String packageSize = _pickFirstNotEmpty([
          templateVars['package_size']?.toString(),
          templateVars['packageSize']?.toString(),
          metadata['packageSize']?.toString(),
          metadata['package_size']?.toString(),
          payload['packageSize']?.toString(),
          payload['package_size']?.toString(),
        ]) ??
        '';

    final double? distanceKm = _toDouble(
      templateVars['distance_km'] ??
          templateVars['distanceKm'] ??
          metadata['distance_km'] ??
          metadata['distanceKm'] ??
          payload['distance_km'] ??
          payload['distanceKm'],
    );

    final int? etaMinutes = _toInt(
      templateVars['eta_minutes'] ??
          templateVars['etaMinutes'] ??
          metadata['eta_minutes'] ??
          metadata['etaMinutes'] ??
          payload['eta_minutes'] ??
          payload['etaMinutes'],
    );

    return DriverRequest(
      eventType: payload['type']?.toString() ??
          payload['eventType']?.toString() ??
          'client_new_request',
      requestId: metadata['requestId']?.toString() ??
          payload['requestId']?.toString() ??
          'unknown',
      clientName: clientName,
      clientPhone: clientPhone,
      clientPrice: clientPrice,
      deliveryLocation: deliveryLocation,
      serviceType: metadata['serviceType']?.toString() ??
          payload['serviceType']?.toString(),
      city: metadata['city']?.toString() ?? payload['city']?.toString(),
      receivedAt: DateTime.now(),
      pickupLocation: pickupLoc,
      dropoffLocation: dropoffLoc,
      pickupAddressName: pickupAddressName,
      pickupAddressStreet: pickupAddressStreet,
      pickupAddressCity: pickupAddressCity,
      dropoffAddressName: dropoffAddressName,
      dropoffAddressStreet: dropoffAddressStreet,
      dropoffAddressCity: dropoffAddressCity,
      packageType: packageType,
      packageWeight: packageWeight,
      packageSize: packageSize,
      distanceKm: distanceKm,
      etaMinutes: etaMinutes,
    );
  }

  factory DriverRequest.fromSocketEvent(dynamic data) {
    if (data is Map<String, dynamic>) {
      return DriverRequest.fromPayload(data);
    }
    return DriverRequest(
      eventType: 'client_new_request',
      requestId: 'unknown',
      clientName: 'Unknown',
      clientPhone: 'N/A',
      clientPrice: 'N/A',
      deliveryLocation: 'N/A',
      receivedAt: DateTime.now(),
    );
  }

  /// Parses a raw API order JSON (e.g. from OrderService.getOrders)
  /// AND the persisted ActiveDeliveryStore snapshot (toJson round-trip).
  factory DriverRequest.fromJson(Map<String, dynamic> json) {
    final pickupLat = _toDouble(
      json['pickupLat'] ?? json['pickup_lat'] ?? json['pickupLatitude'],
    );
    final pickupLng = _toDouble(
      json['pickupLng'] ??
          json['pickup_lng'] ??
          json['pickupLongitude'] ??
          json['pickup_lon'],
    );
    final dropoffLat = _toDouble(
      json['dropoffLat'] ?? json['dropoff_lat'] ?? json['dropoffLatitude'],
    );
    final dropoffLng = _toDouble(
      json['dropoffLng'] ??
          json['dropoff_lng'] ??
          json['dropoffLongitude'] ??
          json['dropoff_lon'],
    );

    final pickupObj = _nestedMap(json, 'pickup');
    final dropoffObj =
        _nestedMap(json, 'dropoff') ?? _nestedMap(json, 'destination');

    // ★ NEW — SAFE nested access. The old json['client']?['name']
    //   threw a TypeError when 'client' was a String (String's []
    //   operator takes an int index, not 'name'). _nestedMap returns
    //   null for any non-Map value → never throws.
    final clientObj = _nestedMap(json, 'client');
    final userObj = _nestedMap(json, 'user');

    final String? pickupName = _pickFirstNotEmpty([
      json['pickupAddressName']?.toString(),
      json['pickup_address_name']?.toString(),
      json['pickupAddress']?.toString(),
      json['pickup_address']?.toString(),
      pickupObj?['name']?.toString(),
      pickupObj?['address']?.toString(),
      pickupObj?['formatted_address']?.toString(),
    ]);

    final String? dropoffName = _pickFirstNotEmpty([
      json['dropoffAddressName']?.toString(),
      json['dropoff_address_name']?.toString(),
      json['dropoffAddress']?.toString(),
      json['dropoff_address']?.toString(),
      json['delivery_address']?.toString(),
      dropoffObj?['name']?.toString(),
      dropoffObj?['address']?.toString(),
      dropoffObj?['formatted_address']?.toString(),
    ]);

    final LatLng? pickupLoc = (pickupLat != null && pickupLng != null)
        ? LatLng(pickupLat, pickupLng)
        : (_extractCoordinate(json, 'pickup') ?? _coordFromText(pickupName));

    final LatLng? dropoffLoc = (dropoffLat != null && dropoffLng != null)
        ? LatLng(dropoffLat, dropoffLng)
        : (_extractCoordinate(json, 'dropoff') ?? _coordFromText(dropoffName));

    return DriverRequest(
      eventType: json['eventType']?.toString() ??
          json['type']?.toString() ??
          'client_new_request',
      requestId:
          json['id']?.toString() ?? json['requestId']?.toString() ?? 'unknown',
      clientName: _pickFirstNotEmpty([
            json['clientName']?.toString(),
            json['client_name']?.toString(),
            clientObj?['name']?.toString(), // ★ safe Map access
            clientObj?['full_name']?.toString(), // ★ extra shape
            userObj?['name']?.toString(), // ★ safe Map access
          ]) ??
          'Unknown',
      clientPhone: _pickFirstNotEmpty([
            json['clientPhone']?.toString(),
            json['client_phone']?.toString(),
            clientObj?['phone']?.toString(), // ★ safe Map access
            clientObj?['phone_number']?.toString(), // ★ extra shape
            userObj?['phone']?.toString(), // ★ safe Map access
          ]) ??
          'N/A',
      clientPrice: _pickFirstNotEmpty([
            json['clientPrice']?.toString(),
            json['client_price']?.toString(),
            json['price']?.toString(),
            json['amount']?.toString(),
            json['total']?.toString(),
          ]) ??
          'N/A',
      deliveryLocation: _pickFirstNotEmpty([
            json['deliveryLocation']?.toString(),
            json['delivery_location']?.toString(),
            json['dropoffAddress']?.toString(),
            json['dropoff_address']?.toString(),
          ]) ??
          'N/A',
      serviceType:
          json['serviceType']?.toString() ?? json['service_type']?.toString(),
      city: json['city']?.toString(),
      // ★ FIX: toJson writes 'receivedAt' — read it as a fallback so
      //   the persistence round-trip keeps the original timestamp.
      receivedAt: DateTime.tryParse(
            json['createdAt']?.toString() ??
                json['receivedAt']?.toString() ??
                '',
          ) ??
          DateTime.now(),
      pickupLocation: pickupLoc,
      dropoffLocation: dropoffLoc,
      pickupAddressName: pickupName,
      pickupAddressStreet: _pickFirstNotEmpty([
        json['pickupAddressStreet']?.toString(),
        json['pickup_address_street']?.toString(),
        json['pickupStreet']?.toString(),
        pickupObj?['street']?.toString(),
      ]),
      pickupAddressCity: _pickFirstNotEmpty([
        json['pickupAddressCity']?.toString(),
        json['pickup_address_city']?.toString(),
        json['pickupCity']?.toString(),
        pickupObj?['city']?.toString(),
      ]),
      dropoffAddressName: dropoffName,
      dropoffAddressStreet: _pickFirstNotEmpty([
        json['dropoffAddressStreet']?.toString(),
        json['dropoff_address_street']?.toString(),
        json['dropoffStreet']?.toString(),
        dropoffObj?['street']?.toString(),
      ]),
      dropoffAddressCity: _pickFirstNotEmpty([
        json['dropoffAddressCity']?.toString(),
        json['dropoff_address_city']?.toString(),
        json['dropoffCity']?.toString(),
        dropoffObj?['city']?.toString(),
      ]),
      packageType: _pickFirstNotEmpty([
        json['packageType']?.toString(),
        json['package_type']?.toString(),
        json['package']?.toString(),
        json['itemType']?.toString(),
      ]),
      packageWeight: _pickFirstNotEmpty([
        json['packageWeight']?.toString(),
        json['package_weight']?.toString(),
        json['weight']?.toString(),
      ]),
      packageSize: _pickFirstNotEmpty([
        json['packageSize']?.toString(),
        json['package_size']?.toString(),
        json['size']?.toString(),
      ]),
      distanceKm: _toDouble(
        json['distanceKm'] ?? json['distance_km'] ?? json['distance'],
      ),
      etaMinutes: _toInt(
        json['etaMinutes'] ??
            json['eta_minutes'] ??
            json['durationMinutes'] ??
            json['duration_minutes'] ??
            json['eta'],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // HELPERS
  // ═══════════════════════════════════════════════════════════

  static String? _pickFirstNotEmpty(List<String?> candidates) {
    for (final c in candidates) {
      if (c != null && c.isNotEmpty && c != 'null' && c != 'string') {
        return c;
      }
    }
    return null;
  }

  static Map<String, dynamic>? _nestedMap(
    Map<String, dynamic> map,
    String key,
  ) {
    final v = map[key];
    return v is Map<String, dynamic> ? v : null;
  }

  /// Silent, validated "lat,lng" text → LatLng (null when not a pair).
  static LatLng? _coordFromText(String? text) {
    if (text == null) return null;
    final t = text.trim();
    if (t.isEmpty || t.contains('->') || t.contains('|') || !t.contains(',')) {
      return null;
    }
    final parts = t.split(',');
    if (parts.length != 2) return null;
    final lat = double.tryParse(parts[0].trim());
    final lng = double.tryParse(parts[1].trim());
    if (lat == null || lng == null) return null;
    if (lat == 0 && lng == 0) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return LatLng(lat, lng);
  }

  static LatLng? _extractCoordinate(Map<String, dynamic> map, String prefix) {
    final lat = _toDouble(
      map['${prefix}_lat'] ??
          map['${prefix}Lat'] ??
          map['${prefix}_latitude'] ??
          map['${prefix}Latitude'],
    );
    final lng = _toDouble(
      map['${prefix}_lng'] ??
          map['${prefix}Lng'] ??
          map['${prefix}_longitude'] ??
          map['${prefix}Longitude'] ??
          map['${prefix}_lon'] ??
          map['${prefix}Lon'],
    );
    if (lat != null && lng != null) return LatLng(lat, lng);

    final obj = map[prefix];
    if (obj is Map) {
      final oLat = _toDouble(obj['lat'] ?? obj['latitude']);
      final oLng = _toDouble(obj['lng'] ?? obj['longitude'] ?? obj['lon']);
      if (oLat != null && oLng != null) return LatLng(oLat, oLng);
    }
    return null;
  }

  /// Parses 'lat,lng -> lat,lng', 'lat,lng|lat,lng', JSON, etc.
  static (LatLng?, LatLng?) _parseLocationString(String? loc) {
    if (loc == null || loc.isEmpty || loc == 'null' || loc == 'string') {
      return (null, null);
    }

    try {
      final dynamic json = jsonDecode(loc);
      if (json is Map<String, dynamic>) {
        final p = _extractCoordinate(json, 'pickup') ??
            _extractCoordinate(json, 'origin');
        final d = _extractCoordinate(json, 'dropoff') ??
            _extractCoordinate(json, 'destination');
        if (p != null || d != null) return (p, d);
      }
    } catch (_) {}

    if (loc.contains('->')) {
      final parts = loc.split('->');
      if (parts.length == 2) {
        final pickup = _tryParseLatLng(parts[0].trim());
        final dropoff = _tryParseLatLng(parts[1].trim());
        if (pickup != null || dropoff != null) return (pickup, dropoff);
      }
    }

    if (loc.contains('|')) {
      final parts = loc.split('|');
      if (parts.length == 2) {
        return (
          _tryParseLatLng(parts[0].trim()),
          _tryParseLatLng(parts[1].trim()),
        );
      }
    }

    final nums =
        loc.split(',').map((s) => double.tryParse(s.trim())).toList();
    if (nums.length == 4 && nums.every((n) => n != null)) {
      return (LatLng(nums[0]!, nums[1]!), LatLng(nums[2]!, nums[3]!));
    }
    if (nums.length == 2 && nums.every((n) => n != null)) {
      return (LatLng(nums[0]!, nums[1]!), null);
    }
    return (null, null);
  }

  static LatLng? _tryParseLatLng(String s) {
    final parts = s.split(',').map((p) => double.tryParse(p.trim())).toList();
    if (parts.length == 2 && parts[0] != null && parts[1] != null) {
      return LatLng(parts[0]!, parts[1]!);
    }
    return null;
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  Map<String, dynamic> toJson() => {
        'eventType': eventType,
        'requestId': requestId,
        'clientName': clientName,
        'clientPhone': clientPhone,
        'clientPrice': clientPrice,
        'deliveryLocation': deliveryLocation,
        'serviceType': serviceType,
        'city': city,
        'receivedAt': receivedAt?.toIso8601String(),
        'pickupLat': pickupLocation?.latitude,
        'pickupLng': pickupLocation?.longitude,
        'dropoffLat': dropoffLocation?.latitude,
        'dropoffLng': dropoffLocation?.longitude,
        'pickupAddressName': pickupAddressName,
        'pickupAddressStreet': pickupAddressStreet,
        'pickupAddressCity': pickupAddressCity,
        'dropoffAddressName': dropoffAddressName,
        'dropoffAddressStreet': dropoffAddressStreet,
        'dropoffAddressCity': dropoffAddressCity,
        'packageType': packageType,
        'packageWeight': packageWeight,
        'packageSize': packageSize,
        'distanceKm': distanceKm,
        'etaMinutes': etaMinutes,
      };
}