// lib/screens/active_delivery_screen.dart
import 'dart:async';
import 'package:driver_app/core/models/driver_request.dart';
import 'package:driver_app/core/models/order_details.dart';
import 'package:driver_app/core/services/auth_service.dart';
import 'package:driver_app/core/services/location_service.dart';
import 'package:driver_app/core/services/order_service.dart';
import 'package:driver_app/core/services/route_service.dart';
import 'package:driver_app/core/theme/app_colors.dart';
import 'package:driver_app/core/theme/app_typography.dart';
import 'package:driver_app/core/utils/currency_formatter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

class ActiveDeliveryScreen extends StatefulWidget {
  final DriverRequest request;

  const ActiveDeliveryScreen({super.key, required this.request});

  @override
  State<ActiveDeliveryScreen> createState() => _ActiveDeliveryScreenState();
}

enum _DeliveryPhase {
  accepted,
  headingToPickup,
  atPickup,
  pickedUp,
  headingToDropoff,
  atDropoff,
  delivered,
}

class _ActiveDeliveryScreenState extends State<ActiveDeliveryScreen> {
  late _DeliveryPhase _phase;

  final MapController _mapController = MapController();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  StreamSubscription<Position>? _positionStream;

  LatLng? _currentPosition;
  OrderDetails? _orderDetails;

  bool _isLoadingOrder = true;
  bool _isTopCardExpanded = true;
  bool _mapReady = false;
  bool _hasFittedMapOnce = false;

  List<LatLng> _fetchedRoutePoints = [];
  bool _isFetchingRoute = false;
  LatLng? _routeOrigin;
  LatLng? _routeDestination;
  RouteResult? _lastRouteResult;

  // Yaoundé fallback center (always valid).
  static final LatLng _kDefaultCenter = LatLng(3.8480, 11.5021);

  static const List<_StepDef> _steps = [
    _StepDef(icon: LucideIcons.check, label: 'Accepted'),
    _StepDef(icon: LucideIcons.truck, label: 'To Pickup'),
    _StepDef(icon: LucideIcons.package, label: 'Picked Up'),
    _StepDef(icon: LucideIcons.truck, label: 'To Drop-off'),
    _StepDef(icon: LucideIcons.flag, label: 'Delivered'),
  ];

  @override
  void initState() {
    super.initState();
    print(
      '[ActiveDeliveryScreen] initState => '
      'requestId=${widget.request.requestId}',
    );
    _phase = _DeliveryPhase.headingToPickup;
    _initLocation();
    _fetchOrderDetails();
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    _sheetController.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────
  // VALIDATION HELPERS
  // ─────────────────────────────────────────────────────────────

  bool _isValidCoordinatePair(double? lat, double? lng) {
    if (lat == null || lng == null) return false;
    if (!lat.isFinite || !lng.isFinite) return false;
    if (lat == 0 && lng == 0) return false;
    return lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;
  }

  bool _isValidLatLng(LatLng? p) {
    if (p == null) return false;
    if (!p.latitude.isFinite || !p.longitude.isFinite) return false;
    if (p.latitude == 0 && p.longitude == 0) return false;
    return p.latitude >= -90 &&
        p.latitude <= 90 &&
        p.longitude >= -180 &&
        p.longitude <= 180;
  }

  LatLng? _safeLatLng(LatLng? p) => _isValidLatLng(p) ? p : null;

  List<LatLng> _uniquePoints(List<LatLng> points) {
    final seen = <String>{};
    final result = <LatLng>[];
    for (final p in points) {
      if (!_isValidLatLng(p)) continue;
      final key =
          '${p.latitude.toStringAsFixed(6)}_${p.longitude.toStringAsFixed(6)}';
      if (seen.add(key)) result.add(p);
    }
    return result;
  }

  bool _latLngEquals(LatLng a, LatLng b) =>
      (a.latitude - b.latitude).abs() < 0.00001 &&
      (a.longitude - b.longitude).abs() < 0.00001;

  // ─────────────────────────────────────────────────────────────
  // LOCATION / ORDER
  // ─────────────────────────────────────────────────────────────

  Future<void> _initLocation() async {
    try {
      final position = await LocationService.getCurrentPosition();
      if (!mounted) return;

      final latLng = _safeLatLng(LocationService.toLatLng(position));
      if (latLng != null) {
        setState(() => _currentPosition = latLng);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _fitMapToDelivery(force: true);
          _fetchRoute();
        });
      }

      _positionStream = LocationService.getPositionStream().listen((pos) {
        final latLng = _safeLatLng(LocationService.toLatLng(pos));
        if (!mounted || latLng == null) return;

        final oldPos = _currentPosition;
        setState(() => _currentPosition = latLng);

        if (oldPos != null) {
          final distance = const Distance().as(
            LengthUnit.Meter,
            oldPos,
            latLng,
          );
          if (distance > 50) {
            print(
              '[ActiveDeliveryScreen] moved ${distance.toStringAsFixed(0)} m, refetch',
            );
            _routeOrigin = null;
            _fetchRoute();
          }
        }
        _fitMapToDelivery();
      }, onError: (e) => print('[ActiveDeliveryScreen] stream err => $e'));
    } catch (e, st) {
      print('[ActiveDeliveryScreen] _initLocation error => $e');
      print(st);
    }
  }

  Future<void> _fetchOrderDetails() async {
    try {
      final token = await AuthService.getToken();
      if (token == null || token.isEmpty) {
        if (mounted) setState(() => _isLoadingOrder = false);
        return;
      }

      final result = await OrderService.getOrderDetails(
        orderId: widget.request.requestId,
        token: token,
      );

      if (!mounted) return;

      if (result['success'] == true && result['data'] != null) {
        final details = OrderDetails.fromJson(result['data']);
        setState(() {
          _orderDetails = details;
          _isLoadingOrder = false;
          final apiPhase = _phaseFromApiStatus(details.status);
          if (apiPhase != null) _phase = apiPhase;
        });

        WidgetsBinding.instance.addPostFrameCallback((_) {
          _fitMapToDelivery(force: true);
          _fetchRoute();
        });
      } else {
        setState(() => _isLoadingOrder = false);
      }
    } catch (e, st) {
      print('[ActiveDeliveryScreen] _fetchOrderDetails error => $e');
      print(st);
      if (mounted) setState(() => _isLoadingOrder = false);
    }
  }

  _DeliveryPhase? _phaseFromApiStatus(String? status) {
    switch (status) {
      case 'DRIVER_ASSIGNED':
      case 'DRIVER_ARRIVING':
        return _DeliveryPhase.headingToPickup;
      case 'DRIVER_ARRIVED':
        return _DeliveryPhase.atPickup;
      case 'PICKED_UP':
        return _DeliveryPhase.pickedUp;
      case 'IN_TRANSIT':
        return _DeliveryPhase.headingToDropoff;
      case 'ARRIVED_DESTINATION':
        return _DeliveryPhase.atDropoff;
      case 'DELIVERED':
        return _DeliveryPhase.delivered;
      default:
        return null;
    }
  }

  // ─────────────────────────────────────────────────────────────
  // EFFECTIVE DELIVERY DATA
  // ─────────────────────────────────────────────────────────────

  LatLng? get _effectivePickup {
    if (_isValidCoordinatePair(
      _orderDetails?.pickupLat,
      _orderDetails?.pickupLng,
    )) {
      return LatLng(_orderDetails!.pickupLat!, _orderDetails!.pickupLng!);
    }
    return _safeLatLng(widget.request.pickupLocation);
  }

  LatLng? get _effectiveDropoff {
    if (_isValidCoordinatePair(
      _orderDetails?.dropoffLat,
      _orderDetails?.dropoffLng,
    )) {
      return LatLng(_orderDetails!.dropoffLat!, _orderDetails!.dropoffLng!);
    }
    return _safeLatLng(widget.request.dropoffLocation);
  }

  String get _pickupTitle =>
      widget.request.pickupAddressName?.trim().isNotEmpty == true
          ? widget.request.pickupAddressName!.trim()
          : 'Pickup';

  String get _dropoffTitle =>
      widget.request.dropoffAddressName?.trim().isNotEmpty == true
          ? widget.request.dropoffAddressName!.trim()
          : 'Drop-off';

  String get _pickupSubtitle {
    final parts =
        [widget.request.pickupAddressStreet, widget.request.pickupAddressCity]
            .where((e) => e != null && e.trim().isNotEmpty)
            .cast<String>()
            .toList();
    return parts.isEmpty ? '' : parts.join(', ');
  }

  String get _dropoffSubtitle {
    final parts =
        [widget.request.dropoffAddressStreet, widget.request.dropoffAddressCity]
            .where((e) => e != null && e.trim().isNotEmpty)
            .cast<String>()
            .toList();
    return parts.isEmpty
        ? (widget.request.deliveryLocation.isNotEmpty
            ? widget.request.deliveryLocation
            : '')
        : parts.join(', ');
  }

  double? get _effectiveDistance =>
      _orderDetails?.distanceKm ??
      widget.request.distanceKm?.toDouble() ??
      _lastRouteResult?.distanceKm;

  double? get _effectiveDuration =>
      _orderDetails?.durationMinutes ??
      widget.request.etaMinutes?.toDouble() ??
      _lastRouteResult?.durationMinutes;

  LatLng get _fallbackCenter {
    final pickup = _effectivePickup;
    final dropoff = _effectiveDropoff;
    if (pickup != null && dropoff != null) {
      return LatLng(
        (pickup.latitude + dropoff.latitude) / 2,
        (pickup.longitude + dropoff.longitude) / 2,
      );
    }
    if (pickup != null) return pickup;
    if (dropoff != null) return dropoff;
    if (_isValidLatLng(_currentPosition)) return _currentPosition!;
    return _kDefaultCenter;
  }

  int get _activeStepIndex {
    switch (_phase) {
      case _DeliveryPhase.accepted:
        return 0;
      case _DeliveryPhase.headingToPickup:
      case _DeliveryPhase.atPickup:
        return 1;
      case _DeliveryPhase.pickedUp:
        return 2;
      case _DeliveryPhase.headingToDropoff:
      case _DeliveryPhase.atDropoff:
        return 3;
      case _DeliveryPhase.delivered:
        return 4;
    }
  }

  String get _statusText {
    switch (_phase) {
      case _DeliveryPhase.accepted:
        return 'Accepted';
      case _DeliveryPhase.headingToPickup:
        return 'Heading to Pickup';
      case _DeliveryPhase.atPickup:
        return 'At Pickup';
      case _DeliveryPhase.pickedUp:
        return 'Package Picked Up';
      case _DeliveryPhase.headingToDropoff:
        return 'Heading to Drop-off';
      case _DeliveryPhase.atDropoff:
        return 'At Drop-off';
      case _DeliveryPhase.delivered:
        return 'Delivered';
    }
  }

  Color get _statusColor {
    switch (_phase) {
      case _DeliveryPhase.delivered:
        return AppColors.fleetGreen;
      case _DeliveryPhase.atPickup:
      case _DeliveryPhase.atDropoff:
        return AppColors.navOrange;
      default:
        return AppColors.fleetGreen;
    }
  }

  // ─────────────────────────────────────────────────────────────
  // MAP LOGIC — ROBUST CRASH FIX
  // ─────────────────────────────────────────────────────────────

  void _fitMapToDelivery({bool force = false}) {
    if (!_mapReady) return;
    if (!force && _hasFittedMapOnce) return;

    final points = _uniquePoints([
      if (_isValidLatLng(_effectivePickup)) _effectivePickup!,
      if (_isValidLatLng(_effectiveDropoff)) _effectiveDropoff!,
      if (_isValidLatLng(_currentPosition)) _currentPosition!,
    ]);

    try {
      if (points.isEmpty) {
        _mapController.move(_kDefaultCenter, 14);
        _hasFittedMapOnce = true;
        return;
      }

      if (points.length == 1) {
        _mapController.move(points.first, 15.5);
        _hasFittedMapOnce = true;
        return;
      }

      final d = const Distance().as(
        LengthUnit.Meter,
        points.first,
        points.last,
      );
      if (d < 50) {
        _mapController.move(points.first, 15.5);
        _hasFittedMapOnce = true;
        return;
      }

      final bounds = LatLngBounds.fromPoints(points);
      final camera = _mapController.camera;

      // Check map layout size. Fallback to MediaQuery if layout hasn't exposed size yet.
      final screenH =
          camera.size.height == 0
              ? MediaQuery.sizeOf(context).height
              : camera.size.height;
      final screenW =
          camera.size.width == 0
              ? MediaQuery.sizeOf(context).width
              : camera.size.width;

      if (screenH == 0 || screenW == 0) {
        // Layout not correctly sized, wait a frame.
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _fitMapToDelivery(force: force),
        );
        return;
      }

      double padTop = 170.0;
      double padBottom = 300.0;
      double padLeft = 36.0;
      double padRight = 36.0;

      // Prevent padding from taking up more than 50% of the actual viewport
      // to avoid FlutterMap diving into infinite/negative boundaries.
      if (padTop + padBottom > screenH * 0.8) {
        padTop = screenH * 0.15;
        padBottom = screenH * 0.15;
      }
      if (padLeft + padRight > screenW * 0.8) {
        padLeft = screenW * 0.1;
        padRight = screenW * 0.1;
      }

      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: EdgeInsets.fromLTRB(padLeft, padTop, padRight, padBottom),
          minZoom: 5,
          maxZoom: 16, // Prevents infinity zooms
        ),
      );

      // Safety net: If fitCamera still resulted in a non-finite state because of
      // extreme lat/lng or viewport calculations, forcefully override it.
      final newCenter = _mapController.camera.center;
      if (!newCenter.latitude.isFinite ||
          !newCenter.longitude.isFinite ||
          !_mapController.camera.zoom.isFinite) {
        _mapController.move(points.first, 15.5);
      }
      _hasFittedMapOnce = true;
    } catch (e, st) {
      print('[ActiveDeliveryScreen] _fitMapToDelivery error => $e\n$st');
      try {
        _mapController.move(
          points.isNotEmpty ? points.first : _kDefaultCenter,
          14,
        );
      } catch (_) {}
    }
  }

  List<LatLng> get _routePoints {
    if (_fetchedRoutePoints.length >= 2) {
      return _fetchedRoutePoints.where(_isValidLatLng).toList(growable: false);
    }

    final pickup = _safeLatLng(_effectivePickup);
    final dropoff = _safeLatLng(_effectiveDropoff);
    final target = switch (_phase) {
      _DeliveryPhase.accepted ||
      _DeliveryPhase.headingToPickup ||
      _DeliveryPhase.atPickup => pickup,
      _ => dropoff,
    };

    final cur = _safeLatLng(_currentPosition);
    if (cur == null || target == null) return const [];
    // Skip if the straight line is microscopic — avoids the tiny-bounds panic.
    final d = const Distance().as(LengthUnit.Meter, cur, target);
    if (d < 5) return const [];

    return [cur, target];
  }

  Future<void> _fetchRoute() async {
    if (_isFetchingRoute) return;

    final LatLng? origin = _currentPosition;
    LatLng? destination;
    switch (_phase) {
      case _DeliveryPhase.accepted:
      case _DeliveryPhase.headingToPickup:
      case _DeliveryPhase.atPickup:
        destination = _effectivePickup;
        break;
      case _DeliveryPhase.pickedUp:
      case _DeliveryPhase.headingToDropoff:
      case _DeliveryPhase.atDropoff:
      case _DeliveryPhase.delivered:
        destination = _effectiveDropoff;
        break;
    }

    if (!_isValidLatLng(origin) || !_isValidLatLng(destination)) {
      print('[ActiveDeliveryScreen] _fetchRoute skipped => invalid coords');
      return;
    }

    if (_routeOrigin != null &&
        _routeDestination != null &&
        _latLngEquals(_routeOrigin!, origin!) &&
        _latLngEquals(_routeDestination!, destination!)) {
      return;
    }

    setState(() => _isFetchingRoute = true);
    _routeOrigin = origin;
    _routeDestination = destination;

    final result = await RouteService.getRoute(
      origin: origin!,
      destination: destination!,
    );

    if (!mounted) return;

    setState(() {
      _isFetchingRoute = false;
      if (result != null && result.points.length >= 2) {
        _fetchedRoutePoints = result.points.where(_isValidLatLng).toList();
        _lastRouteResult = result;
        print(
          '[ActiveDeliveryScreen] route ok => '
          '${_fetchedRoutePoints.length} pts',
        );
      } else {
        _fetchedRoutePoints = [];
        _lastRouteResult = null;
      }
    });
  }

  // ─────────────────────────────────────────────────────────────
  // ACTIONS
  // ─────────────────────────────────────────────────────────────

  Future<void> _callClient() async {
    final phone = widget.request.clientPhone.trim();

    if (phone.isEmpty || phone == 'N/A') {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No phone number available')),
      );
      return;
    }

    // Clean the number: keep only digits, +, and spaces
    final cleanPhone = phone.replaceAll(RegExp(r'[^\d+\s]'), '').trim();

    final uri = Uri(scheme: 'tel', path: cleanPhone);

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      print('[ActiveDeliveryScreen] _callClient launched=$launched uri=$uri');

      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open phone app')),
        );
      }
    } catch (e) {
      print('[ActiveDeliveryScreen] _callClient error => $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error opening dialer: $e')));
      }
    }
  }

  void _openNavigation() => ScaffoldMessenger.of(
    context,
  ).showSnackBar(const SnackBar(content: Text('Open external navigation')));

  void _openChat() => ScaffoldMessenger.of(
    context,
  ).showSnackBar(const SnackBar(content: Text('Chat coming soon')));

  void _reportIssue() => ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Report issue flow coming soon')),
  );

  void _centerOnUser() {
    if (_isValidLatLng(_currentPosition)) {
      _mapController.move(_currentPosition!, 16);
    } else {
      _fitMapToDelivery(force: true);
    }
  }

  void _showMoreOptions() {
    showModalBottomSheet(
      context: context,
      builder:
          (context) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(
                    LucideIcons.alertTriangle,
                    color: AppColors.error,
                  ),
                  title: const Text('Report an Issue'),
                  onTap: () {
                    Navigator.pop(context);
                    _reportIssue();
                  },
                ),
                ListTile(
                  leading: const Icon(LucideIcons.info),
                  title: const Text('Delivery Info'),
                  onTap: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
    );
  }

  void _advancePhase() {
    setState(() {
      switch (_phase) {
        case _DeliveryPhase.accepted:
          _phase = _DeliveryPhase.headingToPickup;
        case _DeliveryPhase.headingToPickup:
          _phase = _DeliveryPhase.atPickup;
        case _DeliveryPhase.atPickup:
          _phase = _DeliveryPhase.pickedUp;
        case _DeliveryPhase.pickedUp:
          _phase = _DeliveryPhase.headingToDropoff;
        case _DeliveryPhase.headingToDropoff:
          _phase = _DeliveryPhase.atDropoff;
        case _DeliveryPhase.atDropoff:
          _phase = _DeliveryPhase.delivered;
        case _DeliveryPhase.delivered:
          Navigator.of(context).maybePop();
      }
    });
    _routeOrigin = null;
    _fetchedRoutePoints = [];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fitMapToDelivery(force: true);
      _fetchRoute();
    });
  }

  // ─────────────────────────────────────────────────────────────
  // HELPERS
  // ─────────────────────────────────────────────────────────────

  double? _parseAmount(String? raw) {
    if (raw == null) return null;
    return double.tryParse(raw.replaceAll(',', '').trim());
  }

  String _formatPrice(String? raw) {
    final amount = _parseAmount(raw);
    return amount == null ? '—' : CurrencyFormatter.formatFCFA(amount);
  }

  String _shortRequestId(String id) =>
      id.trim().isEmpty
          ? '—'
          : (id.length > 8 ? id.substring(0, 8) : id).toUpperCase();

  // ─────────────────────────────────────────────────────────────
  // BUILD
  // ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isNarrow = size.width < 380;
    final hPad = isNarrow ? 12.0 : 16.0;

    return PopScope(
      canPop: _phase == _DeliveryPhase.delivered,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Stack(
          children: [
            Positioned.fill(child: _buildMap()),

            Positioned(
              top: size.height * 0.27,
              right: hPad,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _mapCircleButton(
                    icon: LucideIcons.layers,
                    onTap: () => print('[ActiveDeliveryScreen] layers'),
                  ),
                  const SizedBox(height: 8),
                  _mapCircleButton(
                    icon: LucideIcons.crosshair,
                    onTap: _centerOnUser,
                  ),
                  const SizedBox(height: 8),
                  _mapCircleButton(
                    icon: LucideIcons.barChart3,
                    onTap: () => print('[ActiveDeliveryScreen] stats'),
                  ),
                ],
              ),
            ),

            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
                  child: _buildTopDeliveryCard(),
                ),
              ),
            ),

            _buildDraggableBottomSheet(),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // MAP
  // ─────────────────────────────────────────────────────────────

  Widget _buildMap() {
    final pickup = _safeLatLng(_effectivePickup);
    final dropoff = _safeLatLng(_effectiveDropoff);
    final cur = _safeLatLng(_currentPosition);
    final routePoints = _routePoints;

    print(
      '[ActiveDeliveryScreen] _buildMap => '
      'pickup=$pickup dropoff=$dropoff current=$cur '
      'route=${routePoints.length} pts',
    );

    final List<Polyline> polylines = [];
    if (routePoints.length >= 2) {
      polylines.addAll([
        Polyline(
          points: routePoints,
          color: AppColors.primary.withValues(alpha: 0.20),
          strokeWidth: 10,
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
        Polyline(
          points: routePoints,
          color: AppColors.primary,
          strokeWidth: 5,
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
      ]);
    }

    final List<Marker> markers = [];
    if (pickup != null) {
      markers.add(
        Marker(
          point: pickup,
          width: 160,
          height: 92,
          alignment: Alignment.topCenter,
          child: _mapLabel(
            'Pickup',
            
            LucideIcons.package,
            AppColors.navOrange,
          ),
        ),
      );
    }
    if (dropoff != null) {
      markers.add(
        Marker(
          point: dropoff,
          width: 160,
          height: 92,
          alignment: Alignment.topCenter,
          child: _mapLabel(
            'Drop-off',
           
            LucideIcons.mapPin,
            AppColors.error,
          ),
        ),
      );
    }
    if (cur != null) {
      markers.add(
        Marker(
          point: cur,
          width: 44,
          height: 44,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.30),
                  blurRadius: 10,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: const Center(
              child: Icon(LucideIcons.car, size: 16, color: Colors.white),
            ),
          ),
        ),
      );
    }

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _fallbackCenter,
        initialZoom: 14,
        onMapReady: () {
          print('[ActiveDeliveryScreen] map ready');
          _mapReady = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _fitMapToDelivery(force: true);
            _fetchRoute();
          });
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'driver_app',
          errorTileCallback:
              (tile, error, stackTrace) =>
                  print('[ActiveDeliveryScreen] tile error => $error'),
        ),

        if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),

        if (markers.isNotEmpty) MarkerLayer(markers: markers),

        if (_isFetchingRoute)
          Positioned(
            top: MediaQuery.of(context).size.height * 0.38,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.10),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Calculating route...',
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

        if (_isLoadingOrder) const Center(child: CircularProgressIndicator()),
      ],
    );
  }

  Widget _mapLabel(String badge, IconData icon, Color color) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: IntrinsicWidth(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 14, color: color),
                      const SizedBox(width: 6),
                      Text(
                        badge,
                        style: AppTypography.labelSm.copyWith(
                          color: color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 130),
                    // child: Text(
                    //   title,
                    //   maxLines: 2,
                    //   overflow: TextOverflow.ellipsis,
                    //   textAlign: TextAlign.center,
                    //   style: AppTypography.bodySm.copyWith(
                    //     color: AppColors.onSurface,
                    //     fontWeight: FontWeight.w600,
                    //   ),
                    // ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            width: 3,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      );

  Widget _buildRouteChip() {
    final minutes = _effectiveDuration?.round();
    final distance = _effectiveDistance;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(LucideIcons.car, size: 18, color: AppColors.onSurface),
          const SizedBox(width: 10),
          Text(
            minutes != null ? '$minutes min' : '--',
            style: AppTypography.headlineSm,
          ),
          const SizedBox(width: 12),
          Text(
            distance != null ? '${distance.toStringAsFixed(1)} km' : '--',
            style: AppTypography.bodyMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          if (_isFetchingRoute) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _mapPillButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: AppColors.primary),
          const SizedBox(width: 6),
          Text(
            label,
            style: AppTypography.labelLg.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _mapCircleButton({
    required IconData icon,
    required VoidCallback onTap,
  }) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Icon(icon, size: 20, color: AppColors.onSurface),
    ),
  );

  Widget _buildTopDeliveryCard() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(LucideIcons.chevronLeft, size: 20),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Delivery #${_shortRequestId(widget.request.requestId)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.headlineMd.copyWith(fontSize: 16),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: _statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySm.copyWith(
                              color: _statusColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: _callClient,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(LucideIcons.phone, size: 20),
                ),
              ),
              // const SizedBox(width: 8),
              // GestureDetector(
              //   onTap: _showMoreOptions,
              //   child: Container(
              //     padding: const EdgeInsets.all(10),
              //     decoration: BoxDecoration(
              //       color: AppColors.surfaceContainerLow,
              //       borderRadius: BorderRadius.circular(10),
              //     ),
              //     child: const Icon(LucideIcons.moreVertical, size: 20),
              //   ),
              // ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap:
                    () => setState(
                      () => _isTopCardExpanded = !_isTopCardExpanded,
                    ),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    _isTopCardExpanded
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
          if (_isTopCardExpanded) ...[
            const SizedBox(height: 14),
            _buildCompactStepIndicator(),
          ],
        ],
      ),
    );
  }

  Widget _buildCompactStepIndicator() {
    final active = _activeStepIndex;
    final isNarrow = MediaQuery.of(context).size.width < 390;
    return SizedBox(
      height: isNarrow ? 72 : 78,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List.generate(_steps.length * 2 - 1, (i) {
          if (i.isEven) {
            final idx = i ~/ 2;
            return Expanded(
              child: _CompactStepCircle(
                def: _steps[idx],
                completed: idx < active,
                active: idx == active,
                small: isNarrow,
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(top: 15),
            child: _StepLine(completed: (i ~/ 2) < active),
          );
        }),
      ),
    );
  }

  Widget _buildDraggableBottomSheet() {
    return DraggableScrollableSheet(
      controller: _sheetController,
      initialChildSize: 0.45,
      minChildSize: 0.12,
      maxChildSize: 0.86,
      snap: true,
      snapSizes: const [0.12, 0.45, 0.86],
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 20,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SingleChildScrollView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 12, bottom: 8),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                _buildSheetHeader(),
                const SizedBox(height: 16),
                _buildInfoCards(),
                const SizedBox(height: 12),
                // _buildAddressCards(),
                // const SizedBox(height: 16),
                _buildStatsRow(),
                const SizedBox(height: 16),
                _buildActionButtons(),
                const SizedBox(height: 10),
                if (_phase == _DeliveryPhase.headingToPickup ||
                    _phase == _DeliveryPhase.headingToDropoff)
                  Center(
                    child: Text(
                      _phase == _DeliveryPhase.headingToPickup
                          ? 'Arrived at pickup location?'
                          : 'Arrived at drop-off location?',
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                _buildReportIssue(),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSheetHeader() => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Flexible(
        child: Text(
          'Delivery Details',
          style: AppTypography.headlineMd.copyWith(fontSize: 18),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const SizedBox(width: 8),
      _badge(
        icon: LucideIcons.package,
        label:
            widget.request.packageType?.trim().isNotEmpty == true
                ? widget.request.packageType!
                : 'Package',
        color: AppColors.fleetGreen,
      ),
    ],
  );

  Widget _buildInfoCards() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: _buildClientCard()),
      // const SizedBox(width: 12),
      // Expanded(child: _buildPackageCard()),
    ],
  );

  Widget _buildAddressCards() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: _buildPickupCard()),
      const SizedBox(width: 12),
      Expanded(child: _buildDropoffCard()),
    ],
  );

  Widget _buildClientCard() => _infoTile(
    headerIcon: LucideIcons.user,
    headerLabel: 'Client',
    trailing: GestureDetector(
      onTap: _callClient,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(
          LucideIcons.phone,
          size: 16,
          color: AppColors.primary,
        ),
      ),
    ),
    children: [
      Text(
        widget.request.clientName,
        style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Text(
        widget.request.clientPhone,
        style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
      ),
    ],
  );

  Widget _buildPackageCard() {
    final details = [
      if ((widget.request.packageWeight ?? '').trim().isNotEmpty)
        widget.request.packageWeight!,
      if ((widget.request.packageSize ?? '').trim().isNotEmpty)
        widget.request.packageSize!,
    ].join(' • ');
    return _infoTile(
      headerIcon: LucideIcons.package,
      headerLabel: 'Package',
      children: [
        Text(
          widget.request.packageType?.trim().isNotEmpty == true
              ? widget.request.packageType!
              : 'Package',
          style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          details.isNotEmpty ? details : 'Standard parcel',
          style: AppTypography.bodySm.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildPickupCard() => _infoTile(
    headerIcon: LucideIcons.package,
    headerLabel: 'Pickup',
    children: [
      Text(
        _pickupTitle,
        style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Text(
        _pickupSubtitle,
        style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
      ),
    ],
  );

  Widget _buildDropoffCard() => _infoTile(
    headerIcon: LucideIcons.mapPin,
    headerLabel: 'Drop-off',
    children: [
      Text(
        _dropoffTitle,
        style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Text(
        _dropoffSubtitle,
        style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
      ),
    ],
  );

  Widget _buildStatsRow() {
    final distance = _effectiveDistance;
    final duration = _effectiveDuration;
    final earnings = _formatPrice(widget.request.clientPrice);
    return Row(
      children: [
        Expanded(
          child: _statCard(
            icon: LucideIcons.banknote,
            label: 'Earnings',
            value: earnings,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _statCard(
            icon: LucideIcons.clock3,
            label: 'ETA',
            value: duration != null ? '${duration.round()} min' : '—',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _statCard(
            icon: LucideIcons.map,
            label: 'Distance',
            value: distance != null ? '${distance.toStringAsFixed(1)} km' : '—',
          ),
        ),
      ],
    );
  }

  Widget _buildActionButtons() {
    final primaryLabel = switch (_phase) {
      _DeliveryPhase.accepted ||
      _DeliveryPhase.headingToPickup => 'Mark arrived at pickup',
      _DeliveryPhase.atPickup => 'Confirm pickup',
      _DeliveryPhase.pickedUp ||
      _DeliveryPhase.headingToDropoff => 'Mark arrived at drop-off',
      _DeliveryPhase.atDropoff => 'Complete delivery',
      _DeliveryPhase.delivered => 'Back',
    };
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _openChat,
            icon: const Icon(LucideIcons.messageCircle),
            label: const Text('Chat'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: FilledButton.icon(
            onPressed: _advancePhase,
            icon: const Icon(LucideIcons.check),
            label: Text(primaryLabel),
          ),
        ),
      ],
    );
  }

  Widget _buildReportIssue() => GestureDetector(
    onTap: _reportIssue,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.16)),
      ),
      child: Row(
        children: [
          const Icon(
            LucideIcons.alertTriangle,
            color: AppColors.error,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Report an issue with this delivery',
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Icon(
            LucideIcons.chevronRight,
            size: 18,
            color: AppColors.error,
          ),
        ],
      ),
    ),
  );

  Widget _badge({
    required IconData icon,
    required String label,
    required Color color,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTypography.labelSm.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  Widget _infoTile({
    required IconData headerIcon,
    required String headerLabel,
    Widget? trailing,
    required List<Widget> children,
  }) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: AppColors.outlineVariant.withValues(alpha: 0.5),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(headerIcon, size: 16, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                headerLabel,
                style: AppTypography.labelLg.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
        const SizedBox(height: 12),
        ...children,
      ],
    ),
  );

  Widget _statCard({
    required IconData icon,
    required String label,
    required String value,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    decoration: BoxDecoration(
      color: AppColors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: AppColors.outlineVariant.withValues(alpha: 0.5),
      ),
    ),
    child: Column(
      children: [
        Icon(icon, size: 18, color: AppColors.primary),
        const SizedBox(height: 8),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTypography.bodySm.copyWith(
            color: AppColors.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.labelSm.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

// ─────────────────────────────────────────────────────────────
// STEPPER WIDGETS
// ─────────────────────────────────────────────────────────────

class _StepDef {
  final IconData icon;
  final String label;
  const _StepDef({required this.icon, required this.label});
}

class _CompactStepCircle extends StatelessWidget {
  final _StepDef def;
  final bool completed;
  final bool active;
  final bool small;
  const _CompactStepCircle({
    required this.def,
    required this.completed,
    required this.active,
    required this.small,
  });

  @override
  Widget build(BuildContext context) {
    final done = completed || active;
    final bg = done ? AppColors.fleetGreen : AppColors.outlineVariant;
    final fg = done ? Colors.white : AppColors.outline;
    final labelColor = done ? AppColors.fleetGreen : AppColors.outline;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: small ? 28 : 32,
          height: small ? 28 : 32,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            boxShadow:
                active
                    ? [
                      BoxShadow(
                        color: AppColors.fleetGreen.withValues(alpha: 0.28),
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ]
                    : null,
          ),
          child: Icon(
            completed ? LucideIcons.check : def.icon,
            size: small ? 14 : 16,
            color: fg,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          def.label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.labelXs.copyWith(
            color: labelColor,
            fontWeight: active ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _StepLine extends StatelessWidget {
  final bool completed;

  const _StepLine({required this.completed});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 2,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: completed ? AppColors.fleetGreen : AppColors.outlineVariant,
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}
