// lib/screens/home_screen.dart
// Map-first home screen with bottom booking sheet.
// FULLY LOCALIZED: name fallback, active-delivery errors, heartbeat
// failure copy, date formatting (today/yesterday/month names), empty
// states and activity-card labels all resolve from AppLocalizations.
// OPTIMIZED: Cache-first loading via HomeDataService. Instant paint from
//            SharedPreferences. Network only called when cache is stale.
import 'dart:async';
import 'package:driver_app/core/l10n/app_localizations.dart';
import 'package:driver_app/core/services/background_location_service.dart';
import 'package:driver_app/core/services/driver_service.dart';
import 'package:driver_app/core/services/home_data_service.dart';
import 'package:driver_app/core/services/stats_service.dart';
import 'package:driver_app/core/widgets/bottom_nav_bar.dart';
import 'package:driver_app/screens/wallet_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/services/auth_service.dart';
import '../core/services/device_service.dart';
import '../core/services/geocoding_service.dart';

import '../core/services/active_delivery_store.dart';
import '../core/services/location_service.dart';
import '../core/services/order_service.dart';
import '../core/services/user_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../core/services/vehicle_service.dart';
import '../core/utils/currency_formatter.dart';
import '../core/widgets/main_layout.dart';
import 'profile_screen.dart';
import 'vehicle_screen.dart';
import '../core/models/driver_request.dart';
import 'active_delivery_screen.dart';

// ═══════════════════════════════════════════════════════════
// Recent Order Display Model
// ═══════════════════════════════════════════════════════════
class _RecentOrderDisplay {
  final String orderId;
  final double price;
  final double distanceKm;
  final int? durationMinutes;
  final String status;
  final DateTime createdAt;
  final String pickupAddress;
  final String dropoffAddress;

  const _RecentOrderDisplay({
    required this.orderId,
    required this.price,
    required this.distanceKm,
    this.durationMinutes,
    required this.status,
    required this.createdAt,
    required this.pickupAddress,
    required this.dropoffAddress,
  });
}

// ═══════════════════════════════════════════════════════════
// Availability State
// ═══════════════════════════════════════════════════════════
enum _AvailabilityState { offline, available, busy }

// ═══════════════════════════════════════════════════════════
// Home Screen
// ═══════════════════════════════════════════════════════════
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  // ── Client visibility (driver toggle) ──
  _AvailabilityState _availabilityState = _AvailabilityState.offline;
  bool _isToggling = false;
  String? _roleName;

  // ── Vehicle assignment gate (null = unknown) ──
  bool? _hasVehicle;

  String? _activeOrderId;
  Map<String, dynamic>? _activeOrderData;

  // ─ Device tracking ──
  bool _isTracking = false;
  LatLng? _currentPosition;
  final MapController _mapController = MapController();
  StreamSubscription<Position>? _positionStream;

  // User data — empty until loaded; the UI shows the LOCALIZED
  // driverDefault fallback instead of a hardcoded English name.
  String _userFirstName = '';
  String _userFullName = '';
  String? _driverId;
  String? _authToken;

  // Animation controllers
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  bool _showContent = false;

  // GPS monitoring
  bool _gpsEnabled = true;
  bool _gpsDialogShowing = false;
  Timer? _gpsCheckTimer;
  static const int _gpsCheckIntervalSeconds = 15;
  static const int _gpsWarningCooldownSeconds = 30;
  DateTime? _lastGpsWarningDismissed;

  // Stats
  int _trips = 0;
  double _rating = 0.0;
  bool _statsLoading = true;

  // ── Recent orders (real data) ──
  List<_RecentOrderDisplay> _recentOrders = [];
  bool _ordersLoading = true;

  @override
  void initState() {
    super.initState();
    _loadUserRole();

    // Observe app lifecycle to detect when the app is fully closed/killed
    WidgetsBinding.instance.addObserver(this);

    print('[HomeScreen] Initializing');
    BackgroundLocationService.instance.configure();
    _initLocation();
    _startGpsMonitoring();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.5).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    Future.delayed(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => _showContent = true);
    });

    // Cache-first entry point
    _loadUserData();
  }

  Future<void> _loadUserRole() async {
    _roleName = await UserService.getRoleName();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    // Remove lifecycle observer
    WidgetsBinding.instance.removeObserver(this);
    _pulseController.dispose();
    _positionStream?.cancel();
    _gpsCheckTimer?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────
  // APP LIFECYCLE — Handle app termination
  // ─────────────────────────────────────────────────────
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    print('[HomeScreen] App lifecycle state changed: $state');

    // When the app is fully closed/killed (detached), set driver offline.
    // Note: Background (paused) does NOT trigger this, keeping the driver active.
    if (state == AppLifecycleState.detached) {
      print(
        '[HomeScreen] Detected detached state, triggering termination handler...',
      );
      _handleAppTermination();
    }
  }

  Future<void> _handleAppTermination() async {
    print('[HomeScreen] App is being terminated. Setting driver offline...');

    // 1. Update local persistence immediately so next launch shows offline
    await BackgroundLocationService.instance.setOnlineState(false);
    await HomeDataService.cacheAvailability(false);

    // 2. Fetch credentials directly from storage in case the widget's
    // state variables haven't been populated yet (e.g., app killed quickly).
    final driverId = await UserService.getDriverId();
    final token = await AuthService.getToken();

    // 3. Attempt to notify backend (best-effort).
    // Note: The OS may kill the isolate before the network request completes.
    if (driverId != null && token != null) {
      try {
        print(
          '[HomeScreen] Sending OFFLINE request to backend for driver: $driverId',
        );
        final result = await DriverService.updateAvailabilityStatus(
          driverId: driverId,
          token: token,
          availabilityStatus: 'OFFLINE',
        );
        if (result['success'] == true) {
          print(
            '[HomeScreen] Successfully sent OFFLINE request on termination.',
          );
        } else {
          print(
            '[HomeScreen] Backend rejected OFFLINE request: ${result['message']}',
          );
        }
      } catch (e) {
        print('[HomeScreen] Failed to send OFFLINE request on termination: $e');
      }
    } else {
      print(
        '[HomeScreen] Cannot send OFFLINE request: missing driverId or token in storage.',
      );
    }
  }

  Future<void> _checkAndShowWalletModal() async {
    if (_roleName == 'DRIVER_FREELANCE') {
      final prefs = await SharedPreferences.getInstance();
      final hasSeen = prefs.getBool('has_seen_wallet_info') ?? false;
      if (!hasSeen && mounted) {
        await prefs.setBool(
          'has_seen_wallet_info',
          true,
        ); // <-- ENSURES IT SHOWS ONLY ONCE
        Future.delayed(const Duration(milliseconds: 800), () {
          if (mounted) _showWalletInfoModal();
        });
      }
    }
  }

  void _showWalletInfoModal() {
    final loc = AppLocalizations.of(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.fleetGreen.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.wallet,
                  size: 32,
                  color: AppColors.fleetGreen,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                loc.walletInfoTitle,
                style: AppTypography.headlineMd,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                loc.walletInfoMessage,
                style: AppTypography.bodySm.copyWith(
                  color: AppColors.onSurfaceVariant,
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const WalletScreen(),
                      ),
                    ); // <-- NAVIGATES TO WALLET SCREEN
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.deepNavy,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    loc.gotIt,
                    style: AppTypography.labelLg.copyWith(
                      color: Colors.white,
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

 Future<void> _goToActiveDelivery() async {
  if (_activeOrderData == null) {
    _showErrorSnackBar(AppLocalizations.of(context).noActiveDelivery);
    return;
  }
  try {
    // Server order = authoritative coordinates / status / price.
    DriverRequest request = DriverRequest.fromJson(_activeOrderData!);

    // ★ TOS only sends clientId — restore the client identity and
    //   resolved addresses captured at accept time.
    if (_driverId != null) {
      final cached = await ActiveDeliveryStore.read(
        driverId: _driverId!,
        orderId: request.requestId,
      );
      if (cached != null) {
        request = request.copyWith(
          clientName:
              cached.clientName != 'Unknown' ? cached.clientName : null,
          clientPhone:
              cached.clientPhone != 'N/A' ? cached.clientPhone : null,
          pickupAddressName: cached.pickupAddressName,
          pickupAddressStreet: cached.pickupAddressStreet,
          pickupAddressCity: cached.pickupAddressCity,
          dropoffAddressName: cached.dropoffAddressName,
          dropoffAddressStreet: cached.dropoffAddressStreet,
          dropoffAddressCity: cached.dropoffAddressCity,
        );
      }
    }

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ActiveDeliveryScreen(request: request),
      ),
    );
    if (mounted) await _syncAvailabilityState();
  } catch (e) {
    print('[HomeScreen] _goToActiveDelivery error: $e');
    if (mounted) {
      _showErrorSnackBar(AppLocalizations.of(context).couldNotOpenDelivery);
    }
  }
}

  // ─────────────────────────────────────────────────────
  // ACTIVE ORDER STATUS HELPER
  // ─────────────────────────────────────────────────────
  bool _isActiveOrderStatus(String status) {
    return [
      'DRIVER_ASSIGNED',
      'DRIVER_ARRIVING',
      'DRIVER_ARRIVED',
      'PICKED_UP',
      'IN_PROGRESS',
      'IN_TRANSIT',
      'ARRIVED_DESTINATION',
    ].contains(status);
  }

  // ─────────────────────────────────────────────────────
  // REFRESH HANDLER
  // ─────────────────────────────────────────────────────
  Future<void> _onRefresh() async {
    print('[HomeScreen] Pull-to-refresh triggered');
    await Future.wait([
      _loadStats(forceNetwork: true),
      _loadRecentOrders(forceNetwork: true),
      _refreshVehicleAssignment(force: true),
      _refreshLocation(),
      _syncAvailabilityState(),
    ]);
    await Future.delayed(const Duration(milliseconds: 300));
  }

  Future<void> _refreshLocation() async {
    final gpsEnabled = await Geolocator.isLocationServiceEnabled();
    if (!gpsEnabled) {
      if (mounted) setState(() => _gpsEnabled = false);
      return;
    }
    final position = await LocationService.getCurrentPosition();
    if (position != null && mounted) {
      setState(() {
        _currentPosition = LatLng(position.latitude, position.longitude);
        _gpsEnabled = true;
      });
      _mapController.move(_currentPosition!, 15.0);
    }
  }

  /// Reads the real backend state. If an active order exists → busy.
  /// Otherwise falls back to the local persisted AVAILABLE / OFFLINE flag.
  Future<void> _syncAvailabilityState() async {
    if (_driverId == null || _authToken == null) return;
    try {
      final result = await OrderService.getOrders(token: _authToken!);
      if (result['success'] == true && result['data'] != null) {
        final orders = (result['data'] as List).cast<Map<String, dynamic>>();
        final activeOrder = orders.where((o) {
          final status = o['status']?.toString() ?? '';
          final driverId = o['driverId']?.toString();
          return driverId == _driverId && _isActiveOrderStatus(status);
        }).firstOrNull;

        if (activeOrder != null) {
          if (mounted) {
            setState(() {
              _availabilityState = _AvailabilityState.busy;
              _activeOrderId = activeOrder['id']?.toString();
              _activeOrderData = activeOrder;
            });
          }
          print('[HomeScreen] Synced state → BUSY (order: $_activeOrderId)');
          return;
        }
      }
    } catch (e) {
      print('[HomeScreen] _syncAvailabilityState order check error: $e');
    }

    // Fall back to local persisted preference
    try {
      final wasAvailable =
          await BackgroundLocationService.instance.getOnlineState();
      if (mounted) {
        setState(
          () => _availabilityState = wasAvailable
              ? _AvailabilityState.available
              : _AvailabilityState.offline,
        );
        _activeOrderData = null;
        _activeOrderId = null;
      }
      await HomeDataService.cacheAvailability(wasAvailable);
    } catch (e) {
      print('[HomeScreen] _syncAvailabilityState fallback error: $e');
    }
  }

  // ─────────────────────────────────────────────────────
  // User data — CACHE FIRST
  // ────────────────────────────────────────────────────
  Future<void> _loadUserData() async {
    // 1. Paint cached data instantly (zero flicker)
    final cachedUser = await HomeDataService.getCachedUser();
    final cachedStats = await HomeDataService.getCachedStats();
    final cachedOrders = await HomeDataService.getCachedOrders();
    final cachedAvailability = await HomeDataService.getCachedAvailability();

    if (mounted && cachedUser != null) {
      setState(() {
        final cachedFirst = cachedUser['firstName'] ?? '';
        final cachedFull = cachedUser['fullName'] ?? '';
        if (cachedFirst.isNotEmpty) _userFirstName = cachedFirst;
        if (cachedFull.isNotEmpty) _userFullName = cachedFull;
      });
    }

    if (mounted && cachedStats != null) {
      setState(() {
        _trips = (cachedStats['trips'] as num).toInt();
        _rating = (cachedStats['rating'] as num).toDouble();
        _statsLoading = false;
      });
    }

    if (mounted && cachedOrders != null) {
      _recentOrders = cachedOrders
          .map(
            (o) => _RecentOrderDisplay(
              orderId: o['orderId']?.toString() ?? '',
              price: _parseDouble(o['price']) ?? 0,
              distanceKm: _parseDouble(o['distanceKm']) ?? 0,
              durationMinutes: o['durationMinutes'] != null
                  ? (o['durationMinutes'] as num).round()
                  : null,
              status: o['status']?.toString() ?? '',
              createdAt:
                  DateTime.tryParse(o['createdAt']?.toString() ?? '') ??
                      DateTime.now(),
              pickupAddress: o['pickupAddress']?.toString() ?? '',
              dropoffAddress: o['dropoffAddress']?.toString() ?? '',
            ),
          )
          .toList();
      setState(() => _ordersLoading = false);
    }

    if (mounted && cachedAvailability != null) {
      setState(
        () => _availabilityState = cachedAvailability
            ? _AvailabilityState.available
            : _AvailabilityState.offline,
      );
    }

    // 2. Load auth credentials
    final fullName = await UserService.getFullName();
    final firstName = await UserService.getFirstName();
    final user = await UserService.getUser();
    final token = await AuthService.getToken();
    if (!mounted) return;

    setState(() {
      if (firstName != null && firstName.isNotEmpty) _userFirstName = firstName;
      if (fullName != null && fullName.isNotEmpty) _userFullName = fullName;
      _driverId = user?['id']?.toString();
      _authToken = token;
    });

    // Cache user names for next launch
    await HomeDataService.cacheUser(_userFirstName, _userFullName);

    // Warm the assignment cache (non-blocking) → powers the card hint,
    // the toggle gate and the Vehicle tab without extra requests.
    _refreshVehicleAssignment();

    // 3. Conditionally fetch from network (stale-while-revalidate)
    final needStats =
        cachedStats == null || await HomeDataService.isStatsCacheStale();
    final needOrders =
        cachedOrders == null || await HomeDataService.isOrdersCacheStale();

    if (needStats) await _loadStats();
    if (needOrders) await _loadRecentOrders();

    await _syncAvailabilityState(); // keeps busy-from-active-order logic

    // 4. Background location / device tracking
    if (_driverId != null && _authToken != null) {
      await _startDeviceTracking();
    }

    // 5. Reflect server availability on the toggle (do NOT force AVAILABLE)
    if (_availabilityState != _AvailabilityState.busy &&
        _driverId != null &&
        _authToken != null) {
      await _syncAvailabilityFromServer();
    }

    _checkAndShowWalletModal();
  }

  // ─────────────────────────────────────────────────────
  // SYSTEM 1: Device Tracking
  // ─────────────────────────────────────────────────────
  Future<void> _startDeviceTracking() async {
    if (_isTracking) return;
    try {
      final deviceInfo = await DeviceService.getDeviceInfo();
      await BackgroundLocationService.instance.saveCredentials(
        token: _authToken!,
        driverId: _driverId!,
        deviceInfo: deviceInfo,
      );
      await BackgroundLocationService.instance.start();

      final heartbeatOk =
          await BackgroundLocationService.instance.sendHeartbeat(
        driverId: _driverId!,
        token: _authToken!,
        deviceInfo: deviceInfo ?? {},
      );

      if (heartbeatOk) {
        setState(() => _isTracking = true);
        print('[HomeScreen] Device tracking started — heartbeats active');
      } else {
        print(
          '[HomeScreen] First heartbeat failed — will retry via bg service',
        );
        setState(() => _isTracking = true);
      }
    } catch (e) {
      print('[HomeScreen] _startDeviceTracking error: $e');
    }
  }

  // ─────────────────────────────────────────────────────
  // SYSTEM 2: Client Visibility (AVAILABLE / UNAVAILABLE)
  // Backend rule: device must be ONLINE (heartbeat) before AVAILABLE.
  // ─────────────────────────────────────────────────────
  Future<void> _setAvailability(String status) async {
    if (_driverId == null || _authToken == null) return;
    final loc = AppLocalizations.of(context);
    try {
      final result = await DriverService.updateAvailabilityStatus(
        driverId: _driverId!,
        token: _authToken!,
        availabilityStatus: status,
      );
      if (result['success'] == true) {
        final isNow = status == 'AVAILABLE';
        if (mounted) {
          setState(() {
            _availabilityState = isNow
                ? _AvailabilityState.available
                : _AvailabilityState.offline;
          });
        }
        await BackgroundLocationService.instance.setOnlineState(isNow);
        await HomeDataService.cacheAvailability(isNow);
        print('[HomeScreen] Availability set to $status');
      } else {
        final message = loc.backendMessage(result['message']);
        print('[HomeScreen] Availability failed: $message');
        if (mounted) _showErrorSnackBar(message);
      }
    } catch (e) {
      print('[HomeScreen] _setAvailability error: $e');
      if (mounted) _showErrorSnackBar(loc.connectionError);
    }
  }

  Future<void> _toggleAvailability() async {
    if (_isToggling || _driverId == null || _authToken == null) return;
    final loc = AppLocalizations.of(context);

    if (_availabilityState == _AvailabilityState.busy) {
      _showErrorSnackBar(loc.completeDeliveryFirst);
      return;
    }

    final goingAvailable = _availabilityState == _AvailabilityState.offline;
    setState(() => _isToggling = true);

    try {
      if (goingAvailable) {
        // ── 1) VEHICLE GATE (before GPS: the real blocker first) ──
        final assignment = await VehicleService.checkAssignment(_driverId!);
        if (!mounted) return;

        if (assignment == null) {
          // Can't verify (offline, nothing cached) → connection error,
          // NOT a GPS error and NOT "no vehicle".
          _showErrorSnackBar(loc.connectionError);
          return;
        }

        if (!assignment.hasVehicle) {
          setState(() => _hasVehicle = false);
          // Blocking modal (opaque barrier) + automatic 15 s ping.
          final assigned = await _showNoVehicleAssignedDialog();
          if (!mounted) return;
          if (assigned != true) return; // driver closed → stay offline
          setState(() => _hasVehicle = true);
          _showSuccessSnackBar(loc.vehicleAssignedSuccess);
          // Vehicle now assigned → continue going online automatically.
        } else {
          setState(() => _hasVehicle = true);
        }

        // ── 2) GPS (now only fails for real GPS problems) ──
        final gpsEnabled = await Geolocator.isLocationServiceEnabled();
        if (!gpsEnabled) {
          if (mounted) setState(() => _gpsEnabled = false);
          _showGpsWarningDialog();
          return;
        }

        // ── 3) Tracking + heartbeat + ONLINE + AVAILABLE (unchanged) ──
        await _startDeviceTracking();
        Map<String, dynamic>? deviceInfo;
        try {
          deviceInfo = await DeviceService.getDeviceInfo();
        } catch (_) {}

        final heartbeatOk =
            await BackgroundLocationService.instance.sendHeartbeat(
          driverId: _driverId!,
          token: _authToken!,
          deviceInfo: deviceInfo ?? {},
        );

        if (!heartbeatOk) {
          if (mounted) {
            // LOCALIZED (was a hardcoded French string).
            _showErrorSnackBar(loc.cannotGoOnline);
          }
          return;
        }

        await DriverService.updateOnlineStatus(
          driverId: _driverId!,
          token: _authToken!,
          isOnline: true,
        );
        await Future.delayed(const Duration(milliseconds: 400));
        await _setAvailability('AVAILABLE');
      } else {
        await _setAvailability('OFFLINE');
      }
    } catch (e) {
      print('[HomeScreen] Toggle error: $e');
      if (mounted) _showErrorSnackBar(loc.errorGeneric);
    } finally {
      if (mounted) setState(() => _isToggling = false);
    }
  }

  Future<bool?> _showNoVehicleAssignedDialog() {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      // Near-opaque barrier: hides the home content behind the message.
      barrierColor: AppColors.deepNavy.withOpacity(0.97),
      builder: (_) => _NoVehicleAssignedDialog(driverId: _driverId!),
    );
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.fleetGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _refreshVehicleAssignment({bool force = false}) async {
    if (_driverId == null) return;
    final a = await VehicleService.checkAssignment(
      _driverId!,
      forceRefresh: force,
    );
    if (!mounted || a == null) return;
    setState(() => _hasVehicle = a.hasVehicle);
  }

  Future<void> _syncAvailabilityFromServer() async {
    if (_driverId == null || _authToken == null) return;
    final device = await DriverService.fetchDeviceStatus(
      driverId: _driverId!,
      token: _authToken!,
    );
    if (device == null || !mounted) return;

    final avail =
        (device['availability_status'] ?? '').toString().toUpperCase();
    final online = (device['online_status'] ?? '').toString().toUpperCase();
    print('[HomeScreen] Server status online=$online availability=$avail');

    // UI follows server; driver still controls toggle. Do not auto-call AVAILABLE.
    setState(() {
      if (avail == 'AVAILABLE') {
        _availabilityState = _AvailabilityState.available;
      } else {
        _availabilityState =
            _AvailabilityState.offline; // means "not available"
      }
    });
    await HomeDataService.cacheAvailability(avail == 'AVAILABLE');
  }

  // ─────────────────────────────────────────────────────
  // Stats — with optional forceNetwork
  // ─────────────────────────────────────────────────────
  Future<void> _loadStats({bool forceNetwork = false}) async {
    if (_driverId == null || _authToken == null) {
      if (mounted) setState(() => _statsLoading = false);
      return;
    }

    if (!forceNetwork) {
      final cached = await HomeDataService.getCachedStats();
      if (cached != null) {
        if (mounted) {
          setState(() {
            _trips = (cached['trips'] as num).toInt();
            _rating = (cached['rating'] as num).toDouble();
            _statsLoading = false;
          });
        }
        if (!await HomeDataService.isStatsCacheStale()) {
          print('[HomeScreen] Stats cache fresh — skipping network');
          return;
        }
      }
    }

    setState(() => _statsLoading = true);
    try {
      final results = await Future.wait([
        StatsService.getTripCount(driverId: _driverId!, token: _authToken!),
        StatsService.getAverageRating(driverId: _driverId!, token: _authToken!),
      ]);
      if (!mounted) return;
      setState(() {
        _trips = results[0] as int;
        _rating = (results[1] as double?) ?? 0.0;
        _statsLoading = false;
      });
      await HomeDataService.cacheStats(_trips, _rating);
    } catch (e) {
      print('[HomeScreen] _loadStats error: $e');
      if (mounted) setState(() => _statsLoading = false);
    }
  }

  Future<void> _loadRecentOrders({bool forceNetwork = false}) async {
    if (_driverId == null || _authToken == null) {
      if (mounted) setState(() => _ordersLoading = false);
      return;
    }

    if (!forceNetwork) {
      final cached = await HomeDataService.getCachedOrders();
      if (cached != null) {
        _recentOrders = cached
            .map(
              (o) => _RecentOrderDisplay(
                orderId: o['orderId']?.toString() ?? '',
                price: _parseDouble(o['price']) ?? 0,
                distanceKm: _parseDouble(o['distanceKm']) ?? 0,
                durationMinutes: o['durationMinutes'] != null
                    ? (o['durationMinutes'] as num).round()
                    : null,
                status: o['status']?.toString() ?? '',
                createdAt:
                    DateTime.tryParse(o['createdAt']?.toString() ?? '') ??
                        DateTime.now(),
                pickupAddress: o['pickupAddress']?.toString() ?? '',
                dropoffAddress: o['dropoffAddress']?.toString() ?? '',
              ),
            )
            .toList();
        if (mounted) setState(() => _ordersLoading = false);
        if (!await HomeDataService.isOrdersCacheStale()) {
          print('[HomeScreen] Orders cache fresh — skipping network');
          return;
        }
      }
    }

    setState(() => _ordersLoading = true);
    try {
      final result = await OrderService.getOrders(token: _authToken!);
      if (!mounted) return;
      if (result['success'] != true || result['data'] == null) {
        setState(() => _ordersLoading = false);
        return;
      }

      // Capture BEFORE the async loop (safe context use).
      final loc = AppLocalizations.of(context);
      final lang = Localizations.localeOf(context).languageCode;

      final allOrders = (result['data'] as List)
          .map((e) => e as Map<String, dynamic>)
          .toList();
      final driverOrders = allOrders
          .where((o) => o['driverId']?.toString() == _driverId)
          .toList();

      driverOrders.sort((a, b) {
        final aDate =
            DateTime.tryParse(a['createdAt']?.toString() ?? '') ?? DateTime(0);
        final bDate =
            DateTime.tryParse(b['createdAt']?.toString() ?? '') ?? DateTime(0);
        return bDate.compareTo(aDate);
      });

      final recent = driverOrders.take(2).toList();
      final displayOrders = <_RecentOrderDisplay>[];

      for (final order in recent) {
        final pLat = _parseDouble(order['pickupLat']);
        final pLng = _parseDouble(order['pickupLng']);
        final dLat = _parseDouble(order['dropoffLat']);
        final dLng = _parseDouble(order['dropoffLng']);

        // Geocoder returns NULL on failure → localized label fallback,
        // and the next refresh retries the real address.
        String pickupAddr = loc.pickup;
        String dropoffAddr = loc.delivery;

        if (pLat != null && pLng != null) {
          pickupAddr = await GeocodingService.reverseGeocode(
                pLat,
                pLng,
                languageCode: lang,
              ) ??
              pickupAddr;
        }
        if (!mounted) return;

        if (dLat != null && dLng != null) {
          dropoffAddr = await GeocodingService.reverseGeocode(
                dLat,
                dLng,
                languageCode: lang,
              ) ??
              dropoffAddr;
        }
        if (!mounted) return;

        displayOrders.add(
          _RecentOrderDisplay(
            orderId: order['id']?.toString() ?? '',
            price: _parseDouble(order['price']) ?? 0,
            distanceKm: _parseDouble(order['distanceKm']) ?? 0,
            durationMinutes: _parseDouble(order['durationMinutes'])?.round(),
            status: order['status']?.toString() ?? '',
            createdAt:
                DateTime.tryParse(order['createdAt']?.toString() ?? '') ??
                    DateTime.now(),
            pickupAddress: pickupAddr,
            dropoffAddress: dropoffAddr,
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _recentOrders = displayOrders;
        _ordersLoading = false;
      });

      await HomeDataService.cacheOrders(
        displayOrders
            .map(
              (o) => {
                'orderId': o.orderId,
                'price': o.price,
                'distanceKm': o.distanceKm,
                'durationMinutes': o.durationMinutes,
                'status': o.status,
                'createdAt': o.createdAt.toIso8601String(),
                'pickupAddress': o.pickupAddress,
                'dropoffAddress': o.dropoffAddress,
              },
            )
            .toList(),
      );
    } catch (e) {
      print('[HomeScreen] _loadRecentOrders error: $e');
      if (mounted) setState(() => _ordersLoading = false);
    }
  }

  static double? _parseDouble(dynamic v) {
    if (v == null) return null;
    if (v is double) return v;
    if (v is int) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  // ─────────────────────────────────────────────────────
  // GPS monitoring
  // ─────────────────────────────────────────────────────
  void _startGpsMonitoring() {
    _checkGpsStatus();
    _gpsCheckTimer = Timer.periodic(
      const Duration(seconds: _gpsCheckIntervalSeconds),
      (_) => _checkGpsStatus(),
    );
  }

  Future<void> _checkGpsStatus() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!mounted) return;
      final wasEnabled = _gpsEnabled;
      setState(() => _gpsEnabled = enabled);

      if (!enabled) {
        if (!_gpsDialogShowing) {
          final now = DateTime.now();
          final canShow = _lastGpsWarningDismissed == null ||
              now.difference(_lastGpsWarningDismissed!).inSeconds >=
                  _gpsWarningCooldownSeconds;
          if (canShow) _showGpsWarningDialog();
        }
      } else if (!wasEnabled) {
        print('[HomeScreen] GPS re-enabled');
        _initLocation();
        if (_isTracking && _driverId != null && _authToken != null) {
          await BackgroundLocationService.instance.start();
        }
      }
    } catch (e) {
      print('[HomeScreen] GPS check error: $e');
    }
  }

  void _showGpsWarningDialog() {
    final loc = AppLocalizations.of(context);
    _gpsDialogShowing = true;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        icon: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: AppColors.navOrange.withOpacity(0.12),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            LucideIcons.map_pin_off,
            size: 28,
            color: AppColors.navOrange,
          ),
        ),
        title: Text(
          loc.gpsRequired,
          style: AppTypography.headlineMd,
          textAlign: TextAlign.center,
        ),
        content: Text(
          loc.gpsRequiredMessage,
          style: AppTypography.bodySm.copyWith(
            color: AppColors.onSurfaceVariant,
            height: 1.5,
          ),
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.deepNavy,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text(
                loc.ok,
                style: AppTypography.labelLg.copyWith(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    ).then((_) {
      _gpsDialogShowing = false;
      _lastGpsWarningDismissed = DateTime.now();
    });
  }

  // ─────────────────────────────────────────────────────
  // Error
  // ─────────────────────────────────────────────────────
  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ─────────────────────────────────────────────────────
  // Location
  // ─────────────────────────────────────────────────────
  Future<void> _initLocation() async {
    final gpsEnabled = await Geolocator.isLocationServiceEnabled();
    if (!gpsEnabled) {
      if (mounted) setState(() => _gpsEnabled = false);
      return;
    }
    final position = await LocationService.getCurrentPosition();
    if (position == null) return;
    if (!mounted) return;

    setState(() {
      _currentPosition = LatLng(position.latitude, position.longitude);
      _gpsEnabled = true;
    });
    _mapController.move(_currentPosition!, 15.0);

    _positionStream?.cancel();
    _positionStream = LocationService.getPositionStream().listen((position) {
      if (!mounted) return;
      setState(() {
        _currentPosition = LatLng(position.latitude, position.longitude);
      });
    });
  }

  // ─────────────────────────────────────────────────────
  // Navigation
  // ─────────────────────────────────────────────────────
  void _handleNavTap(BuildContext context, int index, String routeName) {
    if (index == 0) return;
    switch (routeName) {
      case '/wallet':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const WalletScreen()),
        );
        break;
      case '/vehicle':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const VehicleScreen()),
        );
        break;
      case '/profile':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ProfileScreen()),
        );
        break;
    }
  }

  // ─────────────────────────────────────────────────────
  // Date formatting — LOCALIZED (today / yesterday / month names)
  // ─────────────────────────────────────────────────────
  String _formatOrderDate(DateTime dt) {
    final loc = AppLocalizations.of(context);
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final orderDate = DateTime(local.year, local.month, local.day);

    String dayPrefix;
    if (orderDate == today) {
      dayPrefix = loc.today;
    } else if (orderDate == today.subtract(const Duration(days: 1))) {
      dayPrefix = loc.yesterday;
    } else {
      dayPrefix = '${loc.monthShort(local.month)} ${local.day}';
    }

    final hour = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$dayPrefix, $hour:$min';
  }

  // ═══════════════════════════════════════════════════════════
  // Build
  // ═══════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return MainLayout(
      currentRouteName: '/home',
      roleName: _roleName,
      backgroundColor: AppColors.background,
      onNavTap: (index, routeName) => _handleNavTap(context, index, routeName),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _onRefresh,
          color: AppColors.fleetGreen,
          backgroundColor: AppColors.surface,
          displacement: 40,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  16,
                  0,
                  16,
                  kNavBarTotalOverlayHeight,
                ),
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: AnimatedOpacity(
                    opacity: _showContent ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeOut,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        _buildAppBar(),
                        const SizedBox(height: 20),
                        _buildOnlineStatusCard(),
                        const SizedBox(height: 16),
                        _buildStatsRow(),
                        const SizedBox(height: 24),
                        _buildRecentActivityHeader(),
                        const SizedBox(height: 12),
                        _buildRecentActivityContent(),
                        const SizedBox(height: 20),
                        _buildMapSection(),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // APP BAR
  // ═══════════════════════════════════════════════════════════
  Widget _buildAppBar() {
    final loc = AppLocalizations.of(context);
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? loc.goodMorning
        : (hour < 17 ? loc.goodAfternoon : loc.goodEvening);

    // LOCALIZED fallback instead of the hardcoded 'Driver'.
    final displayName =
        _userFirstName.trim().isEmpty ? loc.driverDefault : _userFirstName;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.surfaceContainerHigh,
                border: Border.all(color: AppColors.outlineVariant, width: 1.5),
                image: const DecorationImage(
                  image: AssetImage('assets/images/default_avatar.webp'),
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  greeting,
                  style: AppTypography.bodySm.copyWith(
                    color: AppColors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
                Text(
                  displayName,
                  style: AppTypography.labelLg.copyWith(
                    fontSize: 16,
                    color: AppColors.onSurface,
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════
  // ONLINE STATUS CARD
  // ═══════════════════════════════════════════════════════════
  Widget _buildOnlineStatusCard() {
    final loc = AppLocalizations.of(context);
    final isBusy = _availabilityState == _AvailabilityState.busy;
    final isAvailable = _availabilityState == _AvailabilityState.available;

    final Color dotColor = isBusy
        ? AppColors.navOrange
        : (isAvailable ? AppColors.fleetGreen : AppColors.navOrange);

    final String title = isBusy
        ? loc.youreBusy
        : (isAvailable ? loc.youreAvailable : loc.youreOffline);

    final bool noVehicle = !isBusy && _hasVehicle == false;

    final String subtitle = isBusy
        ? loc.completeDeliveryFirst
        : noVehicle
            ? loc.noVehicleHint
            : (!_gpsEnabled
                ? loc.gpsDisabledAvailability
                : (isAvailable ? loc.readyForPickup : loc.noRideRequests));

    final bool switchIsOn = isBusy || isAvailable;
    final Color trackColor = isBusy
        ? AppColors.navOrange.withOpacity(0.35)
        : (isAvailable ? AppColors.fleetGreen : AppColors.outlineVariant);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant.withOpacity(0.5)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (context, child) {
              return Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dotColor,
                  boxShadow: [
                    BoxShadow(
                      color: dotColor.withOpacity(
                        0.4 * (_pulseAnimation.value - 1.0),
                      ),
                      blurRadius: 8 * (_pulseAnimation.value - 1.0),
                      spreadRadius: 4 * (_pulseAnimation.value - 1.0),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.labelLg.copyWith(
                    fontSize: 16,
                    color: AppColors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTypography.bodySm.copyWith(
                    color: (isBusy || noVehicle || !_gpsEnabled)
                        ? AppColors.navOrange
                        : AppColors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
                // Link row, only when busy + we have data
                if (isBusy && _activeOrderData != null) ...[
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: _goToActiveDelivery,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          loc.viewActiveDelivery,
                          style: AppTypography.labelMd.copyWith(
                            color: AppColors.navOrange,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          LucideIcons.arrow_right,
                          size: 14,
                          color: AppColors.navOrange,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          GestureDetector(
            onTap: isBusy ? null : _toggleAvailability,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 52,
              height: 30,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(15),
                color: trackColor,
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOut,
                alignment:
                    switchIsOn ? Alignment.centerRight : Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.2),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: _isToggling
                        ? Center(
                            child: SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: isAvailable
                                    ? AppColors.fleetGreen
                                    : AppColors.navOrange,
                              ),
                            ),
                          )
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // STATS ROW
  // ═══════════════════════════════════════════════════════════
  Widget _buildStatsRow() {
    final loc = AppLocalizations.of(context);
    return Row(
      children: [
        _buildStatCard(
          label: loc.totalTrips,
          value: '$_trips',
          hasStar: false,
          isLoading: _statsLoading,
        ),
        const SizedBox(width: 10),
        _buildStatCard(
          label: loc.avgRating,
          value: _rating > 0 ? _rating.toStringAsFixed(1) : '--',
          hasStar: _rating > 0,
          isLoading: _statsLoading,
        ),
      ],
    );
  }

  Widget _buildStatCard({
    required String label,
    required String value,
    required bool hasStar,
    required bool isLoading,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppColors.outlineVariant.withOpacity(0.4),
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: AppTypography.labelMd.copyWith(
                color: AppColors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            isLoading
                ? SizedBox(
                    height: 20,
                    width: 48,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Container(color: AppColors.surfaceContainer),
                    ),
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Text(
                          value,
                          style: AppTypography.headlineMd.copyWith(
                            fontSize: 18,
                            color: AppColors.onSurface,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (hasStar) ...[
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.star,
                          size: 16,
                          color: Color(0xFFFFB800),
                        ),
                      ],
                    ],
                  ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // RECENT ACTIVITY
  // ═══════════════════════════════════════════════════════════
  Widget _buildRecentActivityHeader() {
    final loc = AppLocalizations.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          loc.recentActivity,
          style: AppTypography.headlineMd.copyWith(fontSize: 18),
        ),
        if (_recentOrders.isNotEmpty)
          GestureDetector(
            onTap: () {},
            child: Text(
              loc.viewAll,
              style: AppTypography.labelLg.copyWith(
                color: AppColors.fleetGreen,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRecentActivityContent() {
    if (_ordersLoading) {
      return Column(
        children: [_buildActivitySkeleton(), _buildActivitySkeleton()],
      );
    }
    if (_recentOrders.isEmpty) {
      return _buildEmptyOrders();
    }
    return Column(
      children: _recentOrders.map((o) => _buildActivityCard(o)).toList(),
    );
  }

  Widget _buildEmptyOrders() {
    final loc = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.outlineVariant.withOpacity(0.3)),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                LucideIcons.package,
                size: 24,
                color: AppColors.outline,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              loc.noRecentDeliveries,
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityCard(_RecentOrderDisplay order) {
    final loc = AppLocalizations.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.outlineVariant.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          _locationRow(
            icon: LucideIcons.package,
            iconColor: AppColors.navOrange,
            label: loc.pickup,
            address: order.pickupAddress,
          ),
          const SizedBox(height: 10),
          _locationRow(
            icon: LucideIcons.map_pin,
            iconColor: AppColors.error,
            label: loc.delivery,
            address: order.dropoffAddress,
          ),
          const SizedBox(height: 12),
          Container(
            height: 1,
            color: AppColors.outlineVariant.withOpacity(0.3),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      LucideIcons.map,
                      size: 14,
                      color: AppColors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${order.distanceKm.toStringAsFixed(1)} km',
                      style: AppTypography.labelMd.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 3,
                      height: 3,
                      decoration: const BoxDecoration(
                        color: AppColors.outlineVariant,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        _formatOrderDate(order.createdAt),
                        style: AppTypography.labelMd.copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                CurrencyFormatter.formatCompact(order.price),
                style: AppTypography.labelLg.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.onSurface,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _locationRow({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String address,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: iconColor.withOpacity(0.1),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(icon, size: 14, color: iconColor),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTypography.labelMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                address,
                style: AppTypography.bodySm.copyWith(
                  fontWeight: FontWeight.w500,
                  color: AppColors.onSurface,
                ),
                softWrap: true,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActivitySkeleton() {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.outlineVariant.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 10,
                      width: 50,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 12,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 10,
                      width: 60,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 12,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 1,
            color: AppColors.outlineVariant.withOpacity(0.3),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                height: 12,
                width: 120,
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Container(
                height: 12,
                width: 90,
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // MAP SECTION
  // ═══════════════════════════════════════════════════════════
  Widget _buildMapSection() {
    final loc = AppLocalizations.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 220,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.outlineVariant.withOpacity(0.4)),
        ),
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter:
                    _currentPosition ?? const LatLng(3.8480, 11.5021),
                initialZoom: 15.0,
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.transitoo.driver',
                ),
                if (_currentPosition != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _currentPosition!,
                        width: 50,
                        height: 50,
                        child: _buildLocationMarker(),
                      ),
                    ],
                  ),
              ],
            ),
            Positioned(
              bottom: 12,
              right: 12,
              child: GestureDetector(
                onTap: _centerOnUser,
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.fleetGreen,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.2),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Icon(
                    LucideIcons.navigation,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
            ),
            if (!_gpsEnabled)
              Container(
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.85),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.map_pin_off,
                        size: 32,
                        color: AppColors.navOrange,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        loc.gpsIsDisabled,
                        style: AppTypography.labelLg.copyWith(
                          color: AppColors.navOrange,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (_currentPosition == null && _gpsEnabled)
              const Center(
                child: CircularProgressIndicator(
                  color: AppColors.deepNavy,
                  strokeWidth: 2,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocationMarker() {
    return Container(
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.fleetGreen.withOpacity(0.2),
      ),
      child: Center(
        child: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.fleetGreen,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [
              BoxShadow(
                color: AppColors.fleetGreen.withOpacity(0.4),
                blurRadius: 8,
                spreadRadius: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _centerOnUser() async {
    final gpsEnabled = await Geolocator.isLocationServiceEnabled();
    if (!gpsEnabled) {
      if (mounted) setState(() => _gpsEnabled = false);
      _showGpsWarningDialog();
      return;
    }
    final position = await LocationService.getCurrentPosition();
    if (position != null) {
      final latLng = LatLng(position.latitude, position.longitude);
      _mapController.move(latLng, 16.0);
      setState(() => _currentPosition = latLng);
    }
  }
}

// ═══════════════════════════════════════════════════════════
// NO VEHICLE ASSIGNED — blocking modal with automatic ping.
// Pings TDS immediately, then every 15 s. When a vehicle is
// assigned it pops with `true` → the toggle flow resumes.
// (Already fully localized — unchanged.)
// ═══════════════════════════════════════════════════════════
class _NoVehicleAssignedDialog extends StatefulWidget {
  final String driverId;
  const _NoVehicleAssignedDialog({required this.driverId});

  @override
  State<_NoVehicleAssignedDialog> createState() =>
      _NoVehicleAssignedDialogState();
}

class _NoVehicleAssignedDialogState extends State<_NoVehicleAssignedDialog> {
  static const Duration _pingInterval = Duration(seconds: 15);
  Timer? _timer;
  bool _checking = false;
  DateTime? _lastChecked;

  @override
  void initState() {
    super.initState();
    // Immediate first check (the gate may have used a stale cache),
    // then periodic pings while the dialog is open.
    WidgetsBinding.instance.addPostFrameCallback((_) => _ping());
    _timer = Timer.periodic(_pingInterval, (_) => _ping());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ping() async {
    if (_checking || !mounted) return;
    setState(() => _checking = true);
    final result = await VehicleService.checkAssignment(
      widget.driverId,
      forceRefresh: true,
    );
    if (!mounted) return;
    setState(() {
      _checking = false;
      _lastChecked = DateTime.now();
    });
    if (result != null && result.hasVehicle) {
      _timer?.cancel();
      Navigator.of(context).pop(true); // assigned → resume going online
    }
  }

  String _fmt(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}:'
      '${t.second.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.navOrange.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                LucideIcons.truck,
                size: 34,
                color: AppColors.navOrange,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              loc.noVehicleTitle,
              textAlign: TextAlign.center,
              style: AppTypography.headlineMd.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              loc.noVehicleMessage,
              textAlign: TextAlign.center,
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  _checking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.navOrange,
                          ),
                        )
                      : const Icon(
                          LucideIcons.clock,
                          size: 16,
                          color: AppColors.navOrange,
                        ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _checking
                          ? loc.noVehicleChecking
                          : _lastChecked == null
                              ? loc.noVehicleAutoCheck(_pingInterval.inSeconds)
                              : '${loc.noVehicleLastChecked(_fmt(_lastChecked!))}\n'
                                  '${loc.noVehicleAutoCheck(_pingInterval.inSeconds)}',
                      style: AppTypography.labelMd.copyWith(
                        color: AppColors.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _checking ? null : _ping,
                icon: const Icon(
                  LucideIcons.refresh_cw,
                  size: 16,
                  color: Colors.white,
                ),
                label: Text(
                  loc.checkNow,
                  style: AppTypography.labelLg.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.deepNavy,
                  disabledBackgroundColor: AppColors.outlineVariant,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(
                loc.close,
                style: AppTypography.labelLg.copyWith(color: AppColors.outline),
              ),
            ),
          ],
        ),
      ),
    );
  }
}