// lib/core/models/driver_request.dart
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

  // ── NEW: address & package fields ──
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
  }) {
    return DriverRequest(
      eventType: eventType,
      requestId: requestId,
      clientName: clientName,
      clientPhone: clientPhone,
      clientPrice: clientPrice ?? this.clientPrice,
      deliveryLocation: deliveryLocation,
      serviceType: serviceType,
      city: city,
      receivedAt: receivedAt,
      pickupLocation: pickupLocation ?? this.pickupLocation,
      dropoffLocation: dropoffLocation ?? this.dropoffLocation,
      pickupAddressName: pickupAddressName,
      pickupAddressStreet: pickupAddressStreet,
      pickupAddressCity: pickupAddressCity,
      dropoffAddressName: dropoffAddressName,
      dropoffAddressStreet: dropoffAddressStreet,
      dropoffAddressCity: dropoffAddressCity,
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
    print('[DriverRequest] metadata keys: ${metadata.keys.toList()}');

    final templateVars =
        metadata['templateVariables'] as Map<String, dynamic>? ??
        payload['templateVariables'] as Map<String, dynamic>? ??
        {};
    print('[DriverRequest] templateVars keys: ${templateVars.keys.toList()}');

    final String clientName =
        _pickFirstNotEmpty([
          templateVars['client_name']?.toString(),
          templateVars['clientName']?.toString(),
          metadata['clientName']?.toString(),
          metadata['client_name']?.toString(),
          payload['clientName']?.toString(),
          payload['client_name']?.toString(),
        ]) ??
        'Unknown';

    final String clientPhone =
        _pickFirstNotEmpty([
          templateVars['client_phone']?.toString(),
          templateVars['clientPhone']?.toString(),
          metadata['clientPhone']?.toString(),
          metadata['client_phone']?.toString(),
          payload['clientPhone']?.toString(),
          payload['client_phone']?.toString(),
        ]) ??
        'N/A';

    final String clientPrice =
        _pickFirstNotEmpty([
          templateVars['client_price']?.toString(),
          templateVars['clientPrice']?.toString(),
          metadata['clientPrice']?.toString(),
          metadata['client_price']?.toString(),
          payload['clientPrice']?.toString(),
          payload['client_price']?.toString(),
        ]) ??
        'N/A';

    final String deliveryLocation =
        _pickFirstNotEmpty([
          templateVars['delivery_location']?.toString(),
          templateVars['deliveryLocation']?.toString(),
          metadata['deliveryLocation']?.toString(),
          metadata['delivery_location']?.toString(),
          payload['deliveryLocation']?.toString(),
          payload['delivery_location']?.toString(),
        ]) ??
        'N/A';
    
    print('[DriverRequest] deliveryLocation raw: "$deliveryLocation"');

    // ── Parse pickup / dropoff coordinates ──
    LatLng? pickupLoc =
        _extractCoordinate(templateVars, 'pickup') ??
        _extractCoordinate(metadata, 'pickup') ??
        _extractCoordinate(payload, 'pickup');
    print('[DriverRequest] pickupLoc from explicit fields: $pickupLoc');

    LatLng? dropoffLoc =
        _extractCoordinate(templateVars, 'dropoff') ??
        _extractCoordinate(metadata, 'dropoff') ??
        _extractCoordinate(payload, 'dropoff');
    print('[DriverRequest] dropoffLoc from explicit fields: $dropoffLoc');

    // Fallback: try to parse deliveryLocation as coordinates
    if (pickupLoc == null && dropoffLoc == null) {
      print('[DriverRequest] No explicit coordinates, trying to parse deliveryLocation string');
      final parsed = _parseLocationString(deliveryLocation);
      pickupLoc = parsed.$1;
      dropoffLoc = parsed.$2;
      print('[DriverRequest] Parsed from deliveryLocation: pickup=$pickupLoc, dropoff=$dropoffLoc');
    }

    // ── NEW: parse address & package fields ──
    final String pickupAddressName =
        _pickFirstNotEmpty([
          templateVars['pickup_address_name']?.toString(),
          templateVars['pickupAddressName']?.toString(),
          metadata['pickupAddressName']?.toString(),
          metadata['pickup_address_name']?.toString(),
          payload['pickupAddressName']?.toString(),
          payload['pickup_address_name']?.toString(),
        ]) ??
        'Pickup Location';

    final String pickupAddressStreet =
        _pickFirstNotEmpty([
          templateVars['pickup_address_street']?.toString(),
          templateVars['pickupAddressStreet']?.toString(),
          metadata['pickupAddressStreet']?.toString(),
          metadata['pickup_address_street']?.toString(),
          payload['pickupAddressStreet']?.toString(),
          payload['pickup_address_street']?.toString(),
        ]) ??
        '';

    final String pickupAddressCity =
        _pickFirstNotEmpty([
          templateVars['pickup_address_city']?.toString(),
          templateVars['pickupAddressCity']?.toString(),
          metadata['pickupAddressCity']?.toString(),
          metadata['pickup_address_city']?.toString(),
          payload['pickupAddressCity']?.toString(),
          payload['pickup_address_city']?.toString(),
        ]) ??
        '';

    final String dropoffAddressName =
        _pickFirstNotEmpty([
          templateVars['dropoff_address_name']?.toString(),
          templateVars['dropoffAddressName']?.toString(),
          metadata['dropoffAddressName']?.toString(),
          metadata['dropoff_address_name']?.toString(),
          payload['dropoffAddressName']?.toString(),
          payload['dropoff_address_name']?.toString(),
        ]) ??
        'Drop-off Location';

    final String dropoffAddressStreet =
        _pickFirstNotEmpty([
          templateVars['dropoff_address_street']?.toString(),
          templateVars['dropoffAddressStreet']?.toString(),
          metadata['dropoffAddressStreet']?.toString(),
          metadata['dropoff_address_street']?.toString(),
          payload['dropoffAddressStreet']?.toString(),
          payload['dropoff_address_street']?.toString(),
        ]) ??
        '';

    final String dropoffAddressCity =
        _pickFirstNotEmpty([
          templateVars['dropoff_address_city']?.toString(),
          templateVars['dropoffAddressCity']?.toString(),
          metadata['dropoffAddressCity']?.toString(),
          metadata['dropoff_address_city']?.toString(),
          payload['dropoffAddressCity']?.toString(),
          payload['dropoff_address_city']?.toString(),
        ]) ??
        '';

    final String packageType =
        _pickFirstNotEmpty([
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

    final String packageWeight =
        _pickFirstNotEmpty([
          templateVars['package_weight']?.toString(),
          templateVars['packageWeight']?.toString(),
          metadata['packageWeight']?.toString(),
          metadata['package_weight']?.toString(),
          payload['packageWeight']?.toString(),
          payload['package_weight']?.toString(),
        ]) ??
        '';

    final String packageSize =
        _pickFirstNotEmpty([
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
      eventType:
          payload['type']?.toString() ??
          payload['eventType']?.toString() ??
          'client_new_request',
      requestId:
          metadata['requestId']?.toString() ??
          payload['requestId']?.toString() ??
          'unknown',
      clientName: clientName,
      clientPhone: clientPhone,
      clientPrice: clientPrice,
      deliveryLocation: deliveryLocation,
      serviceType:
          metadata['serviceType']?.toString() ??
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

    return DriverRequest(
      eventType:
          json['eventType']?.toString() ??
          json['type']?.toString() ??
          'client_new_request',
      requestId:
          json['id']?.toString() ??
          json['requestId']?.toString() ??
          'unknown',
      clientName: _pickFirstNotEmpty([
            json['clientName']?.toString(),
            json['client_name']?.toString(),
            json['client']?['name']?.toString(),
            json['user']?['name']?.toString(),
          ]) ??
          'Unknown',
      clientPhone: _pickFirstNotEmpty([
            json['clientPhone']?.toString(),
            json['client_phone']?.toString(),
            json['client']?['phone']?.toString(),
            json['user']?['phone']?.toString(),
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
      receivedAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      pickupLocation:
          (pickupLat != null && pickupLng != null)
              ? LatLng(pickupLat, pickupLng)
              : null,
      dropoffLocation:
          (dropoffLat != null && dropoffLng != null)
              ? LatLng(dropoffLat, dropoffLng)
              : null,
      pickupAddressName: _pickFirstNotEmpty([
        json['pickupAddressName']?.toString(),
        json['pickup_address_name']?.toString(),
        json['pickupAddress']?.toString(),
        json['pickup_address']?.toString(),
      ]),
      pickupAddressStreet: _pickFirstNotEmpty([
        json['pickupAddressStreet']?.toString(),
        json['pickup_address_street']?.toString(),
        json['pickupStreet']?.toString(),
      ]),
      pickupAddressCity: _pickFirstNotEmpty([
        json['pickupAddressCity']?.toString(),
        json['pickup_address_city']?.toString(),
        json['pickupCity']?.toString(),
      ]),
      dropoffAddressName: _pickFirstNotEmpty([
        json['dropoffAddressName']?.toString(),
        json['dropoff_address_name']?.toString(),
        json['dropoffAddress']?.toString(),
        json['dropoff_address']?.toString(),
      ]),
      dropoffAddressStreet: _pickFirstNotEmpty([
        json['dropoffAddressStreet']?.toString(),
        json['dropoff_address_street']?.toString(),
        json['dropoffStreet']?.toString(),
      ]),
      dropoffAddressCity: _pickFirstNotEmpty([
        json['dropoffAddressCity']?.toString(),
        json['dropoff_address_city']?.toString(),
        json['dropoffCity']?.toString(),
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

  static String? _pickFirstNotEmpty(List<String?> candidates) {
    for (final c in candidates) {
      if (c != null && c.isNotEmpty && c != 'null' && c != 'string') {
        return c;
      }
    }
    return null;
  }

  /// Try to extract a LatLng from a map using various key patterns for a prefix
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

    // Try nested object: { "pickup": { "lat": ..., "lng": ... } }
    final obj = map[prefix];
    if (obj is Map) {
      final oLat = _toDouble(obj['lat'] ?? obj['latitude']);
      final oLng = _toDouble(obj['lng'] ?? obj['longitude'] ?? obj['lon']);
      if (oLat != null && oLng != null) return LatLng(oLat, oLng);
    }

    return null;
  }

  /// Try to parse a location string that may contain one or two coordinate pairs.
  static (LatLng?, LatLng?) _parseLocationString(String? loc) {
    print('[_parseLocationString] Input: "$loc"');
    
    if (loc == null || loc.isEmpty || loc == 'null' || loc == 'string') {
      print('[_parseLocationString] Invalid input, returning nulls');
      return (null, null);
    }

    // Try JSON
    try {
      final dynamic json = jsonDecode(loc);
      if (json is Map<String, dynamic>) {
        final p = _extractCoordinate(json, 'pickup') ?? _extractCoordinate(json, 'origin');
        final d = _extractCoordinate(json, 'dropoff') ?? _extractCoordinate(json, 'destination');
        if (p != null || d != null) {
          print('[_parseLocationString] Parsed from JSON: pickup=$p, dropoff=$d');
          return (p, d);
        }
      }
    } catch (_) {}

    // ═══════════════════════════════════════════════════════════
    // Handle "lat,lng -> lat,lng" format (your actual payload format!)
    // Example: "3.86661, 11.538 -> 3.89707, 11.5038"
    // ═══════════════════════════════════════════════════════════
    if (loc.contains('->')) {
      print('[_parseLocationString] Found "->" delimiter');
      final parts = loc.split('->');
      print('[_parseLocationString] Split into ${parts.length} parts');
      if (parts.length == 2) {
        final part0 = parts[0].trim();
        final part1 = parts[1].trim();
        print('[_parseLocationString] Part 0: "$part0"');
        print('[_parseLocationString] Part 1: "$part1"');
        
        final pickup = _tryParseLatLng(part0);
        final dropoff = _tryParseLatLng(part1);
        print('[_parseLocationString] Parsed pickup: $pickup');
        print('[_parseLocationString] Parsed dropoff: $dropoff');
        
        if (pickup != null || dropoff != null) {
          print('[_parseLocationString] Returning: pickup=$pickup, dropoff=$dropoff');
          return (pickup, dropoff);
        }
      }
    }

    // Try "lat,lng|lat,lng"
    if (loc.contains('|')) {
      print('[_parseLocationString] Found "|" delimiter');
      final parts = loc.split('|');
      if (parts.length == 2) {
        return (_tryParseLatLng(parts[0].trim()), _tryParseLatLng(parts[1].trim()));
      }
    }

    // Try "lat,lng,lat,lng"
    final nums = loc.split(',').map((s) => double.tryParse(s.trim())).toList();
    print('[_parseLocationString] Trying comma split: $nums');
    if (nums.length == 4 && nums.every((n) => n != null)) {
      print('[_parseLocationString] Parsed 4 numbers as lat,lng,lat,lng');
      return (LatLng(nums[0]!, nums[1]!), LatLng(nums[2]!, nums[3]!));
    }

    // Try single "lat,lng"
    if (nums.length == 2 && nums.every((n) => n != null)) {
      print('[_parseLocationString] Parsed 2 numbers as single lat,lng');
      return (LatLng(nums[0]!, nums[1]!), null);
    }

    print('[_parseLocationString] No format matched, returning nulls');
    return (null, null);
  }

  static LatLng? _tryParseLatLng(String s) {
    print('[_tryParseLatLng] Input: "$s"');
    final parts = s.split(',').map((p) {
      final trimmed = p.trim();
      final parsed = double.tryParse(trimmed);
      print('[_tryParseLatLng] Part "$trimmed" -> $parsed');
      return parsed;
    }).toList();
    
    if (parts.length == 2 && parts[0] != null && parts[1] != null) {
      final result = LatLng(parts[0]!, parts[1]!);
      print('[_tryParseLatLng] Success: $result');
      return result;
    }
    print('[_tryParseLatLng] Failed: need 2 valid numbers, got ${parts.length}');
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