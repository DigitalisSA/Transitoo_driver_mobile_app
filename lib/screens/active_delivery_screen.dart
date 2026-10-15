// lib/screens/active_delivery_screen.dart
//
// SIMPLIFIED DELIVERY FLOW (TOS-only):
//
//   Accept ─▶ Heading to Pickup
//             │  GPS geofence (≤ 150 m + accuracy) → AUTO "At Pickup"
//             ▼  (no backend call — TDS /trip/start is GONE)
//           [Confirm Package Pickup] → TOS PATCH /api/orders/{orderId}/pickup
//             ▼
//           Heading to Drop-off
//             │  GPS geofence → AUTO "At Drop-off" (+ client notified via TNOT)
//             ▼  (no backend call — TDS /trip/finish is GONE)
//           [Complete Delivery] → TOS PATCH /api/orders/{orderId}/deliver
//             ▼
//           Delivered → Back to Home
//
// Buttons: Call Client (opens dialer, number pre-typed) + ONE status button
// per phase. The old "Mark arrived at pickup/dropoff" buttons are removed.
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
import 'package:driver_app/core/services/user_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:driver_app/core/services/trip_service.dart';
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
  atPickup, // ← set AUTOMATICALLY by the GPS geofence
  pickedUp,
  headingToDropoff,
  atDropoff, // ← set AUTOMATICALLY by the GPS geofence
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

  // ── Driver identity — only used for TNOT notification metadata ──
  String? _driverId; // decoded from the driver JWT
  String? _driverName; // real driver name for notification templates

  bool _isSubmittingAction = false;
  bool _isOrderCancelled = false;
  double _gpsAccuracyM = 25; // sane default until the first GPS fix
  double? _distanceToPickupM;
  double? _distanceToDropoffM;

  /// Geofence radius for pickup/drop-off zones (matches backend radius_m: 150).
  static const double _kArrivalRadiusM = 150;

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
    _loadDriverId();
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    _sheetController.dispose();
    super.dispose();
  }

  double _sanitizeAccuracy(double? accuracy) {
    if (accuracy == null || !accuracy.isFinite || accuracy < 0) return 25;
    // Cap so GPS drift can't widen the geofence absurdly.
    return accuracy.clamp(0.0, 100.0).toDouble();
  }

  void _updateArrivalDistances() {
    final cur = _safeLatLng(_currentPosition);
    final pickup = _effectivePickup;
    final dropoff = _effectiveDropoff;
    _distanceToPickupM =
        (cur != null && _isValidLatLng(pickup))
            ? const Distance().as(LengthUnit.Meter, cur, pickup!)
            : null;
    _distanceToDropoffM =
        (cur != null && _isValidLatLng(dropoff))
            ? const Distance().as(LengthUnit.Meter, cur, dropoff!)
            : null;
  }

  /// Fail-open: if distance can't be computed, never trap the driver.
  bool _isInsideArrivalZone(double? distanceM) {
    if (distanceM == null) return true;
    return distanceM <= _kArrivalRadiusM + _gpsAccuracyM;
  }

  bool get _canConfirmPickupArrival => _isInsideArrivalZone(_distanceToPickupM);
  bool get _canConfirmDropoffArrival =>
      _isInsideArrivalZone(_distanceToDropoffM);

  String _formatDistanceM(double m) =>
      m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';

  // ═══════════════════════════════════════════════════════════
  // AUTO ARRIVAL — replaces TDS /trip/start & /trip/finish.
  // The GPS geofence marks arrival automatically: NO backend call.
  // Called after every distance recomputation (first fix, stream tick,
  // and once order coordinates are known).
  // ═══════════════════════════════════════════════════════════
  void _checkAutoArrival() {
    if (!mounted || _isOrderCancelled) return;
    switch (_phase) {
      case _DeliveryPhase.accepted:
      case _DeliveryPhase.headingToPickup:
        if (_canConfirmPickupArrival) {
          print(
            '[ActiveDeliveryScreen] AUTO arrival at PICKUP zone '
            '(${_formatDistanceM(_distanceToPickupM ?? 0)} from target)',
          );
          HapticFeedback.mediumImpact();
          _transitionPhase(_DeliveryPhase.atPickup);
          _showActionSnack('You have arrived at the pickup point');
        }
        break;

      case _DeliveryPhase.pickedUp:
      case _DeliveryPhase.headingToDropoff:
        if (_canConfirmDropoffArrival) {
          print(
            '[ActiveDeliveryScreen] AUTO arrival at DROP-OFF zone '
            '(${_formatDistanceM(_distanceToDropoffM ?? 0)} from target)',
          );
          HapticFeedback.mediumImpact();
          _transitionPhase(_DeliveryPhase.atDropoff);
          _showActionSnack('You have arrived at the drop-off point');
          _notifyDriverArrivedAtDropoff(); // best-effort client notification
        }
        break;

      default:
        break; // atPickup / atDropoff / delivered — nothing to auto-advance
    }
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

  // get driver identity (id from JWT + display name from saved user data)
  Future<void> _loadDriverId() async {
    final token = await AuthService.getToken();
    final id =
        (token != null && token.isNotEmpty)
            ? TripService.extractDriverIdFromToken(token)
            : null;

    // real driver name → {{driver_name}} in TNOT templates
    final name = (await UserService.getFullName())?.trim();

    print('[ActiveDeliveryScreen] driverId => $id | driverName => $name');
    if (!mounted) return;
    setState(() {
      if (id != null && id.isNotEmpty) _driverId = id;
      if (name != null && name.isNotEmpty) _driverName = name;
    });
  }

  // ─────────────────────────────────────────────────────────────
  // LOCATION / ORDER
  // ─────────────────────────────────────────────────────────────

  Future<void> _initLocation() async {
    try {
      final position = await LocationService.getCurrentPosition();
      if (!mounted) return;

      // getCurrentPosition() may return null (no fix / permission).
      if (position != null) {
        final latLng = _safeLatLng(LocationService.toLatLng(position));
        if (latLng != null) {
          setState(() {
            _currentPosition = latLng;
            _gpsAccuracyM = _sanitizeAccuracy(position.accuracy);
            _updateArrivalDistances();
          });
          _checkAutoArrival(); // ← may already be inside the pickup zone
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _fitMapToDelivery(force: true);
            _fetchRoute();
          });
        }
      }

      _positionStream = LocationService.getPositionStream().listen((pos) {
        final latLng = _safeLatLng(LocationService.toLatLng(pos));
        if (!mounted || latLng == null) return;

        final oldPos = _currentPosition;
        setState(() {
          _currentPosition = latLng;
          _gpsAccuracyM = _sanitizeAccuracy(pos.accuracy);
          _updateArrivalDistances();
        });
        _checkAutoArrival(); // ← geofence marks arrival automatically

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
        _updateArrivalDistances(); // order coords now known
        _checkAutoArrival(); // ← driver may already be at the pickup point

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
      case 'IN_PROGRESS': // actual TOS status after /pickup
        return _DeliveryPhase.headingToDropoff;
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
    final parts = [
      widget.request.dropoffAddressStreet,
      widget.request.dropoffAddressCity,
    ]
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
        return 1; // travelling → "To Pickup" is the current task
      case _DeliveryPhase.atPickup:
        return 2; // arrived → "To Pickup" gets ✓, "Picked Up" becomes active
      case _DeliveryPhase.pickedUp:
        return 3; // "Picked Up" gets ✓, "To Drop-off" becomes active
      case _DeliveryPhase.headingToDropoff:
        return 3; // travelling → "To Drop-off" is the current task
      case _DeliveryPhase.atDropoff:
        return 4; // arrived → "To Drop-off" gets ✓, "Delivered" becomes active
      case _DeliveryPhase.delivered:
        return _steps.length; // beyond last index → every step renders ✓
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
  // CALL CLIENT — replaces the old Chat button.
  // Opens the phone dialer with the client's number ALREADY TYPED IN
  // (url_launcher "tel:" + CALL_PHONE permission in the AndroidManifest).
  // ─────────────────────────────────────────────────────────────
  Future<void> _callClient() async {
    final rawPhone = widget.request.clientPhone.trim();
    if (rawPhone.isEmpty || rawPhone == 'N/A') {
      _showActionSnack('No client phone number for this delivery.', error: true);
      return;
    }

    // Keep only digits and the leading + — spaces/symbols break tel: URIs.
    final cleanPhone = rawPhone.replaceAll(RegExp(r'[^+0-9]'), '');
    final uri = Uri(scheme: 'tel', path: cleanPhone);
    print('[ActiveDeliveryScreen] _callClient → $uri');

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _showActionSnack('Could not open the phone dialer.', error: true);
      }
    } catch (e) {
      print('[ActiveDeliveryScreen] _callClient error => $e');
      if (mounted) {
        _showActionSnack('Could not open the phone dialer.', error: true);
      }
    }
  }

  String get _clientInitials {
    final parts = widget.request.clientName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    return parts
        .take(2)
        .map((p) => p.isNotEmpty ? p[0].toUpperCase() : '')
        .join();
  }

  void _openNavigation() => ScaffoldMessenger.of(
    context,
  ).showSnackBar(const SnackBar(content: Text('Open external navigation')));

  void _reportIssue() => _showCancelDeliverySheet();

  void _showCancelDeliverySheet() {
    if (_phase == _DeliveryPhase.delivered || _isOrderCancelled) return;
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      builder:
          (_) => _CancelDeliverySheet(
            orderId: widget.request.requestId,
            onCancelled: _onDeliveryCancelled,
          ),
    );
  }

  Future<void> _onDeliveryCancelled(DriverCancellationReason reason) async {
    final token = await AuthService.getToken();
    if (!mounted) return;
    setState(() => _isOrderCancelled = true);
    _showActionSnack('Delivery cancelled — the client has been notified');
    _notifyTripEvent(
      event: 'ORDER_CANCELLED_BY_DRIVER',
      templateName: 'order_cancelled',
      title: 'Your delivery has been cancelled',
      message:
          'Your delivery was cancelled by the driver. Reason: ${reason.label}',
      templateVariables: {..._baseTemplateVars, 'reason': reason.label},
      token: token,
    );
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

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
                    LucideIcons.triangle_alert,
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

  void _transitionPhase(_DeliveryPhase next) {
    setState(() => _phase = next);
    _routeOrigin = null;
    _fetchedRoutePoints = [];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fitMapToDelivery(force: true);
      _fetchRoute();
    });
  }

  // ═══════════════════════════════════════════════════════════
  // ORDER ACTIONS — the ONLY two backend status calls left:
  //   TOS PATCH /api/orders/{orderId}/pickup
  //   TOS PATCH /api/orders/{orderId}/deliver
  // (arrival is automatic via the geofence — see _checkAutoArrival)
  // ═══════════════════════════════════════════════════════════

  Future<void> _submitOrderAction(Future<void> Function() action) async {
    if (_isSubmittingAction) return;
    setState(() => _isSubmittingAction = true);
    try {
      await action();
    } catch (e, st) {
      print('[ActiveDeliveryScreen] order action error => $e\n$st');
      if (mounted) {
        _showActionSnack(
          'Something went wrong. Please try again.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmittingAction = false);
    }
  }

  Future<String?> _requireToken() async {
    final token = await AuthService.getToken();
    if (token == null || token.isEmpty) {
      if (mounted) {
        _showActionSnack(
          'Authentication required. Please sign in again.',
          error: true,
        );
      }
      return null;
    }
    return token;
  }

  /// BUTTON 1 — "Confirm Package Pickup" → TOS /orders/{orderId}/pickup
  /// (arrival at the pickup was already marked automatically by the geofence)
  Future<void> _confirmPickup() {
    return _submitOrderAction(() async {
      final token = await _requireToken();
      if (token == null) return;

      final result = await TripService.confirmPickup(
        orderId: widget.request.requestId, // ← TOS: ORDER id
        token: token,
      );

      if (!mounted) return;
      if (!result.success) {
        _showActionSnack(
          result.message ?? 'Could not confirm the pickup.',
          error: true,
        );
        return;
      }

      _showActionSnack(result.message ?? 'Package picked up');
      _notifyTripEvent(
        event: 'PACKAGE_PICKED_UP',
        templateName: 'order_pickup',
        title: 'Your package has been picked up',
        message: 'Your driver has collected your package and is on the way.',
        templateVariables: {
          ..._baseTemplateVars,
          'pickup_address': _pickupTitle,
          'dropoff_address': _dropoffTitle,
          'estimated_arrival':
              _effectiveDuration != null
                  ? '${_effectiveDuration!.round()} min'
                  : 'soon',
        },
        token: token,
      );
      _transitionPhase(_DeliveryPhase.headingToDropoff);
    });
  }

  /// BUTTON 2 — "Complete Delivery" → TOS /orders/{orderId}/deliver
  /// (arrival at the drop-off was already marked automatically by the geofence)
  Future<void> _confirmDelivered() {
    return _submitOrderAction(() async {
      final token = await _requireToken();
      if (token == null) return;

      final result = await TripService.confirmDelivered(
        orderId: widget.request.requestId, // ← TOS: ORDER id
        token: token,
      );

      if (!mounted) return;
      if (!result.success) {
        _showActionSnack(
          result.message ?? 'Could not mark the package delivered.',
          error: true,
        );
        return;
      }

      _showActionSnack(result.message ?? 'Delivery completed');
      _notifyTripEvent(
        event: 'PACKAGE_DELIVERED',
        templateName: 'order_delivered',
        title: 'Your package has been delivered',
        message: 'Thank you for choosing Transitoo.',
        templateVariables: {
          ..._baseTemplateVars,
          'dropoff_address': _dropoffTitle,
        },
        token: token,
      );
      _transitionPhase(_DeliveryPhase.delivered);
    });
  }

  /// Best-effort client notification when the geofence auto-marks arrival
  /// at the drop-off (previously attached to TDS /trip/finish).
  Future<void> _notifyDriverArrivedAtDropoff() async {
    final token = await AuthService.getToken();
    _notifyTripEvent(
      event: 'DRIVER_ARRIVED_AT_DROPOFF',
      templateName: 'order_dropoff',
      title: 'Your driver has arrived at the drop-off point',
      message: 'Please receive your package.',
      templateVariables: {
        ..._baseTemplateVars,
        'dropoff_address': _dropoffTitle,
      },
      token: token,
    );
  }

  String get _driverDisplayName =>
      (_driverName?.trim().isNotEmpty == true)
          ? _driverName!.trim()
          : 'Your Transitoo driver';

  Map<String, String> get _baseTemplateVars => {
    'driver_name': _driverDisplayName,
    'platformName': 'Transitoo',
    'year': DateTime.now().year.toString(),
  };

  void _notifyTripEvent({
    required String event,
    required String templateName,
    required String title,
    required String message,
    required Map<String, String> templateVariables,
    String? token,
  }) {
    TripService.notifyClientEvent(
      orderId: widget.request.requestId,
      driverId: _driverId,
      clientId: _orderDetails?.clientId,
      event: event,
      templateName: templateName,
      title: title,
      message: message,
      templateVariables: templateVariables,
      token: token,
    );
  }

  void _showActionSnack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                error ? LucideIcons.circle_alert : LucideIcons.circle_check,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: AppTypography.bodySm.copyWith(color: Colors.white),
                ),
              ),
            ],
          ),
          backgroundColor: error ? AppColors.error : AppColors.fleetGreen,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          margin: const EdgeInsets.all(16),
          duration: Duration(seconds: error ? 4 : 3),
        ),
      );
  }

  // ─────────────────────────────────────────────────────────────
  // HELPERS
  // ─────────────────────────────────────────────────────────────

  String? get _arrivalHintText {
    switch (_phase) {
      case _DeliveryPhase.accepted:
      case _DeliveryPhase.headingToPickup:
        final d = _distanceToPickupM;
        if (d == null) {
          return 'Head to the pickup point — arrival is detected automatically';
        }
        if (_canConfirmPickupArrival) {
          return 'You are at the pickup point — confirm once you have the package';
        }
        return 'Get closer to the pickup point • ${_formatDistanceM(d)} away';
      case _DeliveryPhase.atPickup:
        return 'Got the package? Tap "Confirm Package Pickup"';
      case _DeliveryPhase.pickedUp:
      case _DeliveryPhase.headingToDropoff:
        final d = _distanceToDropoffM;
        if (d == null) {
          return 'Head to the drop-off point — arrival is detected automatically';
        }
        if (_canConfirmDropoffArrival) {
          return 'You are at the drop-off point — hand over the package';
        }
        return 'Get closer to the drop-off point • ${_formatDistanceM(d)} away';
      case _DeliveryPhase.atDropoff:
        return 'Hand over the package, then tap "Complete Delivery"';
      case _DeliveryPhase.delivered:
        return null;
    }
  }

  Color get _arrivalHintColor {
    final inRange = switch (_phase) {
      _DeliveryPhase.accepted ||
      _DeliveryPhase.headingToPickup => _canConfirmPickupArrival,
      _DeliveryPhase.pickedUp ||
      _DeliveryPhase.headingToDropoff => _canConfirmDropoffArrival,
      _ => true,
    };
    return inRange ? AppColors.onSurfaceVariant : AppColors.navOrange;
  }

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
      canPop: _phase == _DeliveryPhase.delivered || _isOrderCancelled,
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
                    icon: LucideIcons.chart_bar_stacked,
                    onTap: _showMoreOptions,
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
          child: _mapLabel('Pickup', LucideIcons.package, AppColors.navOrange),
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
          child: _mapLabel('Drop-off', LucideIcons.map_pin, AppColors.error),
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

  Widget _mapLabel(String badge, IconData icon, Color color) => Column(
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

  // ─────────────────────────────────────────────────────────────
  // TOP CARD — delivery id, live status, step indicator
  // ─────────────────────────────────────────────────────────────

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
                  child: const Icon(LucideIcons.chevron_left, size: 20),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Delivery #${_shortRequestId(widget.request.requestId)}',
                      style: AppTypography.labelLg.copyWith(
                        color: AppColors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _statusText,
                      style: AppTypography.headlineSm.copyWith(
                        color: _statusColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap:
                    () => setState(
                      () => _isTopCardExpanded = !_isTopCardExpanded,
                    ),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    _isTopCardExpanded
                        ? LucideIcons.chevron_up
                        : LucideIcons.chevron_down,
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
          if (_isTopCardExpanded) ...[
            const SizedBox(height: 14),
            _buildStepsIndicator(),
          ],
        ],
      ),
    );
  }

  Widget _buildStepsIndicator() {
    final active = _activeStepIndex;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < _steps.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 3,
                margin: const EdgeInsets.only(top: 17, left: 4, right: 4),
                decoration: BoxDecoration(
                  color:
                      i < active
                          ? AppColors.fleetGreen
                          : AppColors.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          SizedBox(
            width: 56,
            child: _buildStepItem(_steps[i], i < active, i == active),
          ),
        ],
      ],
    );
  }

  Widget _buildStepItem(_StepDef step, bool done, bool current) {
    final color =
        done
            ? AppColors.fleetGreen
            : current
            ? AppColors.primary
            : AppColors.outline;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: done || current ? color : Colors.transparent,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2),
          ),
          child: Icon(
            done ? LucideIcons.check : step.icon,
            size: 15,
            color: done || current ? Colors.white : color,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          step.label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.labelSm.copyWith(
            color:
                current ? AppColors.onSurface : AppColors.onSurfaceVariant,
            fontWeight: current ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────
  // BOTTOM SHEET — details + the two TOS action buttons
  // ─────────────────────────────────────────────────────────────

  Widget _buildDraggableBottomSheet() {
    return DraggableScrollableSheet(
      controller: _sheetController,
      initialChildSize: 0.46,
      minChildSize: 0.22,
      maxChildSize: 0.82,
      snap: true,
      snapSizes: const [0.46, 0.82],
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 20,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),


              Text(
                'Delivery Details',
                style: AppTypography.headlineSm.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),

              _buildClientCard(),
              const SizedBox(height: 12),
              _buildAddressRows(),
              const SizedBox(height: 12),
              _buildDeliveryStats(),
              const SizedBox(height: 16),

              if (_arrivalHintText != null) ...[
                _buildArrivalHint(),
                const SizedBox(height: 16),
              ],

              _buildActionButtons(),
              const SizedBox(height: 8),
              _buildReportIssueRow(),
            ],
          ),
        );
      },
    );
  }

  Widget _buildClientCard() {
    final clientName = widget.request.clientName;
    final clientPhone = widget.request.clientPhone;
    final hasPhone =
        clientPhone.trim().isNotEmpty && clientPhone.trim() != 'N/A';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              _clientInitials,
              style: AppTypography.labelLg.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Client',
                  style: AppTypography.labelMd.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  clientName,
                  style: AppTypography.bodyMd.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (hasPhone) ...[
                  const SizedBox(height: 2),
                  Text(
                    clientPhone,
                    style: AppTypography.bodySm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (hasPhone)
            GestureDetector(
              onTap: _callClient,
              child: Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: AppColors.fleetGreen,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.fleetGreen.withValues(alpha: 0.30),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: const Icon(
                  LucideIcons.phone,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAddressRows() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(LucideIcons.package, size: 16, color: AppColors.navOrange),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pickup — $_pickupTitle',
                      style: AppTypography.bodySm.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (_pickupSubtitle.isNotEmpty)
                      Text(
                        _pickupSubtitle,
                        style: AppTypography.bodySm.copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 20, color: AppColors.outlineVariant),
          Row(
            children: [
              const Icon(LucideIcons.flag, size: 16, color: AppColors.error),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Drop-off — $_dropoffTitle',
                      style: AppTypography.bodySm.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (_dropoffSubtitle.isNotEmpty)
                      Text(
                        _dropoffSubtitle,
                        style: AppTypography.bodySm.copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDeliveryStats() {
    final minutes = _effectiveDuration?.round();
    return Row(
      children: [
        Expanded(
          child: _statTile(
            LucideIcons.banknote,
            'Earnings',
            _formatPrice(widget.request.clientPrice),
            AppColors.fleetGreen,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statTile(
            LucideIcons.clock,
            'ETA',
            minutes != null ? '$minutes min' : '--',
            AppColors.primary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statTile(
            LucideIcons.map,
            'Distance',
            _effectiveDistance != null
                ? '${_effectiveDistance!.toStringAsFixed(1)} km'
                : '--',
            AppColors.navOrange,
          ),
        ),
      ],
    );
  }

  Widget _statTile(IconData icon, String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(height: 6),
          Text(
            label.toUpperCase(),
            style: AppTypography.labelSm.copyWith(
              color: AppColors.onSurfaceVariant,
              letterSpacing: 0.06,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: AppTypography.labelLg.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArrivalHint() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.navOrange.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.navOrange.withValues(alpha: 0.30),
        ),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.info, size: 16, color: _arrivalHintColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _arrivalHintText!,
              style: AppTypography.bodySm.copyWith(
                color: _arrivalHintColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // ACTION BUTTONS — exactly two backend actions remain:
  //   1. [Confirm Package Pickup] → TOS PATCH /api/orders/{id}/pickup
  //   2. [Complete Delivery]      → TOS PATCH /api/orders/{id}/deliver
  // Arrival itself is automatic (geofence) — no button, no TDS call.
  // The old Chat button is replaced by [Call Client].
  // ═══════════════════════════════════════════════════════════
  Widget _buildActionButtons() {
    if (_isOrderCancelled) {
      return _primaryButton(
        label: 'Delivery cancelled',
        enabled: false,
        onPressed: null,
      );
    }

    switch (_phase) {
      case _DeliveryPhase.accepted:
      case _DeliveryPhase.headingToPickup:
      case _DeliveryPhase.atPickup:
        return Row(
          children: [
            _callClientButton(),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: _primaryButton(
                label: 'Confirm Package Pickup',
                loading: _isSubmittingAction,
                enabled:
                    !_isSubmittingAction &&
                    (_phase == _DeliveryPhase.atPickup ||
                        _canConfirmPickupArrival),
                onPressed: _confirmPickup, // ← TOS /orders/{id}/pickup
              ),
            ),
          ],
        );

      case _DeliveryPhase.pickedUp:
      case _DeliveryPhase.headingToDropoff:
      case _DeliveryPhase.atDropoff:
        return Row(
          children: [
            _callClientButton(),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: _primaryButton(
                label: 'Complete Delivery',
                loading: _isSubmittingAction,
                enabled:
                    !_isSubmittingAction &&
                    (_phase == _DeliveryPhase.atDropoff ||
                        _canConfirmDropoffArrival),
                onPressed: _confirmDelivered, // ← TOS /orders/{id}/deliver
              ),
            ),
          ],
        );

      case _DeliveryPhase.delivered:
        return _primaryButton(
          label: 'Back to Home',
          enabled: true,
          onPressed: () => Navigator.of(context).maybePop(),
        );
    }
  }

  /// Call Client — replaces the old Chat button. Opens the phone dialer
  /// with the client's number pre-typed (see _callClient + manifest).
  Widget _callClientButton() {
    final phone = widget.request.clientPhone.trim();
    final hasPhone = phone.isNotEmpty && phone != 'N/A';

    return Expanded(
      flex: 1,
      child: GestureDetector(
        onTap: hasPhone ? _callClient : null,
        child: Container(
          height: 54,
          decoration: BoxDecoration(
            color:
                hasPhone
                    ? AppColors.primary.withValues(alpha: 0.08)
                    : AppColors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color:
                  hasPhone
                      ? AppColors.primary.withValues(alpha: 0.40)
                      : AppColors.outlineVariant,
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                LucideIcons.phone,
                size: 18,
                color: hasPhone ? AppColors.primary : AppColors.outline,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Call Client',
                    style: AppTypography.labelLg.copyWith(
                      color:
                          hasPhone ? AppColors.primary : AppColors.outline,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _primaryButton({
    required String label,
    required bool enabled,
    required VoidCallback? onPressed,
    bool loading = false,
  }) {
    return SizedBox(
      height: 54,
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.fleetGreen,
          disabledBackgroundColor: AppColors.outlineVariant,
          foregroundColor: Colors.white,
          disabledForegroundColor: AppColors.onSurfaceVariant,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child:
            loading
                ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
                : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: AppTypography.labelLg.copyWith(
                      color:
                          enabled ? Colors.white : AppColors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
      ),
    );
  }

  Widget _buildReportIssueRow() {
    if (_phase == _DeliveryPhase.delivered || _isOrderCancelled) {
      return const SizedBox.shrink();
    }
    return Center(
      child: TextButton.icon(
        onPressed: _reportIssue,
        icon: const Icon(
          LucideIcons.triangle_alert,
          size: 14,
          color: AppColors.error,
        ),
        label: Text(
          'Report an issue with this delivery',
          style: AppTypography.bodySm.copyWith(color: AppColors.error),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
// CANCEL DELIVERY SHEET — TOS PATCH /api/orders/{orderId}/cancel
// ═══════════════════════════════════════════════════════════
class _CancelDeliverySheet extends StatefulWidget {
  final String orderId;
  final void Function(DriverCancellationReason) onCancelled;

  const _CancelDeliverySheet({
    required this.orderId,
    required this.onCancelled,
  });

  @override
  State<_CancelDeliverySheet> createState() => _CancelDeliverySheetState();
}

class _CancelDeliverySheetState extends State<_CancelDeliverySheet> {
  List<DriverCancellationReason> _reasons = [];
  DriverCancellationReason? _selected;
  final TextEditingController _commentController = TextEditingController();
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadReasons();
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _loadReasons() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final token = await AuthService.getToken();
      if (token == null || token.isEmpty) {
        throw Exception('Authentication required');
      }
      final reasons = await TripService.getCancellationReasons(token: token);
      if (!mounted) return;
      setState(() {
        _reasons = reasons;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = '$e';
        _isLoading = false;
      });
    }
  }

  Future<void> _submit() async {
    if (_selected == null || _isSubmitting) return;
    setState(() => _isSubmitting = true);

    final token = await AuthService.getToken();
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Authentication required. Please sign in again.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final comment =
        _commentController.text.trim().isEmpty
            ? _selected!.label
            : _commentController.text.trim();

    final result = await TripService.cancelOrder(
      orderId: widget.orderId, // ← TOS: ORDER id, never the driver id
      reasonId: _selected!.id,
      comment: comment,
      token: token,
    );

    if (!mounted) return;

    if (result.success) {
      final reason = _selected!;
      Navigator.of(context).pop();
      widget.onCancelled(reason);
    } else {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message ?? 'Could not cancel the delivery.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        top: 24,
        left: 24,
        right: 24,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Cancel Delivery',
              style: AppTypography.headlineSm.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Select a reason for cancelling this delivery',
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),

            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_loadError != null) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Could not load cancellation reasons.',
                  style: AppTypography.bodySm.copyWith(color: AppColors.error),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton(
                  onPressed: _loadReasons,
                  child: const Text('Retry'),
                ),
              ),
            ] else if (_reasons.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'No cancellation reasons available. Please contact support.',
                  style: AppTypography.bodySm.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              )
            else ...[
              ..._reasons.map((r) => _buildReasonTile(r)),
              const SizedBox(height: 8),
              TextField(
                controller: _commentController,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Additional comment (optional)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed:
                      (_selected != null && !_isSubmitting) ? _submit : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.error,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: AppColors.outline,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child:
                      _isSubmitting
                          ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                          : Text(
                            'Confirm Cancellation',
                            style: AppTypography.labelLg.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                ),
              ),
            ],

            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(
                onPressed: _isSubmitting ? null : () => Navigator.pop(context),
                child: const Text('Back'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReasonTile(DriverCancellationReason reason) {
    final selected = _selected?.id == reason.id;
    return GestureDetector(
      onTap: () => setState(() => _selected = reason),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color:
              selected
                  ? AppColors.error.withValues(alpha: 0.08)
                  : AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.error : AppColors.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                reason.label,
                style: AppTypography.bodyMd.copyWith(
                  fontWeight:
                      selected ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? AppColors.error : AppColors.outline,
                  width: 2,
                ),
                color: selected ? AppColors.error : Colors.transparent,
              ),
              child:
                  selected
                      ? const Icon(
                        LucideIcons.check,
                        size: 13,
                        color: Colors.white,
                      )
                      : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
// Step definition (unchanged)
// ═══════════════════════════════════════════════════════════
class _StepDef {
  final IconData icon;
  final String label;
  const _StepDef({required this.icon, required this.label});
}