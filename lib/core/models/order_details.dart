// lib/core/models/order_details.dart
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
  });

  factory OrderDetails.fromJson(Map<String, dynamic> json) {
    return OrderDetails(
      id: json['id']?.toString() ?? '',
      clientId: json['clientId']?.toString(),
      pickupLat: _toDouble(json['pickupLat']),
      pickupLng: _toDouble(json['pickupLng']),
      dropoffLat: _toDouble(json['dropoffLat']),
      dropoffLng: _toDouble(json['dropoffLng']),
      vehicleTypeId: json['vehicleTypeId'] is int
          ? json['vehicleTypeId']
          : _toInt(json['vehicleTypeId']),
      fragility: json['fragility'] is int
          ? json['fragility']
          : _toInt(json['fragility']),
      status: json['status']?.toString(),
      price: json['price']?.toString(),
      distanceKm: _toDouble(json['distanceKm']),
      durationMinutes: _toDouble(json['durationMinutes']),
      driverId: json['driverId']?.toString(),
      createdAt: json['createdAt']?.toString(),
      updatedAt: json['updatedAt']?.toString(),
    );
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