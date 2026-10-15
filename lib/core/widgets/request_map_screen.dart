// lib/core/widgets/request_map_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../models/driver_request.dart';
import '../services/location_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

class RequestMapScreen extends StatefulWidget {
  final DriverRequest request;

  const RequestMapScreen({super.key, required this.request});

  @override
  State<RequestMapScreen> createState() => _RequestMapScreenState();
}

class _RequestMapScreenState extends State<RequestMapScreen> {
  final MapController _mapController = MapController();
  LatLng? _driverPosition;
  String? _distanceToPickup;
  String? _distancePickupToDropoff;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initMap();
  }

  Future<void> _initMap() async {
    final position = await LocationService.getCurrentPosition();
    if (position == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    final driverLatLng = LatLng(position.latitude, position.longitude);
    final dist = const Distance();

    String? toPickup;
    final pickup = widget.request.pickupLocation;
    if (pickup != null) {
      final meters = dist.as(LengthUnit.Meter, driverLatLng, pickup);
      toPickup = meters < 1000
          ? '${meters.round()} m'
          : '${(meters / 1000).toStringAsFixed(1)} km';
    }

    String? pickToDrop;
    final dropoff = widget.request.dropoffLocation;
    if (pickup != null && dropoff != null) {
      final meters = dist.as(LengthUnit.Meter, pickup, dropoff);
      pickToDrop = meters < 1000
          ? '${meters.round()} m'
          : '${(meters / 1000).toStringAsFixed(1)} km';
    }

    if (!mounted) return;
    setState(() {
      _driverPosition = driverLatLng;
      _distanceToPickup = toPickup;
      _distancePickupToDropoff = pickToDrop;
      _loading = false;
    });

    _fitBounds(driverLatLng);
  }

  void _fitBounds(LatLng driverPos) {
    final points = <LatLng>[driverPos];
    if (widget.request.pickupLocation != null) {
      points.add(widget.request.pickupLocation!);
    }
    if (widget.request.dropoffLocation != null) {
      points.add(widget.request.dropoffLocation!);
    }

    if (points.length >= 2) {
      double minLat =
          points.map((p) => p.latitude).reduce((a, b) => a < b ? a : b);
      double maxLat =
          points.map((p) => p.latitude).reduce((a, b) => a > b ? a : b);
      double minLng =
          points.map((p) => p.longitude).reduce((a, b) => a < b ? a : b);
      double maxLng =
          points.map((p) => p.longitude).reduce((a, b) => a > b ? a : b);

      final center = LatLng(
        (minLat + maxLat) / 2,
        (minLng + maxLng) / 2,
      );

      final latSpan = maxLat - minLat;
      final lngSpan = maxLng - minLng;
      final maxSpan = latSpan > lngSpan ? latSpan : lngSpan;
      double zoom = 14.0;
      if (maxSpan > 0.1) {
        zoom = 11.0;
      } else if (maxSpan > 0.05) {
        zoom = 12.0;
      } else if (maxSpan > 0.02) {
        zoom = 13.0;
      }

      _mapController.move(center, zoom);
    } else {
      _mapController.move(driverPos, 15.0);
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pickup = widget.request.pickupLocation;
    final dropoff = widget.request.dropoffLocation;

    // Build all polylines into a single list for one PolylineLayer
    final allPolylines = <Polyline>[];
    if (_driverPosition != null && pickup != null) {
      allPolylines.add(
        Polyline(
          points: [_driverPosition!, pickup],
          color: AppColors.navOrange,
          strokeWidth: 3.5,
        ),
      );
    }
    if (pickup != null && dropoff != null) {
      allPolylines.add(
        Polyline(
          points: [pickup, dropoff],
          color: AppColors.fleetGreen,
          strokeWidth: 3.5,
        ),
      );
    }

    // Build all markers into a single list for one MarkerLayer
    final allMarkers = <Marker>[];
    if (_driverPosition != null) {
      allMarkers.add(
        Marker(
          point: _driverPosition!,
          width: 60,
          height: 70,
          child: const _MapMarker(
            color: AppColors.deepNavy,
            icon: LucideIcons.car,
            label: 'You',
          ),
        ),
      );
    }
    if (pickup != null) {
      allMarkers.add(
        Marker(
          point: pickup,
          width: 60,
          height: 70,
          child: const _MapMarker(
            color: AppColors.navOrange,
            icon: LucideIcons.map_pin,
            label: 'Pickup',
          ),
        ),
      );
    }
    if (dropoff != null) {
      allMarkers.add(
        Marker(
          point: dropoff,
          width: 60,
          height: 70,
          child: const _MapMarker(
            color: AppColors.fleetGreen,
            icon: LucideIcons.flag,
            label: 'Dropoff',
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.deepNavy,
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrow_left, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Route Map',
          style: AppTypography.labelLg.copyWith(color: Colors.white),
        ),
        centerTitle: true,
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.deepNavy))
          : Column(
              children: [
                // ── Distance info cards ──
                if (_distanceToPickup != null)
                  _DistanceCard(
                    icon: LucideIcons.navigation,
                    iconColor: AppColors.navOrange,
                    label: 'Distance to pickup',
                    value: _distanceToPickup!,
                  ),
                if (_distancePickupToDropoff != null)
                  _DistanceCard(
                    icon: LucideIcons.flag,
                    iconColor: AppColors.fleetGreen,
                    label: 'Pickup to dropoff',
                    value: _distancePickupToDropoff!,
                  ),

                // ── Map ──
                Expanded(
                  child: FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: _driverPosition ??
                          pickup ??
                          const LatLng(3.8480, 11.5021),
                      initialZoom: 14.0,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.transitoo.driver',
                      ),
                      if (allPolylines.isNotEmpty)
                        PolylineLayer(polylines: allPolylines),
                      if (allMarkers.isNotEmpty)
                        MarkerLayer(markers: allMarkers),
                    ],
                  ),
                ),

                // ── Legend ──
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      vertical: 14, horizontal: 24),
                  color: AppColors.surfaceContainerLowest,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      const _LegendItem(
                          color: AppColors.deepNavy, label: 'You'),
                      if (pickup != null)
                        const _LegendItem(
                            color: AppColors.navOrange, label: 'Pickup'),
                      if (dropoff != null)
                        const _LegendItem(
                            color: AppColors.fleetGreen, label: 'Dropoff'),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

// ── Distance info card ──
class _DistanceCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  const _DistanceCard({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        border: Border(
          bottom:
              BorderSide(color: AppColors.outlineVariant.withOpacity(0.3)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppTypography.bodySm
                      .copyWith(color: AppColors.onSurfaceVariant),
                ),
                Text(
                  value,
                  style: AppTypography.headlineMd.copyWith(fontSize: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Map marker widget ──
class _MapMarker extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String label;

  const _MapMarker({
    required this.color,
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [
              BoxShadow(
                color: color.withOpacity(0.4),
                blurRadius: 6,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Icon(icon, color: Colors.white, size: 18),
        ),
        const SizedBox(height: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 4,
              ),
            ],
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Legend item ──
class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style:
              AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
        ),
      ],
    );
  }
}