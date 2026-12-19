// lib/core/widgets/request_map_screen.dart
// Route overview map: driver → pickup → drop-off.
// Same Google-grade marker language as ActiveDeliveryScreen:
// teardrop pins (tip-anchored, halo labels), driver puck with
// accuracy halo + pulse, white-cased routes, OSM attribution.
// FULLY LOCALIZED. Long FR labels never overflow (halo text is
// measured and ellipsized by the pin builder).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../models/driver_request.dart';
import '../services/location_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'map/osm_map_styles.dart';
import 'map/pro_map_markers.dart';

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
  OsmMapStyle _mapStyle = OsmMapStyle.standard;

  @override
  void initState() {
    super.initState();
    _loadStyle();
    _initMap();
  }

  Future<void> _loadStyle() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _mapStyle = OsmMapStyleX.fromPref(prefs.getString('map_style'));
    });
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

  /// Shadow → white casing → colored core (same language as the
  /// active-delivery map).
  List<Polyline> _casedRoute(List<LatLng> pts, Color core) => [
        Polyline(
          points: pts,
          color: Colors.black.withValues(alpha: 0.10),
          strokeWidth: 9,
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
        Polyline(
          points: pts,
          color: Colors.white.withValues(alpha: 0.95),
          strokeWidth: 7,
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
        Polyline(
          points: pts,
          color: core,
          strokeWidth: 4,
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pickup = widget.request.pickupLocation;
    final dropoff = widget.request.dropoffLocation;

    final allPolylines = <Polyline>[];
    if (_driverPosition != null && pickup != null) {
      allPolylines.addAll(
        _casedRoute([_driverPosition!, pickup], AppColors.navOrange),
      );
    }
    if (pickup != null && dropoff != null) {
      allPolylines.addAll(
        _casedRoute([pickup, dropoff], AppColors.fleetGreen),
      );
    }

    final allMarkers = <Marker>[];
    if (pickup != null) {
      allMarkers.add(
        ProPinMarker.build(
          key: const ValueKey('rm_pin_pickup'),
          point: pickup,
          color: AppColors.navOrange,
          icon: LucideIcons.package,
          label: l10n.pickup,
          emphasized: true,
        ),
      );
    }
    if (dropoff != null) {
      allMarkers.add(
        ProPinMarker.build(
          key: const ValueKey('rm_pin_dropoff'),
          point: dropoff,
          color: AppColors.error,
          icon: LucideIcons.flag,
          label: l10n.delivery,
        ),
      );
    }
    if (_driverPosition != null) {
      // Driver LAST → always on top of pins and routes.
      allMarkers.add(
        DriverLocationMarker.build(
          key: const ValueKey('rm_driver_puck'),
          point: _driverPosition!,
          navigating: false,
          accuracyRadiusPx: 30,
          pulse: true,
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
          l10n.routeMap,
          style: AppTypography.labelLg.copyWith(color: Colors.white),
        ),
        centerTitle: true,
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.deepNavy),
            )
          : Column(
              children: [
                if (_distanceToPickup != null)
                  _DistanceCard(
                    icon: LucideIcons.navigation,
                    iconColor: AppColors.navOrange,
                    label: l10n.distanceToPickup,
                    value: _distanceToPickup!,
                  ),
                if (_distancePickupToDropoff != null)
                  _DistanceCard(
                    icon: LucideIcons.flag,
                    iconColor: AppColors.fleetGreen,
                    label: l10n.pickupToDropoff,
                    value: _distancePickupToDropoff!,
                  ),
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
                      buildOsmTileLayer(_mapStyle),
                      if (allPolylines.isNotEmpty)
                        PolylineLayer(polylines: allPolylines),
                      if (allMarkers.isNotEmpty)
                        MarkerLayer(markers: allMarkers),
                      const Positioned(
                        left: 10,
                        bottom: 10,
                        child: OsmAttributionChip(),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 24,
                  ),
                  color: AppColors.surfaceContainerLowest,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _LegendItem(
                        color: AppColors.fleetGreen,
                        label: l10n.youLabel,
                      ),
                      if (pickup != null)
                        _LegendItem(
                          color: AppColors.navOrange,
                          label: l10n.pickup,
                        ),
                      if (dropoff != null)
                        _LegendItem(
                          color: AppColors.error,
                          label: l10n.delivery,
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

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
          bottom: BorderSide(
            color: AppColors.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.12),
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
                  style: AppTypography.bodySm.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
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

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Flexible(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}