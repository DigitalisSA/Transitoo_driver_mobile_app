// lib/core/models/order_details.dart
//
// NEW: pickupAddress / dropoffAddress — parsed defensively in case the
// TOS order payload ever includes address names. When absent (the
// current backend sends coordinates only), ActiveDeliveryScreen
// geocodes the coordinates via RequestAddressResolver.
class OrderDetails {
  final String id;
  final String? clientId;
  final double? pickupLat;
  final double? pickupLng;
  final double? dropoffLat;
  final double? dropoffLng;
  final int? vehicleTypeId;
  final int? fragility;
  final String? status;
  final String? price;
  final double? distanceKm;
  final double? durationMinutes;
  final String? driverId;
  final String? createdAt;
  final String? updatedAt;
  final String? pickupAddress; // ← NEW
  final String? dropoffAddress; // ← NEW

  const OrderDetails({
    required this.id,
    this.clientId,
    this.pickupLat,
    this.pickupLng,
    this.dropoffLat,
    this.dropoffLng,
    this.vehicleTypeId,
    this.fragility,
    this.status,
    this.price,
    this.distanceKm,
    this.durationMinutes,
    this.driverId,
    this.createdAt,
    this.updatedAt,
    this.pickupAddress,
    this.dropoffAddress,
  });

  factory OrderDetails.fromJson(Map<String, dynamic> json) {
    final pickupObj = json['pickup'];
    final dropoffObj = json['dropoff'];
    return OrderDetails(
      id: json['id']?.toString() ?? '',
      clientId: json['clientId']?.toString(),
      pickupLat: _toDouble(json['pickupLat']),
      pickupLng: _toDouble(json['pickupLng']),
      dropoffLat: _toDouble(json['dropoffLat']),
      dropoffLng: _toDouble(json['dropoffLng']),
      vehicleTypeId: _toInt(json['vehicleTypeId']),
      fragility: _toInt(json['fragility']),
      status: json['status']?.toString(),
      price: json['price']?.toString(),
      distanceKm: _toDouble(json['distanceKm']),
      durationMinutes: _toDouble(json['durationMinutes']),
      driverId: json['driverId']?.toString(),
      createdAt: json['createdAt']?.toString(),
      updatedAt: json['updatedAt']?.toString(),
      pickupAddress: _firstNotEmpty([
        json['pickupAddress']?.toString(),
        json['pickup_address']?.toString(),
        json['pickupAddressName']?.toString(),
        json['pickup_address_name']?.toString(),
        if (pickupObj is Map) pickupObj['address']?.toString(),
        if (pickupObj is Map) pickupObj['name']?.toString(),
      ]),
      dropoffAddress: _firstNotEmpty([
        json['dropoffAddress']?.toString(),
        json['dropoff_address']?.toString(),
        json['dropoffAddressName']?.toString(),
        json['dropoff_address_name']?.toString(),
        if (dropoffObj is Map) dropoffObj['address']?.toString(),
        if (dropoffObj is Map) dropoffObj['name']?.toString(),
      ]),
    );
  }

  static String? _firstNotEmpty(List<String?> candidates) {
    for (final c in candidates) {
      if (c != null && c.isNotEmpty && c != 'null' && c != 'string') {
        return c;
      }
    }
    return null;
  }

  static double? _toDouble(dynamic v) {
    if (v == null) return null;
    if (v is double) return v;
    if (v is int) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  static int? _toInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is double) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }
}