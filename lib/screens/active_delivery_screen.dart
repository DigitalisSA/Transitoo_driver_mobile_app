// lib/screens/active_delivery_screen.dart
//
// ★ MAP UX OVERHAUL (Google-Maps-grade, still 100% OpenStreetMap):
//   • Teardrop pins with pixel-exact tip anchoring, white casing,
//     ground shadow, halo labels, drop-in entrance, arrived badge.
//   • Driver puck: heading arrow + direction cone + REAL-meter
//     accuracy halo (scales with camera zoom) + idle pulse.
//   • 150 m arrival-zone CircleMarker (turns green inside) — the
//     driver SEES the geofence that unlocks Confirm/Complete.
//   • Route: shadow → white casing → green core (Citymapper style).
//   • Smooth animated camera (fit / follow-cam / recenter) driven by
//     one AnimationController; user gestures cancel it instantly.
//   • Layers button now WORKS: OSM Standard ↔ Humanitarian + zone
//     toggle, persisted. Delivery Info sheet shows real order data.
//   • Visible, tappable OSM attribution (tile policy).
//
// All previous behavior preserved: in-place driving mode, voice
// guidance, GPS geofence auto-arrival, client-cancellation watchdog,
// TNOT notifications, cancel sheet, localization.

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
import 'package:shared_preferences/shared_preferences.dart';
import 'package:driver_app/core/services/trip_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:driver_app/core/services/driving_mode_service.dart';
import 'package:driver_app/core/services/request_address_resolver.dart';
import 'package:driver_app/core/l10n/app_localizations.dart';
import 'package:driver_app/core/services/notification_service.dart';
import 'package:driver_app/core/widgets/map/osm_map_styles.dart';
import 'package:driver_app/core/widgets/map/pro_map_markers.dart';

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

class _ActiveDeliveryScreenState extends State<ActiveDeliveryScreen>
    with TickerProviderStateMixin {
  late _DeliveryPhase _phase;

  final MapController _mapController = MapController();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  StreamSubscription<Position>? _positionStream;
  LatLng? _currentPosition;
  OrderDetails? _orderDetails;
  bool _isLoadingOrder = true;

  String? _resolvedPickupAddress;
  String? _resolvedDropoffAddress;
  bool _isResolvingAddresses = false;

  bool _isTopCardExpanded = true;
  bool _mapReady = false;
  bool _hasFittedMapOnce = false;

  List<LatLng> _fetchedRoutePoints = [];
  bool _isFetchingRoute = false;
  LatLng? _routeOrigin;
  LatLng? _routeDestination;
  RouteResult? _lastRouteResult;

  // ── DRIVING MODE ──
  bool _isDrivingMode = false;
  bool _voiceMuted = false;
  bool _followDriver = true;
  bool _voiceStarting = false;
  double _headingDeg = 0;
  bool _headingValid = false;
  RouteStep? _drivingManeuver;
  double? _drivingDistToManeuverM;
  double? _drivingRemainingM;
  int? _drivingEtaMin;
  DateTime? _lastArrivalAnnouncedAt;

  String? _driverId;
  String? _driverName;

  bool _isSubmittingAction = false;
  bool _isOrderCancelled = false;

  Timer? _orderStatusPollTimer;
  StreamSubscription<String>? _cancelledSub;
  bool _cancelModalShowing = false;

  double _gpsAccuracyM = 25;
  double? _distanceToPickupM;
  double? _distanceToDropoffM;

  // ── MAP CHROME STATE ──
  OsmMapStyle _mapStyle = OsmMapStyle.standard;
  bool _showArrivalZone = true;
  double _cameraZoom = 14;

  // ── ANIMATED CAMERA (single controller, retargetable) ──
  AnimationController? _camCtrl;
  LatLng? _camFrom;
  double _camFromZoom = 14;
  LatLng? _camTo;
  double _camToZoom = 14;
  Curve _camCurve = Curves.easeOutCubic;

  static const double _kArrivalRadiusM = 150;
  static const Duration _kStatusPollInterval = Duration(seconds: 20);
  static final LatLng _kDefaultCenter = LatLng(3.8480, 11.5021);

  static const List<_StepDef> _steps = [
    _StepDef(icon: LucideIcons.check),
    _StepDef(icon: LucideIcons.truck),
    _StepDef(icon: LucideIcons.package),
    _StepDef(icon: LucideIcons.truck),
    _StepDef(icon: LucideIcons.flag),
  ];

  List<String> _stepLabels(AppLocalizations l10n) => [
    l10n.stepAccepted,
    l10n.stepToPickup,
    l10n.stepPickedUp,
    l10n.stepToDropoff,
    l10n.stepDelivered,
  ];

  @override
  void initState() {
    super.initState();
    print(
      '[ActiveDeliveryScreen] initState => '
      'requestId=${widget.request.requestId}',
    );
    _phase = _DeliveryPhase.headingToPickup;
    _loadMapPrefs();
    _initLocation();
    _fetchOrderDetails();
    _loadDriverId();
    _resolveAddresses();
    _startClientCancellationWatchdog();
  }

  Future<void> _loadMapPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _mapStyle = OsmMapStyleX.fromPref(prefs.getString('map_style'));
      _showArrivalZone = prefs.getBool('map_show_arrival_zone') ?? true;
    });
  }

  @override
  void dispose() {
    _orderStatusPollTimer?.cancel();
    _cancelledSub?.cancel();
    _positionStream?.cancel();
    _sheetController.dispose();
    _camCtrl?.dispose();
    DrivingModeService.instance.onStepChanged = null;
    DrivingModeService.instance.onArrival = null;
    DrivingModeService.instance.stop();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────
  // ANIMATED CAMERA — Google-like glides. One controller, always
  // retargets from the CURRENT camera; user gestures cancel it.
  // ─────────────────────────────────────────────────────────────
  double _lerp(double a, double b, double t) => a + (b - a) * t;

  void _animateCamera(
    LatLng center,
    double zoom, {
    Duration duration = const Duration(milliseconds: 600),
    Curve curve = Curves.easeOutCubic,
  }) {
    if (!_mapReady || !mounted) return;
    if (!_isValidLatLng(center) || !zoom.isFinite) return;
    _camCtrl ??= AnimationController(vsync: this, duration: duration)
      ..addListener(_tickCamera);
    _camCtrl!.stop();
    _camCtrl!.duration = duration;
    final cam = _mapController.camera;
    _camFrom = cam.center;
    _camFromZoom = cam.zoom;
    _camTo = center;
    _camToZoom = zoom;
    _camCurve = curve;
    _camCtrl!.forward(from: 0);
  }

  void _tickCamera() {
    if (!mounted || !_mapReady) return;
    final from = _camFrom;
    final to = _camTo;
    if (from == null || to == null) return;
    final t = _camCurve.transform(_camCtrl!.value);
    final lat = _lerp(from.latitude, to.latitude, t);
    final lng = _lerp(from.longitude, to.longitude, t);
    final zoom = _lerp(_camFromZoom, _camToZoom, t);
    if (!lat.isFinite || !lng.isFinite || !zoom.isFinite) return;
    _mapController.move(LatLng(lat, lng), zoom);
  }

  // ─────────────────────────────────────────────────────────────
  // DRIVING MODE — in-place overlay. Zero new GPS/network work.
  // ─────────────────────────────────────────────────────────────
  bool get _canStartNavigation => switch (_phase) {
    _DeliveryPhase.delivered => false,
    _ => !_isOrderCancelled,
  };

  LatLng? get _navigationDestination => switch (_phase) {
    _DeliveryPhase.accepted ||
    _DeliveryPhase.headingToPickup ||
    _DeliveryPhase.atPickup => _effectivePickup,
    _DeliveryPhase.pickedUp ||
    _DeliveryPhase.headingToDropoff ||
    _DeliveryPhase.atDropoff => _effectiveDropoff,
    _ => null,
  };

  bool get _navigatingToPickup => switch (_phase) {
    _DeliveryPhase.accepted ||
    _DeliveryPhase.headingToPickup ||
    _DeliveryPhase.atPickup => true,
    _ => false,
  };

  Future<void> _enterDrivingMode() async {
    final l10n = AppLocalizations.of(context);
    print(
      '[ActiveDeliveryScreen] Navigate tapped | phase=$_phase | '
      'hasPos=${_currentPosition != null} | '
      'hasRoute=${_lastRouteResult != null} | '
      'cancelled=$_isOrderCancelled',
    );
    if (_isDrivingMode) return;
    if (!_canStartNavigation) {
      _showActionSnack(
        _isOrderCancelled
            ? l10n.deliveryWasCancelled
            : l10n.navigationUnavailable,
        error: true,
      );
      return;
    }

    final dest = _navigationDestination;
    if (dest == null) {
      _showActionSnack(l10n.destinationNotAvailable, error: true);
      return;
    }

    final lang = Localizations.localeOf(context).languageCode;
    HapticFeedback.selectionClick();

    final cached = _lastRouteResult;
    final reusable =
        cached != null &&
        cached.steps.isNotEmpty &&
        _routeDestination != null &&
        _latLngEquals(_routeDestination!, dest);

    setState(() {
      _isDrivingMode = true;
      _followDriver = true;
      _drivingManeuver = reusable ? cached.steps.first : null;
      _drivingDistToManeuverM = null;
      _drivingRemainingM = null;
      _drivingEtaMin = null;
    });

    // Follow-cam glides in — uses the position we ALREADY have.
    if (_mapReady && _isValidLatLng(_currentPosition)) {
      _animateCamera(
        _currentPosition!,
        17.5,
        duration: const Duration(milliseconds: 650),
      );
    }

    if (reusable) {
      await _startVoiceGuidance(lang);
    } else if (_isValidLatLng(_currentPosition)) {
      _routeOrigin = null;
      _fetchRoute();
    }
    _refreshDrivingStats();
  }

  Future<void> _startVoiceGuidance(String lang) async {
    final route = _lastRouteResult;
    if (!_isDrivingMode || route == null || route.steps.isEmpty) return;
    if (_voiceStarting || DrivingModeService.instance.isActive) return;
    _voiceStarting = true;
    final svc = DrivingModeService.instance;
    svc.muted = _voiceMuted;
    svc.onStepChanged = _onVoiceStepChanged;
    svc.onArrival = _onVoiceArrival;
    try {
      await svc.start(steps: route.steps, languageCode: lang);
    } finally {
      _voiceStarting = false;
    }
    if (!mounted || !_isDrivingMode) {
      svc.stop();
      return;
    }
    setState(() => _drivingManeuver = svc.currentStep);
    _refreshDrivingStats();
  }

  void _exitDrivingMode() {
    if (!_isDrivingMode) return;
    final svc = DrivingModeService.instance;
    svc.onStepChanged = null;
    svc.onArrival = null;
    svc.stop();
    if (!mounted) return;
    setState(() {
      _isDrivingMode = false;
      _drivingManeuver = null;
      _drivingDistToManeuverM = null;
      _drivingRemainingM = null;
      _drivingEtaMin = null;
      _followDriver = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitMapToDelivery(force: true);
    });
  }

  void _toggleVoiceMute() {
    setState(() => _voiceMuted = !_voiceMuted);
    DrivingModeService.instance.muted = _voiceMuted;
    if (_voiceMuted) DrivingModeService.instance.stopSpeaking();
  }

  void _onVoiceStepChanged() {
    if (!mounted || !_isDrivingMode) return;
    setState(() => _drivingManeuver = DrivingModeService.instance.currentStep);
    _refreshDrivingStats();
  }

  void _onVoiceArrival() {
    if (!mounted) return;
    if (_isDrivingMode) _exitDrivingMode();
    _announceArrival();
  }

  void _announceArrival() {
    if (!mounted) return;
    final now = DateTime.now();
    if (_lastArrivalAnnouncedAt != null &&
        now.difference(_lastArrivalAnnouncedAt!) < const Duration(seconds: 8)) {
      return;
    }
    _lastArrivalAnnouncedAt = now;
    DrivingModeService.instance.speakImmediate(
      AppLocalizations.of(context).youHaveArrived,
    );
  }

  void _refreshDrivingStats() {
    if (!_isDrivingMode || !mounted) return;
    final cur = _safeLatLng(_currentPosition);
    final dest = _navigationDestination;
    if (cur == null || dest == null) return;

    final remaining = const Distance().as(LengthUnit.Meter, cur, dest);
    final maneuver =
        DrivingModeService.instance.currentStep ?? _drivingManeuver;
    final toManeuver =
        maneuver == null
            ? null
            : const Distance().as(LengthUnit.Meter, cur, maneuver.location);

    final route = _lastRouteResult;
    int eta;
    if (route != null && route.distanceKm > 0.05) {
      final fraction = (remaining / (route.distanceKm * 1000)).clamp(0.0, 1.0);
      eta = (route.durationMinutes * fraction).ceil();
    } else {
      eta = (remaining / 1000 / 30 * 60).ceil();
    }
    if (eta < 1) eta = 1;

    final changed =
        maneuver != _drivingManeuver ||
        _drivingRemainingM == null ||
        _drivingEtaMin != eta ||
        (remaining - _drivingRemainingM!).abs() > 15 ||
        (toManeuver == null) != (_drivingDistToManeuverM == null) ||
        (toManeuver != null &&
            _drivingDistToManeuverM != null &&
            (toManeuver - _drivingDistToManeuverM!).abs() > 10);
    if (!changed) return;

    setState(() {
      _drivingManeuver = maneuver;
      _drivingRemainingM = remaining;
      _drivingDistToManeuverM = toManeuver;
      _drivingEtaMin = eta;
    });
  }

  // ═══════════════════════════════════════════════════════════
  // CLIENT-CANCELLATION WATCHDOG
  // ═══════════════════════════════════════════════════════════
  void _startClientCancellationWatchdog() {
    _orderStatusPollTimer = Timer.periodic(_kStatusPollInterval, (_) {
      _checkOrderStatusOnce(reason: 'poll');
    });
    _cancelledSub = NotificationService.instance.requestCancelledStream.listen((
      cancelledRequestId,
    ) {
      if (cancelledRequestId.trim() != widget.request.requestId.trim()) {
        return;
      }
      print(
        '[ActiveDeliveryScreen] socket: client cancelled '
        '$cancelledRequestId',
      );
      _onClientCancelled(source: 'socket');
    });
  }

  Future<void> _checkOrderStatusOnce({required String reason}) async {
    if (!mounted || _isOrderCancelled) return;
    if (_phase == _DeliveryPhase.delivered) return;
    try {
      final token = await AuthService.getToken();
      if (token == null || token.isEmpty) return;
      final result = await OrderService.getOrderDetails(
        orderId: widget.request.requestId,
        token: token,
      );
      if (!mounted || _isOrderCancelled) return;
      if (result['success'] != true || result['data'] == null) return;
      final status = result['data']['status']?.toString();
      print('[ActiveDeliveryScreen] status check ($reason) => $status');
      if (status == 'CANCELLED') {
        _onClientCancelled(source: 'poll');
      }
    } catch (e) {
      print('[ActiveDeliveryScreen] status check error => $e');
    }
  }

  Future<void> _onClientCancelled({required String source}) async {
    if (_isOrderCancelled) return;
    print('[ActiveDeliveryScreen] CLIENT CANCELLED the order ($source)');
    _orderStatusPollTimer?.cancel();
    _cancelledSub?.cancel();
    HapticFeedback.heavyImpact();
    if (_isDrivingMode) _exitDrivingMode();
    if (!mounted) return;
    setState(() => _isOrderCancelled = true);
    await _showClientCancelledModal();
  }

  Future<void> _showClientCancelledModal() async {
    if (_cancelModalShowing) return;
    _cancelModalShowing = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => const _ClientCancelledModal(),
    );
    _cancelModalShowing = false;
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  double _sanitizeAccuracy(double? accuracy) {
    if (accuracy == null || !accuracy.isFinite || accuracy < 0) return 25;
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

  bool _isInsideArrivalZone(double? distanceM) {
    if (distanceM == null) return true;
    return distanceM <= _kArrivalRadiusM + _gpsAccuracyM;
  }

  bool _hasRealArrival(double? distanceM) {
    if (distanceM == null) return false;
    return distanceM <= _kArrivalRadiusM + _gpsAccuracyM;
  }

  bool get _canConfirmPickupArrival => _isInsideArrivalZone(_distanceToPickupM);
  bool get _canConfirmDropoffArrival =>
      _isInsideArrivalZone(_distanceToDropoffM);

  String _formatDistanceM(double m) =>
      m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';

  // ═══════════════════════════════════════════════════════════
  // AUTO ARRIVAL — GPS geofence, NO backend call.
  // ═══════════════════════════════════════════════════════════
  void _checkAutoArrival() {
    if (!mounted || _isOrderCancelled) return;
    final l10n = AppLocalizations.of(context);
    switch (_phase) {
      case _DeliveryPhase.accepted:
      case _DeliveryPhase.headingToPickup:
        if (_hasRealArrival(_distanceToPickupM)) {
          print(
            '[ActiveDeliveryScreen] AUTO arrival at PICKUP zone '
            '(${_formatDistanceM(_distanceToPickupM ?? 0)} from target)',
          );
          HapticFeedback.mediumImpact();
          if (_isDrivingMode) {
            _exitDrivingMode();
            _announceArrival();
          }
          _transitionPhase(_DeliveryPhase.atPickup);
          _showActionSnack(l10n.arrivedAtPickupSnack);
        }
        break;
      case _DeliveryPhase.pickedUp:
      case _DeliveryPhase.headingToDropoff:
        if (_hasRealArrival(_distanceToDropoffM)) {
          print(
            '[ActiveDeliveryScreen] AUTO arrival at DROP-OFF zone '
            '(${_formatDistanceM(_distanceToDropoffM ?? 0)} from target)',
          );
          HapticFeedback.mediumImpact();
          if (_isDrivingMode) {
            _exitDrivingMode();
            _announceArrival();
          }
          _transitionPhase(_DeliveryPhase.atDropoff);
          _showActionSnack(l10n.arrivedAtDropoffSnack);
          _notifyDriverArrivedAtDropoff();
        }
        break;
      default:
        break;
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

  Future<void> _loadDriverId() async {
    final token = await AuthService.getToken();
    final id =
        (token != null && token.isNotEmpty)
            ? TripService.extractDriverIdFromToken(token)
            : null;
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
      if (position != null) {
        final latLng = _safeLatLng(LocationService.toLatLng(position));
        if (latLng != null) {
          setState(() {
            _currentPosition = latLng;
            _gpsAccuracyM = _sanitizeAccuracy(position.accuracy);
            _headingValid = position.heading.isFinite && position.heading >= 0;
            if (_headingValid) _headingDeg = position.heading;
            _updateArrivalDistances();
          });
          _checkAutoArrival();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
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
          _headingValid = pos.heading.isFinite && pos.heading >= 0;
          if (_headingValid) _headingDeg = pos.heading;
          _updateArrivalDistances();
        });

        _checkAutoArrival();

        if (_isDrivingMode) {
          DrivingModeService.instance.updatePosition(latLng);
          _refreshDrivingStats();
          if (_followDriver && _mapReady) {
            final zoom = _mapController.camera.zoom;
            // Smooth Google-like follow: retarget a linear glide on
            // every GPS tick instead of teleporting the camera.
            _animateCamera(
              latLng,
              zoom < 15 ? 17 : zoom,
              duration: const Duration(milliseconds: 850),
              curve: Curves.linear,
            );
          }
        }

        if (oldPos == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _fitMapToDelivery(force: true);
            _fetchRoute();
          });
        } else {
          final distance = const Distance().as(
            LengthUnit.Meter,
            oldPos,
            latLng,
          );
          if (distance > 50 && !_isDrivingMode) {
            print(
              '[ActiveDeliveryScreen] moved ${distance.toStringAsFixed(0)} m, refetch',
            );
            _routeOrigin = null;
            _fetchRoute();
          }
        }

        if (!_isDrivingMode) _fitMapToDelivery();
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
        if (details.status == 'CANCELLED') {
          setState(() => _isLoadingOrder = false);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _onClientCancelled(source: 'initial-fetch');
          });
          return;
        }
        setState(() {
          _orderDetails = details;
          _isLoadingOrder = false;
          final apiPhase = _phaseFromApiStatus(details.status);
          if (apiPhase != null) _phase = apiPhase;
        });
        _updateArrivalDistances();
        _checkAutoArrival();
        _resolveAddresses();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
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

  // ═══════════════════════════════════════════════════════════
  // REAL ADDRESS RESOLUTION
  // ═══════════════════════════════════════════════════════════
  Future<void> _resolveAddresses() async {
    if (!mounted) return;
    final lang = Localizations.localeOf(context).languageCode;
    setState(() => _isResolvingAddresses = true);
    final resolved = await RequestAddressResolver.resolveForRequest(
      widget.request,
      pickupPointOverride: _effectivePickup,
      dropoffPointOverride: _effectiveDropoff,
      pickupNameOverride: _orderDetails?.pickupAddress,
      dropoffNameOverride: _orderDetails?.dropoffAddress,
      languageCode: lang,
    );
    if (!mounted) return;
    setState(() {
      _resolvedPickupAddress = resolved.pickup;
      _resolvedDropoffAddress = resolved.dropoff;
      _isResolvingAddresses = false;
    });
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
      case 'IN_PROGRESS':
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
      _resolvedPickupAddress ?? AppLocalizations.of(context).pickup;

  String get _dropoffTitle =>
      _resolvedDropoffAddress ?? AppLocalizations.of(context).delivery;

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
        return 1;
      case _DeliveryPhase.atPickup:
        return 2;
      case _DeliveryPhase.pickedUp:
        return 3;
      case _DeliveryPhase.headingToDropoff:
        return 3;
      case _DeliveryPhase.atDropoff:
        return 4;
      case _DeliveryPhase.delivered:
        return _steps.length;
    }
  }

  String get _statusText {
    final l10n = AppLocalizations.of(context);
    if (_isOrderCancelled) return l10n.statusCancelledByClient;
    switch (_phase) {
      case _DeliveryPhase.accepted:
        return l10n.statusAccepted;
      case _DeliveryPhase.headingToPickup:
        return l10n.statusHeadingToPickup;
      case _DeliveryPhase.atPickup:
        return l10n.statusAtPickup;
      case _DeliveryPhase.pickedUp:
        return l10n.statusPickedUp;
      case _DeliveryPhase.headingToDropoff:
        return l10n.statusHeadingToDropoff;
      case _DeliveryPhase.atDropoff:
        return l10n.statusAtDropoff;
      case _DeliveryPhase.delivered:
        return l10n.statusDelivered;
    }
  }

  Color get _statusColor {
    if (_isOrderCancelled) return AppColors.error;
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
  // MAP FIT — animated, crash-safe, driving-mode aware.
  // ─────────────────────────────────────────────────────────────
  void _fitMapToDelivery({bool force = false}) {
    if (!_mapReady) return;
    if (_isDrivingMode) return; // follow-cam owns the camera
    if (!force && _hasFittedMapOnce) return;

    final points = _uniquePoints([
      if (_isValidLatLng(_effectivePickup)) _effectivePickup!,
      if (_isValidLatLng(_effectiveDropoff)) _effectiveDropoff!,
      if (_isValidLatLng(_currentPosition)) _currentPosition!,
    ]);

    try {
      if (points.isEmpty) {
        _animateCamera(_kDefaultCenter, 14);
        _hasFittedMapOnce = true;
        return;
      }
      if (points.length == 1) {
        _animateCamera(points.first, 15.5);
        _hasFittedMapOnce = true;
        return;
      }

      final d = const Distance().as(
        LengthUnit.Meter,
        points.first,
        points.last,
      );
      if (d < 50) {
        _animateCamera(points.first, 15.5);
        _hasFittedMapOnce = true;
        return;
      }

      final bounds = LatLngBounds.fromPoints(points);
      final camera = _mapController.camera;
      final screenH =
          camera.size.height == 0
              ? MediaQuery.sizeOf(context).height
              : camera.size.height;
      final screenW =
          camera.size.width == 0
              ? MediaQuery.sizeOf(context).width
              : camera.size.width;

      if (screenH == 0 || screenW == 0) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _fitMapToDelivery(force: force),
        );
        return;
      }

      double padTop = 170.0;
      double padBottom = 300.0;
      double padLeft = 36.0;
      double padRight = 36.0;
      if (padTop + padBottom > screenH * 0.8) {
        padTop = screenH * 0.15;
        padBottom = screenH * 0.15;
      }
      if (padLeft + padRight > screenW * 0.8) {
        padLeft = screenW * 0.1;
        padRight = screenW * 0.1;
      }

      final fit = CameraFit.bounds(
        bounds: bounds,
        padding: EdgeInsets.fromLTRB(padLeft, padTop, padRight, padBottom),
        minZoom: 5,
        maxZoom: 16,
      );
      final target = fit.fit(camera);

      if (_isValidLatLng(target.center) && target.zoom.isFinite) {
        _animateCamera(
          target.center,
          target.zoom,
          duration: const Duration(milliseconds: 650),
        );
      } else {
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
          '${_fetchedRoutePoints.length} pts, ${result.steps.length} steps',
        );
      } else {
        _fetchedRoutePoints = [];
        _lastRouteResult = null;
      }
    });

    if (_isDrivingMode &&
        result != null &&
        result.steps.isNotEmpty &&
        !DrivingModeService.instance.isActive) {
      _startVoiceGuidance(Localizations.localeOf(context).languageCode);
    }
    if (_isDrivingMode) _refreshDrivingStats();
  }

  // ─────────────────────────────────────────────────────────────
  // CALL CLIENT
  // ─────────────────────────────────────────────────────────────
  Future<void> _callClient() async {
    final l10n = AppLocalizations.of(context);
    final rawPhone = widget.request.clientPhone.trim();
    if (rawPhone.isEmpty || rawPhone == 'N/A') {
      _showActionSnack(l10n.noClientPhone, error: true);
      return;
    }
    final cleanPhone = rawPhone.replaceAll(RegExp(r'[^+0-9]'), '');
    final uri = Uri(scheme: 'tel', path: cleanPhone);
    print('[ActiveDeliveryScreen] _callClient → $uri');
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _showActionSnack(
          AppLocalizations.of(context).couldNotOpenDialer,
          error: true,
        );
      }
    } catch (e) {
      print('[ActiveDeliveryScreen] _callClient error => $e');
      if (mounted) {
        _showActionSnack(
          AppLocalizations.of(context).couldNotOpenDialer,
          error: true,
        );
      }
    }
  }

  String get _clientInitials {
    final raw = widget.request.clientName.trim();
    if (raw.isEmpty || raw == 'Unknown') return '?';
    final parts = raw.split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    return parts
        .take(2)
        .map((p) => p.isNotEmpty ? p[0].toUpperCase() : '')
        .join();
  }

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
    final l10n = AppLocalizations.of(context);
    final token = await AuthService.getToken();
    if (!mounted) return;
    if (_isDrivingMode) _exitDrivingMode();
    setState(() => _isOrderCancelled = true);
    _showActionSnack(l10n.deliveryCancelledSnack);
    _notifyTripEvent(
      event: 'ORDER_CANCELLED_BY_DRIVER',
      templateName: 'order_cancelled',
      title: l10n.notifCancelledTitle,
      message: l10n.notifCancelledMessage(reason.label),
      templateVariables: {..._baseTemplateVars, 'reason': reason.label},
      token: token,
    );
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  void _centerOnUser() {
    if (_isValidLatLng(_currentPosition)) {
      _animateCamera(_currentPosition!, 16);
    } else {
      _fitMapToDelivery(force: true);
    }
  }

  // ── Layers: LIVE style switch + arrival-zone toggle, persisted ──
  void _showMapLayersSheet() {
    MapLayersSheet.show(
      context,
      current: _mapStyle,
      showArrivalZone: _showArrivalZone,
      onStyleChanged: (style) async {
        setState(() => _mapStyle = style);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('map_style', style.prefValue);
      },
      onZoneChanged: (show) async {
        setState(() => _showArrivalZone = show);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('map_show_arrival_zone', show);
      },
    );
  }

  void _showMoreOptions() {
    final l10n = AppLocalizations.of(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder:
          (context) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: const Icon(
                    LucideIcons.triangle_alert,
                    color: AppColors.error,
                  ),
                  title: Text(l10n.reportIssue),
                  onTap: () {
                    Navigator.pop(context);
                    _reportIssue();
                  },
                ),
                ListTile(
                  leading: const Icon(LucideIcons.info),
                  title: Text(l10n.deliveryInfo),
                  onTap: () {
                    Navigator.pop(context);
                    _showDeliveryInfoSheet();
                  },
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
    );
  }

  // ── Delivery info: REAL order data, fully localized ──
  void _showDeliveryInfoSheet() {
    final l10n = AppLocalizations.of(context);
    final minutes = _effectiveDuration?.round();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder:
          (_) => _DeliveryInfoSheet(
            orderId: l10n.deliveryNumber(
              _shortRequestId(widget.request.requestId),
            ),
            status: _statusText,
            statusColor: _statusColor,
            client:
                widget.request.clientName.trim().isEmpty ||
                        widget.request.clientName == 'Unknown'
                    ? l10n.unknownClient
                    : widget.request.clientName,
            phone:
                widget.request.clientPhone.trim().isEmpty ||
                        widget.request.clientPhone == 'N/A'
                    ? l10n.notAvailable
                    : widget.request.clientPhone,
            price: _formatPrice(widget.request.clientPrice),
            distance:
                _effectiveDistance != null
                    ? '${_effectiveDistance!.toStringAsFixed(1)} km'
                    : l10n.notAvailable,
            eta: minutes != null ? '$minutes min' : l10n.notAvailable,
            pickup:
                _resolvedPickupAddress ??
                (_isResolvingAddresses
                    ? l10n.loadingPickup
                    : l10n.nearbyLocation),
            dropoff:
                _resolvedDropoffAddress ??
                (_isResolvingAddresses
                    ? l10n.loadingDropoff
                    : l10n.nearbyLocation),
          ),
    );
  }

  void _transitionPhase(_DeliveryPhase next) {
    if (_isDrivingMode &&
        (next == _DeliveryPhase.delivered ||
            next == _DeliveryPhase.atPickup ||
            next == _DeliveryPhase.atDropoff)) {
      _exitDrivingMode();
    }
    setState(() => _phase = next);
    _routeOrigin = null;
    _routeDestination = null;
    _fetchedRoutePoints = [];
    _lastRouteResult = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fitMapToDelivery(force: true);
      _fetchRoute();
    });
  }

  // ═══════════════════════════════════════════════════════════
  // ORDER ACTIONS
  // ═══════════════════════════════════════════════════════════
  Future<void> _submitOrderAction(Future<void> Function() action) async {
    if (_isSubmittingAction) return;
    if (_isOrderCancelled) return;
    setState(() => _isSubmittingAction = true);
    try {
      await action();
    } catch (e, st) {
      print('[ActiveDeliveryScreen] order action error => $e\n$st');
      if (mounted) {
        _showActionSnack(
          AppLocalizations.of(context).errorGeneric,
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
          AppLocalizations.of(context).authRequired,
          error: true,
        );
      }
      return null;
    }
    return token;
  }

  Future<void> _confirmPickup() {
    return _submitOrderAction(() async {
      final l10n = AppLocalizations.of(context);
      final token = await _requireToken();
      if (token == null) return;

      final result = await TripService.confirmPickup(
        orderId: widget.request.requestId,
        token: token,
      );
      if (!mounted) return;

      if (!result.success) {
        _showActionSnack(
          result.message != null
              ? l10n.backendMessage(result.message)
              : l10n.couldNotConfirmPickup,
          error: true,
        );
        return;
      }

      _showActionSnack(
        result.message != null
            ? l10n.backendMessage(result.message)
            : l10n.statusPickedUp,
      );

      _notifyTripEvent(
        event: 'PACKAGE_PICKED_UP',
        stage: 3, // ★ cargo onboard → client shows "To Drop-off" as current
        templateName: 'order_pickup',
        title: l10n.notifPickupTitle,
        message: l10n.notifPickupMessage,
        templateVariables: {
          ..._baseTemplateVars,
          'pickup_address': _pickupTitle,
          'dropoff_address': _dropoffTitle,
          'estimated_arrival':
              _effectiveDuration != null
                  ? '${_effectiveDuration!.round()} min'
                  : l10n.soonWord,
        },
        token: token,
      );
      _transitionPhase(_DeliveryPhase.headingToDropoff);
    });
  }

  Future<void> _confirmDelivered() {
    return _submitOrderAction(() async {
      final l10n = AppLocalizations.of(context);
      final token = await _requireToken();
      if (token == null) return;

      final result = await TripService.confirmDelivered(
        orderId: widget.request.requestId,
        token: token,
      );
      if (!mounted) return;

      if (!result.success) {
        _showActionSnack(
          result.message != null
              ? l10n.backendMessage(result.message)
              : l10n.couldNotMarkDelivered,
          error: true,
        );
        return;
      }

      _showActionSnack(
        result.message != null
            ? l10n.backendMessage(result.message)
            : l10n.deliveryCompletedSnack,
      );

           _notifyTripEvent(
        event: 'PACKAGE_DELIVERED',
        stage: 4, // ★ delivered
        templateName: 'order_delivered',
        title: l10n.notifDeliveredTitle,
        message: l10n.notifDeliveredMessage,
        templateVariables: {..._baseTemplateVars, 'dropoff_address': _dropoffTitle},
        token: token,
      );

      _transitionPhase(_DeliveryPhase.delivered);
    });
  }

  Future<void> _notifyDriverArrivedAtDropoff() async {
    final l10n = AppLocalizations.of(context);
    final token = await AuthService.getToken();
    _notifyTripEvent(
      event: 'DRIVER_ARRIVED_AT_DROPOFF',
      stage: 3, // ★ at drop-off, handover pending (delivery not yet confirmed)
      templateName: 'order_dropoff',
      title: l10n.notifArrivedTitle,
      message: l10n.notifArrivedMessage,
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
          : AppLocalizations.of(context).driverDefaultName;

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
    int? stage, // ★ NEW — client progress-stage hint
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
      stage: stage, // ★ NEW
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
  // HELPERS — LOCALIZED arrival hints
  // ─────────────────────────────────────────────────────────────
  String? get _arrivalHintText {
    final l10n = AppLocalizations.of(context);
    switch (_phase) {
      case _DeliveryPhase.accepted:
      case _DeliveryPhase.headingToPickup:
        final d = _distanceToPickupM;
        if (d == null) return l10n.arrivalHintHeadPickup;
        if (_canConfirmPickupArrival) return l10n.arrivalHintAtPickupConfirm;
        return l10n.arrivalHintCloserPickup(_formatDistanceM(d));
      case _DeliveryPhase.atPickup:
        return l10n.arrivalHintGotPackage;
      case _DeliveryPhase.pickedUp:
      case _DeliveryPhase.headingToDropoff:
        final d = _distanceToDropoffM;
        if (d == null) return l10n.arrivalHintHeadDropoff;
        if (_canConfirmDropoffArrival) return l10n.arrivalHintAtDropoffHand;
        return l10n.arrivalHintCloserDropoff(_formatDistanceM(d));
      case _DeliveryPhase.atDropoff:
        return l10n.arrivalHintHandOver;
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
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isDrivingMode) _exitDrivingMode();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Stack(
          children: [
            Positioned.fill(child: _buildMap()),
            if (_isDrivingMode) ...[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: _buildDrivingTopBar(),
                  ),
                ),
              ),
              if (!_followDriver)
                Positioned(
                  right: hPad,
                  bottom: size.height * 0.30,
                  child: _mapCircleButton(
                    icon: LucideIcons.crosshair,
                    onTap: () {
                      setState(() => _followDriver = true);
                      if (_mapReady && _isValidLatLng(_currentPosition)) {
                        _animateCamera(_currentPosition!, 17);
                      }
                    },
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: _buildDrivingManeuverCard(),
                  ),
                ),
              ),
            ] else ...[
              Positioned(
                top: size.height * 0.27,
                right: hPad,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _mapCircleButton(
                      icon: LucideIcons.layers,
                      onTap: _showMapLayersSheet,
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
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // MAP — OSM tiles + zone circle + cased route + pro markers
  // ─────────────────────────────────────────────────────────────
  Widget _buildMap() {
    final l10n = AppLocalizations.of(context);
    final pickup = _safeLatLng(_effectivePickup);
    final dropoff = _safeLatLng(_effectiveDropoff);
    final cur = _safeLatLng(_currentPosition);
    final routePoints = _routePoints;

    // Which point is the driver currently heading to?
    final bool pickupIsTarget = switch (_phase) {
      _DeliveryPhase.accepted ||
      _DeliveryPhase.headingToPickup ||
      _DeliveryPhase.atPickup => true,
      _ => false,
    };
    final LatLng? zoneTarget = pickupIsTarget ? pickup : dropoff;
    final bool zoneInside =
        pickupIsTarget
            ? _hasRealArrival(_distanceToPickupM)
            : _hasRealArrival(_distanceToDropoffM);
    final bool showZone =
        _showArrivalZone &&
        !_isOrderCancelled &&
        _phase != _DeliveryPhase.delivered &&
        zoneTarget != null;

    // ── Route: shadow → white casing → saturated core ──
    final List<Polyline> polylines = [];
    if (routePoints.length >= 2) {
      polylines.addAll([
        Polyline(
          points: routePoints,
          color: Colors.black.withValues(alpha: 0.10),
          strokeWidth: _isDrivingMode ? 13 : 12,
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
        Polyline(
          points: routePoints,
          color: Colors.white.withValues(alpha: 0.95),
          strokeWidth: _isDrivingMode ? 10.5 : 9.5,
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
        Polyline(
          points: routePoints,
          color: AppColors.fleetGreen,
          strokeWidth: _isDrivingMode ? 6.5 : 5.5,
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
      ]);
    }

    // ── Markers: pins first, driver puck LAST (always on top) ──
    final List<Marker> markers = [];
    if (pickup != null) {
      markers.add(
        ProPinMarker.build(
          key: const ValueKey('pin_pickup'),
          point: pickup,
          color: AppColors.navOrange,
          icon: LucideIcons.package,
          label: l10n.pickup,
          emphasized: pickupIsTarget,
          arrived:
              pickupIsTarget &&
              (_phase == _DeliveryPhase.atPickup ||
                  _hasRealArrival(_distanceToPickupM)),
        ),
      );
    }
    if (dropoff != null) {
      markers.add(
        ProPinMarker.build(
          key: const ValueKey('pin_dropoff'),
          point: dropoff,
          color: AppColors.error,
          icon: LucideIcons.flag,
          label: l10n.delivery,
          emphasized: !pickupIsTarget && _phase != _DeliveryPhase.delivered,
          arrived:
              !pickupIsTarget &&
              (_phase == _DeliveryPhase.atDropoff ||
                  _phase == _DeliveryPhase.delivered ||
                  _hasRealArrival(_distanceToDropoffM)),
        ),
      );
    }

    // Next-maneuver dot while driving.
    if (_isDrivingMode && _drivingManeuver != null) {
      markers.add(
        Marker(
          key: const ValueKey('maneuver_dot'),
          point: _drivingManeuver!.location,
          width: 34,
          height: 34,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.navOrange,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(
                  color: AppColors.navOrange.withValues(alpha: 0.4),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (cur != null) {
      // REAL-meter accuracy halo: meters → pixels at current zoom.
      final mpp = metersPerPixel(cur.latitude, _cameraZoom);
      final accPx = (_gpsAccuracyM / mpp).clamp(24.0, 80.0).toDouble();
      markers.add(
        DriverLocationMarker.build(
          key: const ValueKey('driver_puck'),
          point: cur,
          navigating: _isDrivingMode,
          headingDeg: _headingValid ? _headingDeg : null,
          accuracyRadiusPx: accPx,
          pulse: !_isDrivingMode,
        ),
      );
    }

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _fallbackCenter,
        initialZoom: 14,
        onPositionChanged: (camera, hasGesture) {
          if (hasGesture) {
            _camCtrl?.stop(); // user owns the camera now
            if (_isDrivingMode && _followDriver) {
              setState(() => _followDriver = false);
            }
          }
          if ((camera.zoom - _cameraZoom).abs() > 0.05) {
            setState(() => _cameraZoom = camera.zoom);
          }
        },
        onMapReady: () {
          print('[ActiveDeliveryScreen] map ready');
          _mapReady = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _fitMapToDelivery(force: true);
            _fetchRoute();
          });
        },
      ),
      children: [
        buildOsmTileLayer(
          _mapStyle,
          errorTileCallback:
              (tile, error, stackTrace) =>
                  print('[ActiveDeliveryScreen] tile error => $error'),
        ),

        // 150 m arrival zone — the geofence the driver must enter.
        if (showZone)
          CircleLayer(
            circles: [
              CircleMarker(
                point: zoneTarget,
                radius: _kArrivalRadiusM,
                useRadiusInMeter: true,
                color: (zoneInside ? AppColors.fleetGreen : AppColors.navOrange)
                    .withValues(alpha: 0.10),
                borderColor: (zoneInside
                        ? AppColors.fleetGreen
                        : AppColors.navOrange)
                    .withValues(alpha: 0.55),
                borderStrokeWidth: 1.6,
              ),
            ],
          ),

        if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
        if (markers.isNotEmpty) MarkerLayer(markers: markers),

        // OSM attribution — visible above the sheet / maneuver card.
        Positioned(
          left: 10,
          bottom:
              _isDrivingMode
                  ? 128
                  : MediaQuery.of(context).size.height * 0.46 + 10,
          child: const OsmAttributionChip(),
        ),

        if (_isFetchingRoute && !_isDrivingMode)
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
                      l10n.calculatingRoute,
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
        if (_isLoadingOrder && !_isDrivingMode)
          const Center(child: CircularProgressIndicator()),
      ],
    );
  }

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
  // DRIVING MODE UI
  // ─────────────────────────────────────────────────────────────
  Widget _buildDrivingTopBar() {
    final eta = _drivingEtaMin;
    final remaining = _drivingRemainingM;
    return Row(
      children: [
        _drivingSquareButton(
          icon: LucideIcons.x,
          color: AppColors.onSurface,
          onTap: _exitDrivingMode,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.deepNavy,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: AppColors.deepNavy.withValues(alpha: 0.30),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            // ★ FIX: the pill content scales down as ONE unit when the
            //   available width is too small (narrow screen, "144 min"
            //   + "108.5 km"). Previously every child was fixed-size,
            //   so the Row overflowed by 20px at w=188.
            //   The inner Row MUST be mainAxisSize.min inside a
            //   FittedBox (it receives unbounded width).
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.clock, size: 18, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(
                    eta != null ? '$eta min' : '--',
                    maxLines: 1,
                    style: AppTypography.headlineSm.copyWith(
                      color: Colors.white,
                      fontSize: 20,
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 20,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    color: Colors.white24,
                  ),
                  Text(
                    remaining != null ? _formatDistanceM(remaining) : '--',
                    maxLines: 1,
                    style: AppTypography.bodyMd.copyWith(
                      color: Colors.white70,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        _drivingSquareButton(
          icon: _voiceMuted ? LucideIcons.volume_x : LucideIcons.volume_2,
          color: _voiceMuted ? AppColors.outline : AppColors.fleetGreen,
          onTap: _toggleVoiceMute,
        ),
      ],
    );
  }

  Widget _drivingSquareButton({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 10,
          ),
        ],
      ),
      child: Icon(icon, size: 22, color: color),
    ),
  );

  Widget _buildDrivingManeuverCard() {
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final svc = DrivingModeService.instance;
    final maneuver = _drivingManeuver;
    final routeMissing =
        !_isFetchingRoute &&
        (_lastRouteResult == null || _lastRouteResult!.steps.isEmpty);

    if (!_isValidLatLng(_currentPosition)) {
      return _drivingCardShell(
        child: Row(
          children: [
            const Icon(
              LucideIcons.map_pin_off,
              color: AppColors.navOrange,
              size: 26,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                l10n.waitingForGps,
                style: AppTypography.bodyMd.copyWith(
                  color: AppColors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.navOrange,
              ),
            ),
          ],
        ),
      );
    }

    if (routeMissing) {
      return _drivingCardShell(
        child: Row(
          children: [
            const Icon(
              LucideIcons.triangle_alert,
              color: AppColors.navOrange,
              size: 26,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                l10n.voiceGuidanceUnavailable,
                style: AppTypography.bodySm.copyWith(
                  color: AppColors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                _routeOrigin = null;
                _fetchRoute();
              },
              child: Text(
                l10n.retry,
                style: AppTypography.labelLg.copyWith(
                  color: AppColors.fleetGreen,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_isFetchingRoute && maneuver == null) {
      return _drivingCardShell(
        child: Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppColors.fleetGreen,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                l10n.calculatingRoute,
                style: AppTypography.bodyMd.copyWith(
                  color: AppColors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (maneuver == null) {
      return _drivingCardShell(
        child: Row(
          children: [
            const Icon(
              LucideIcons.navigation,
              color: AppColors.fleetGreen,
              size: 26,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _navigatingToPickup ? l10n.headToPickup : l10n.headToDropoff,
                style: AppTypography.bodyMd.copyWith(
                  color: AppColors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final dist = _drivingDistToManeuverM;
    final icon = _maneuverIcon(
      maneuver.maneuverType,
      maneuver.maneuverModifier,
    );

    return _drivingCardShell(
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.fleetGreen.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, size: 28, color: AppColors.fleetGreen),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dist != null)
                  Text(
                    _formatDistanceM(dist),
                    style: AppTypography.labelMd.copyWith(
                      color: AppColors.navOrange,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                const SizedBox(height: 2),
                Text(
                  svc.displayInstruction(maneuver, lang),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.headlineSm.copyWith(
                    fontSize: 17,
                    color: AppColors.onSurface,
                  ),
                ),
              ],
            ),
          ),
          if (svc.isActive) ...[
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${svc.stepsRemaining}',
                style: AppTypography.labelLg.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _drivingCardShell({required Widget child}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.15),
          blurRadius: 20,
          offset: const Offset(0, -4),
        ),
      ],
    ),
    child: child,
  );

  IconData _maneuverIcon(String type, String? modifier) {
    switch (type) {
      case 'turn':
      case 'end of road':
        final left = modifier != null && modifier.contains('left');
        return left ? LucideIcons.arrow_left : LucideIcons.arrow_right;
      case 'arrive':
        return LucideIcons.flag;
      case 'depart':
        return LucideIcons.navigation;
      case 'roundabout':
      case 'rotary':
        return LucideIcons.rotate_cw;
      case 'merge':
        return LucideIcons.merge;
      case 'fork':
        return LucideIcons.git_fork;
      case 'continue':
      case 'new name':
        return LucideIcons.arrow_up;
      default:
        return LucideIcons.navigation;
    }
  }

  // ─────────────────────────────────────────────────────────────
  // TOP CARD
  // ─────────────────────────────────────────────────────────────
  Widget _buildTopDeliveryCard() {
    final l10n = AppLocalizations.of(context);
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
                      l10n.deliveryNumber(
                        _shortRequestId(widget.request.requestId),
                      ),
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
    final l10n = AppLocalizations.of(context);
    final labels = _stepLabels(l10n);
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
            child: _buildStepItem(
              _steps[i],
              labels[i],
              i < active,
              i == active,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStepItem(_StepDef step, String label, bool done, bool current) {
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
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.labelSm.copyWith(
            color: current ? AppColors.onSurface : AppColors.onSurfaceVariant,
            fontWeight: current ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────
  // BOTTOM SHEET
  // ─────────────────────────────────────────────────────────────
  Widget _buildDraggableBottomSheet() {
    final l10n = AppLocalizations.of(context);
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
                l10n.deliveryDetails,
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
    final l10n = AppLocalizations.of(context);
    final rawName = widget.request.clientName.trim();
    final clientName =
        (rawName.isEmpty || rawName == 'Unknown')
            ? l10n.unknownClient
            : rawName;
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
                  l10n.client,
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
    final l10n = AppLocalizations.of(context);
    final pickupText =
        _resolvedPickupAddress ??
        (_isResolvingAddresses ? l10n.loadingPickup : l10n.nearbyLocation);
    final dropoffText =
        _resolvedDropoffAddress ??
        (_isResolvingAddresses ? l10n.loadingDropoff : l10n.nearbyLocation);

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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                LucideIcons.package,
                size: 16,
                color: AppColors.navOrange,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.pickup,
                      style: AppTypography.labelMd.copyWith(
                        color: AppColors.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pickupText,
                      style: AppTypography.bodySm.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.onSurface,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 20, color: AppColors.outlineVariant),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(LucideIcons.flag, size: 16, color: AppColors.error),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.delivery,
                      style: AppTypography.labelMd.copyWith(
                        color: AppColors.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dropoffText,
                      style: AppTypography.bodySm.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.onSurface,
                      ),
                      maxLines: 2,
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
    final l10n = AppLocalizations.of(context);
    final minutes = _effectiveDuration?.round();
    return Row(
      children: [
        Expanded(
          child: _statTile(
            LucideIcons.banknote,
            l10n.earningsLabel,
            _formatPrice(widget.request.clientPrice),
            AppColors.fleetGreen,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statTile(
            LucideIcons.clock,
            l10n.etaLabel,
            minutes != null ? '$minutes min' : '--',
            AppColors.primary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statTile(
            LucideIcons.map,
            l10n.distanceLabel,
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
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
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
        border: Border.all(color: AppColors.navOrange.withValues(alpha: 0.30)),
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
  // ACTION BUTTONS
  // ═══════════════════════════════════════════════════════════
  Widget _buildActionButtons() {
    final l10n = AppLocalizations.of(context);
    if (_isOrderCancelled) {
      return _primaryButton(
        label: l10n.deliveryCancelledLabel,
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
            const SizedBox(width: 8),
            _navigateButton(),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: _primaryButton(
                label: l10n.confirmPackagePickup,
                loading: _isSubmittingAction,
                enabled:
                    !_isSubmittingAction &&
                    (_phase == _DeliveryPhase.atPickup ||
                        _canConfirmPickupArrival),
                onPressed: _confirmPickup,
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
            const SizedBox(width: 8),
            _navigateButton(),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: _primaryButton(
                label: l10n.completeDelivery,
                loading: _isSubmittingAction,
                enabled:
                    !_isSubmittingAction &&
                    (_phase == _DeliveryPhase.atDropoff ||
                        _canConfirmDropoffArrival),
                onPressed: _confirmDelivered,
              ),
            ),
          ],
        );
      case _DeliveryPhase.delivered:
        return _primaryButton(
          label: l10n.backToHome,
          enabled: true,
          onPressed: () => Navigator.of(context).maybePop(),
        );
    }
  }

  Widget _navigateButton() {
    final isNavigating = _canStartNavigation;
    return Expanded(
      flex: 1,
      child: GestureDetector(
        onTap: isNavigating ? _enterDrivingMode : null,
        child: Container(
          height: 54,
          decoration: BoxDecoration(
            color:
                isNavigating
                    ? AppColors.fleetGreen.withValues(alpha: 0.10)
                    : AppColors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color:
                  isNavigating
                      ? AppColors.fleetGreen.withValues(alpha: 0.40)
                      : AppColors.outlineVariant,
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                LucideIcons.navigation,
                size: 18,
                color: isNavigating ? AppColors.fleetGreen : AppColors.outline,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    AppLocalizations.of(context).startNavigation,
                    style: AppTypography.labelLg.copyWith(
                      color:
                          isNavigating
                              ? AppColors.fleetGreen
                              : AppColors.outline,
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
                    AppLocalizations.of(context).callClient,
                    style: AppTypography.labelLg.copyWith(
                      color: hasPhone ? AppColors.primary : AppColors.outline,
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
        // ★ TextButton.icon ALREADY wraps the label in Flexible
        //   internally (_TextButtonWithIconChild → Row[icon, gap,
        //   Flexible(label)]). Adding our own Flexible produced two
        //   competing FlexParentData writers on the same RenderObject
        //   → "Incorrect use of ParentDataWidget" crash.
        //   Plain Text + overflow handling keeps long FR copy safe.
        label: Text(
          AppLocalizations.of(context).reportIssueDelivery,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTypography.bodySm.copyWith(color: AppColors.error),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
// DELIVERY INFO SHEET — real order data, fully localized
// ═══════════════════════════════════════════════════════════
class _DeliveryInfoSheet extends StatelessWidget {
  final String orderId;
  final String status;
  final Color statusColor;
  final String client;
  final String phone;
  final String price;
  final String distance;
  final String eta;
  final String pickup;
  final String dropoff;

  const _DeliveryInfoSheet({
    required this.orderId,
    required this.status,
    required this.statusColor,
    required this.client,
    required this.phone,
    required this.price,
    required this.distance,
    required this.eta,
    required this.pickup,
    required this.dropoff,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.deliveryInfo,
                      style: AppTypography.headlineSm.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      status,
                      style: AppTypography.labelMd.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                orderId,
                style: AppTypography.bodySm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              _row(LucideIcons.user, l10n.client, client),
              _row(LucideIcons.phone, l10n.phone, phone),
              _row(
                LucideIcons.banknote,
                l10n.price,
                price,
                valueColor: AppColors.fleetGreen,
              ),
              _row(LucideIcons.map, l10n.distanceLabel, distance),
              _row(LucideIcons.clock, l10n.etaLabel, eta),
              const Divider(height: 24, color: AppColors.outlineVariant),
              _row(
                LucideIcons.package,
                l10n.pickup,
                pickup,
                iconColor: AppColors.navOrange,
                multiline: true,
              ),
              const SizedBox(height: 10),
              _row(
                LucideIcons.flag,
                l10n.delivery,
                dropoff,
                iconColor: AppColors.error,
                multiline: true,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.deepNavy,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    l10n.close,
                    style: AppTypography.labelLg.copyWith(color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(
    IconData icon,
    String label,
    String value, {
    Color? iconColor,
    Color? valueColor,
    bool multiline = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment:
            multiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: iconColor ?? AppColors.onSurfaceVariant),
          const SizedBox(width: 10),
          SizedBox(
            width: 86,
            child: Text(
              label,
              style: AppTypography.labelMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: multiline ? 3 : 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodySm.copyWith(
                fontWeight: FontWeight.w600,
                color: valueColor ?? AppColors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
// CANCEL DELIVERY SHEET — FULLY LOCALIZED (unchanged logic)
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
    final l10n = AppLocalizations.of(context);
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final token = await AuthService.getToken();
      if (token == null || token.isEmpty) {
        throw Exception(l10n.authRequired);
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
    final l10n = AppLocalizations.of(context);
    setState(() => _isSubmitting = true);

    final token = await AuthService.getToken();
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.authRequired),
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
      orderId: widget.orderId,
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
          content: Text(
            result.message != null
                ? l10n.backendMessage(result.message)
                : l10n.failedToCancelOrder,
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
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
              l10n.cancelDeliveryTitle,
              style: AppTypography.headlineSm.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.selectCancelReasonDelivery,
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
                  l10n.couldNotLoadCancelReasons,
                  style: AppTypography.bodySm.copyWith(color: AppColors.error),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton(
                  onPressed: _loadReasons,
                  child: Text(l10n.retry),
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
                  l10n.noCancellationReasonsSupport,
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
                  labelText: l10n.additionalCommentOptional,
                  hintText: l10n.addMoreDetailsCancellation,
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
                            l10n.confirmCancellation,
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
                child: Text(l10n.back),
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
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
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

class _StepDef {
  final IconData icon;
  const _StepDef({required this.icon});
}

// ═══════════════════════════════════════════════════════════
// CLIENT-CANCELLED MODAL
// ═══════════════════════════════════════════════════════════
class _ClientCancelledModal extends StatelessWidget {
  const _ClientCancelledModal();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                LucideIcons.circle_x,
                size: 32,
                color: AppColors.error,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.orderCancelledByClient,
              textAlign: TextAlign.center,
              style: AppTypography.headlineSm.copyWith(
                color: AppColors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.orderCancelledByClientMessage,
              textAlign: TextAlign.center,
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.deepNavy,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  l10n.backToHome,
                  style: AppTypography.labelLg.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
