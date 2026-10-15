// // lib/screens/home_screen.dart
// import 'dart:async';
// import 'package:driver_app/core/l10n/app_localizations.dart';
// import 'package:driver_app/core/services/background_location_service.dart';
// import 'package:driver_app/core/services/driver_service.dart';
// import 'package:driver_app/core/services/stats_service.dart';
// import 'package:driver_app/core/widgets/bottom_nav_bar.dart';
// import 'package:flutter/material.dart';
// import 'package:flutter_map/flutter_map.dart';
// import 'package:geolocator/geolocator.dart';
// import 'package:latlong2/latlong.dart';
// import 'package:flutter_lucide/flutter_lucide.dart';
// import '../core/services/auth_service.dart';
// import '../core/services/device_service.dart';
// import '../core/services/geocoding_service.dart';
// import '../core/services/location_service.dart';
// import '../core/services/order_service.dart';
// import '../core/services/user_service.dart';
// import '../core/theme/app_colors.dart';
// import '../core/theme/app_typography.dart';
// import '../core/utils/currency_formatter.dart';
// import '../core/widgets/main_layout.dart';
// import 'profile_screen.dart';
// import 'vehicle_screen.dart';

// // ═══════════════════════════════════════════════════════════
// // Recent Order Display Model
// // ═══════════════════════════════════════════════════════════
// class _RecentOrderDisplay {
//   final String orderId;
//   final double price;
//   final double distanceKm;
//   final int? durationMinutes;
//   final String status;
//   final DateTime createdAt;
//   final String pickupAddress;
//   final String dropoffAddress;

//   const _RecentOrderDisplay({
//     required this.orderId,
//     required this.price,
//     required this.distanceKm,
//     this.durationMinutes,
//     required this.status,
//     required this.createdAt,
//     required this.pickupAddress,
//     required this.dropoffAddress,
//   });
// }

// // ═══════════════════════════════════════════════════════════
// // Home Screen
// // ═══════════════════════════════════════════════════════════
// // lib/screens/home_screen.dart
// // ... existing imports ...

// class HomeScreen extends StatefulWidget {
//   const HomeScreen({super.key});

//   @override
//   State<HomeScreen> createState() => _HomeScreenState();
// }

// class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
//   // ── Client visibility (driver toggle) ──
//   bool _isAvailable = false;
//   bool _isToggling = false;

//   // ── Device tracking ──
//   bool _isTracking = false;

//   LatLng? _currentPosition;
//   final MapController _mapController = MapController();
//   StreamSubscription<Position>? _positionStream;

//   // User data
//   String _userFirstName = 'Driver';
//   String _userFullName = 'Driver';
//   String? _driverId;
//   String? _authToken;

//   // Animation controllers
//   late AnimationController _pulseController;
//   late Animation<double> _pulseAnimation;
//   bool _showContent = false;

//   // GPS monitoring
//   bool _gpsEnabled = true;
//   bool _gpsDialogShowing = false;
//   Timer? _gpsCheckTimer;
//   static const int _gpsCheckIntervalSeconds = 15;
//   static const int _gpsWarningCooldownSeconds = 30;
//   DateTime? _lastGpsWarningDismissed;

//   // Stats
//   int _trips = 0;
//   double _rating = 0.0;
//   bool _statsLoading = true;

//   // ── Recent orders (real data) ──
//   List<_RecentOrderDisplay> _recentOrders = [];
//   bool _ordersLoading = true;

//   @override
//   void initState() {
//     super.initState();
//     print('[HomeScreen] Initializing');

//     BackgroundLocationService.instance.configure();
//     _loadUserData();
//     _initLocation();
//     _startGpsMonitoring();

//     _pulseController = AnimationController(
//       vsync: this,
//       duration: const Duration(milliseconds: 1200),
//     )..repeat(reverse: true);

//     _pulseAnimation = Tween<double>(begin: 1.0, end: 1.5).animate(
//       CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
//     );

//     Future.delayed(const Duration(milliseconds: 150), () {
//       if (mounted) setState(() => _showContent = true);
//     });
//   }

//   @override
//   void dispose() {
//     _pulseController.dispose();
//     _positionStream?.cancel();
//     _gpsCheckTimer?.cancel();
//     _mapController.dispose();
//     super.dispose();
//   }

//   // ─────────────────────────────────────────────────────
//   // REFRESH HANDLER
//   // ─────────────────────────────────────────────────────

//   Future<void> _onRefresh() async {
//     print('[HomeScreen] Pull-to-refresh triggered');
//     await Future.wait([
//       _loadStats(),
//       _loadRecentOrders(),
//       _refreshLocation(),
//       _refreshAvailabilityState(),
//     ]);
//     // Small delay so the user sees the refresh complete
//     await Future.delayed(const Duration(milliseconds: 300));
//   }

//   Future<void> _refreshLocation() async {
//     final gpsEnabled = await Geolocator.isLocationServiceEnabled();
//     if (!gpsEnabled) {
//       if (mounted) setState(() => _gpsEnabled = false);
//       return;
//     }
//     final position = await LocationService.getCurrentPosition();
//     if (position != null && mounted) {
//       setState(() {
//         _currentPosition = LatLng(position.latitude, position.longitude);
//         _gpsEnabled = true;
//       });
//       _mapController.move(_currentPosition!, 15.0);
//     }
//   }

//   Future<void> _refreshAvailabilityState() async {
//     if (_driverId == null || _authToken == null) return;
//     try {
//       final wasAvailable =
//           await BackgroundLocationService.instance.getOnlineState();
//       if (mounted) setState(() => _isAvailable = wasAvailable);
//     } catch (e) {
//       print('[HomeScreen] _refreshAvailabilityState error: $e');
//     }
//   }

//   // ─────────────────────────────────────────────────────
//   // User data + auto-start device tracking
//   // ─────────────────────────────────────────────────────

//   Future<void> _loadUserData() async {
//     final fullName = await UserService.getFullName();
//     final firstName = await UserService.getFirstName();
//     final user = await UserService.getUser();
//     final token = await AuthService.getToken();

//     if (!mounted) return;

//     setState(() {
//       if (firstName != null && firstName.isNotEmpty) _userFirstName = firstName;
//       if (fullName != null && fullName.isNotEmpty) _userFullName = fullName;
//       _driverId = user?['id']?.toString();
//       _authToken = token;
//     });

//     await _loadStats();
//     _loadRecentOrders();

//     if (_driverId != null && _authToken != null) {
//       await _startDeviceTracking();
//     }

//     final wasAvailable =
//         await BackgroundLocationService.instance.getOnlineState();

//     if (wasAvailable && _driverId != null && _authToken != null) {
//       print('[HomeScreen] Restoring availability (AVAILABLE)');
//       await _setAvailability('AVAILABLE');
//     }
//   }

//   // ─────────────────────────────────────────────────────
//   // SYSTEM 1: Device Tracking
//   // ─────────────────────────────────────────────────────

//   Future<void> _startDeviceTracking() async {
//     if (_isTracking) return;

//     try {
//       final deviceInfo = await DeviceService.getDeviceInfo();
//       await BackgroundLocationService.instance.saveCredentials(
//         token: _authToken!,
//         driverId: _driverId!,
//         deviceInfo: deviceInfo,
//       );

//       await BackgroundLocationService.instance.start();

//       final heartbeatOk =
//           await BackgroundLocationService.instance.sendHeartbeat(
//         driverId: _driverId!,
//         token: _authToken!,
//         deviceInfo: deviceInfo ?? {},
//       );

//       if (heartbeatOk) {
//         setState(() => _isTracking = true);
//         print('[HomeScreen] Device tracking started — heartbeats active');
//       } else {
//         print('[HomeScreen] First heartbeat failed — will retry via bg service');
//         setState(() => _isTracking = true);
//       }
//     } catch (e) {
//       print('[HomeScreen] _startDeviceTracking error: $e');
//     }
//   }

//   // ─────────────────────────────────────────────────────
//   // SYSTEM 2: Client Visibility
//   // ─────────────────────────────────────────────────────

//   Future<void> _setAvailability(String status) async {
//     if (_driverId == null || _authToken == null) return;
//     final loc = AppLocalizations.of(context);

//     try {
//       final result = await DriverService.updateAvailabilityStatus(
//         driverId: _driverId!,
//         token: _authToken!,
//         availabilityStatus: status,
//       );

//       if (result['success'] == true) {
//         final isNow = status == 'AVAILABLE';
//         setState(() => _isAvailable = isNow);
//         await BackgroundLocationService.instance.setOnlineState(isNow);
//         print('[HomeScreen] Availability set to $status');
//       } else {
//         print('[HomeScreen] Availability failed: ${result['message']}');
//         _showErrorSnackBar(loc.backendMessage(result['message']));
//       }
//     } catch (e) {
//       print('[HomeScreen] _setAvailability error: $e');
//       _showErrorSnackBar(loc.connectionError);
//     }
//   }

//   // ─────────────────────────────────────────────────────
//   // Toggle handler
//   // ─────────────────────────────────────────────────────

//   Future<void> _toggleAvailability() async {
//     if (_isToggling || _driverId == null || _authToken == null) return;
//     final loc = AppLocalizations.of(context);

//     final goingAvailable = !_isAvailable;

//     if (goingAvailable) {
//       final gpsEnabled = await Geolocator.isLocationServiceEnabled();
//       if (!gpsEnabled) {
//         if (mounted) setState(() => _gpsEnabled = false);
//         _showGpsWarningDialog();
//         return;
//       }
//     }

//     setState(() => _isToggling = true);

//     try {
//       final status = goingAvailable ? 'AVAILABLE' : 'OFFLINE';
//       await _setAvailability(status);
//     } catch (e) {
//       print('[HomeScreen] Toggle error: $e');
//       _showErrorSnackBar(loc.errorGeneric);
//     } finally {
//       if (mounted) setState(() => _isToggling = false);
//     }
//   }

//   // ─────────────────────────────────────────────────────
//   // Stats
//   // ─────────────────────────────────────────────────────

//   Future<void> _loadStats() async {
//     if (_driverId == null || _authToken == null) {
//       if (mounted) setState(() => _statsLoading = false);
//       return;
//     }

//     setState(() => _statsLoading = true);

//     try {
//       final results = await Future.wait([
//         StatsService.getTripCount(
//             driverId: _driverId!, token: _authToken!),
//         StatsService.getAverageRating(
//             driverId: _driverId!, token: _authToken!),
//       ]);

//       if (!mounted) return;

//       setState(() {
//         _trips = results[0] as int;
//         _rating = (results[1] as double?) ?? 0.0;
//         _statsLoading = false;
//       });
//     } catch (e) {
//       print('[HomeScreen] _loadStats error: $e');
//       if (mounted) setState(() => _statsLoading = false);
//     }
//   }

//   // ─────────────────────────────────────────────────────
//   // Recent Orders (real API data)
//   // ─────────────────────────────────────────────────────

//   Future<void> _loadRecentOrders() async {
//     if (_driverId == null || _authToken == null) {
//       if (mounted) setState(() => _ordersLoading = false);
//       return;
//     }

//     setState(() => _ordersLoading = true);

//     try {
//       final result = await OrderService.getOrders(token: _authToken!);

//       if (!mounted) return;

//       if (result['success'] != true || result['data'] == null) {
//         setState(() => _ordersLoading = false);
//         return;
//       }

//       final allOrders = (result['data'] as List)
//           .map((e) => e as Map<String, dynamic>)
//           .toList();

//       // Filter: only orders assigned to this driver
//       final driverOrders = allOrders
//           .where((o) => o['driverId']?.toString() == _driverId)
//           .toList();

//       // Sort by createdAt descending
//       driverOrders.sort((a, b) {
//         final aDate =
//             DateTime.tryParse(a['createdAt']?.toString() ?? '') ??
//                 DateTime(0);
//         final bDate =
//             DateTime.tryParse(b['createdAt']?.toString() ?? '') ??
//                 DateTime(0);
//         return bDate.compareTo(aDate);
//       });

//       // Take 2 most recent
//       final recent = driverOrders.take(2).toList();

//       // Geocode pickup & dropoff addresses for each order
//       final displayOrders = <_RecentOrderDisplay>[];
//       for (final order in recent) {
//         final pLat = _parseDouble(order['pickupLat']);
//         final pLng = _parseDouble(order['pickupLng']);
//         final dLat = _parseDouble(order['dropoffLat']);
//         final dLng = _parseDouble(order['dropoffLng']);

//         String pickupAddr = 'Pickup location';
//         String dropoffAddr = 'Drop-off location';

//         if (pLat != null && pLng != null) {
//           pickupAddr = await GeocodingService.reverseGeocode(pLat, pLng);
//         }
//         if (!mounted) return;
//         if (dLat != null && dLng != null) {
//           dropoffAddr = await GeocodingService.reverseGeocode(dLat, dLng);
//         }
//         if (!mounted) return;

//         displayOrders.add(_RecentOrderDisplay(
//           orderId: order['id']?.toString() ?? '',
//           price: _parseDouble(order['price']) ?? 0,
//           distanceKm: _parseDouble(order['distanceKm']) ?? 0,
//           durationMinutes:
//               _parseDouble(order['durationMinutes'])?.round(),
//           status: order['status']?.toString() ?? '',
//           createdAt:
//               DateTime.tryParse(order['createdAt']?.toString() ?? '') ??
//                   DateTime.now(),
//           pickupAddress: pickupAddr,
//           dropoffAddress: dropoffAddr,
//         ));
//       }

//       if (!mounted) return;
//       setState(() {
//         _recentOrders = displayOrders;
//         _ordersLoading = false;
//       });
//     } catch (e) {
//       print('[HomeScreen] _loadRecentOrders error: $e');
//       if (mounted) setState(() => _ordersLoading = false);
//     }
//   }

//   static double? _parseDouble(dynamic v) {
//     if (v == null) return null;
//     if (v is double) return v;
//     if (v is int) return v.toDouble();
//     if (v is String) return double.tryParse(v);
//     return null;
//   }

//   // ─────────────────────────────────────────────────────
//   // GPS monitoring
//   // ─────────────────────────────────────────────────────

//   void _startGpsMonitoring() {
//     _checkGpsStatus();
//     _gpsCheckTimer = Timer.periodic(
//       const Duration(seconds: _gpsCheckIntervalSeconds),
//       (_) => _checkGpsStatus(),
//     );
//   }

//   Future<void> _checkGpsStatus() async {
//     try {
//       final enabled = await Geolocator.isLocationServiceEnabled();
//       if (!mounted) return;

//       final wasEnabled = _gpsEnabled;
//       setState(() => _gpsEnabled = enabled);

//       if (!enabled) {
//         if (!_gpsDialogShowing) {
//           final now = DateTime.now();
//           final canShow = _lastGpsWarningDismissed == null ||
//               now.difference(_lastGpsWarningDismissed!).inSeconds >=
//                   _gpsWarningCooldownSeconds;

//           if (canShow) _showGpsWarningDialog();
//         }
//       } else if (!wasEnabled) {
//         print('[HomeScreen] GPS re-enabled');
//         _initLocation();

//         if (_isTracking && _driverId != null && _authToken != null) {
//           await BackgroundLocationService.instance.start();
//         }
//       }
//     } catch (e) {
//       print('[HomeScreen] GPS check error: $e');
//     }
//   }

//   void _showGpsWarningDialog() {
//     final loc = AppLocalizations.of(context);
//     _gpsDialogShowing = true;

//     showDialog(
//       context: context,
//       barrierDismissible: false,
//       builder: (ctx) => AlertDialog(
//         shape: RoundedRectangleBorder(
//           borderRadius: BorderRadius.circular(20),
//         ),
//         icon: Container(
//           width: 56,
//           height: 56,
//           decoration: BoxDecoration(
//             color: AppColors.navOrange.withOpacity(0.12),
//             shape: BoxShape.circle,
//           ),
//           child: const Icon(
//             LucideIcons.map_pin_off,
//             size: 28,
//             color: AppColors.navOrange,
//           ),
//         ),
//         title: Text(
//           loc.gpsRequired,
//           style: AppTypography.headlineMd,
//           textAlign: TextAlign.center,
//         ),
//         content: Text(
//           loc.gpsRequiredMessage,
//           style: AppTypography.bodySm.copyWith(
//             color: AppColors.onSurfaceVariant,
//             height: 1.5,
//           ),
//           textAlign: TextAlign.center,
//         ),
//         actionsAlignment: MainAxisAlignment.center,
//         actions: [
//           SizedBox(
//             width: double.infinity,
//             child: ElevatedButton(
//               onPressed: () => Navigator.of(ctx).pop(),
//               style: ElevatedButton.styleFrom(
//                 backgroundColor: AppColors.deepNavy,
//                 foregroundColor: Colors.white,
//                 shape: RoundedRectangleBorder(
//                   borderRadius: BorderRadius.circular(14),
//                 ),
//                 padding: const EdgeInsets.symmetric(vertical: 14),
//               ),
//               child: Text(
//                 loc.ok,
//                 style: AppTypography.labelLg.copyWith(color: Colors.white),
//               ),
//             ),
//           ),
//         ],
//       ),
//     ).then((_) {
//       _gpsDialogShowing = false;
//       _lastGpsWarningDismissed = DateTime.now();
//     });
//   }

//   // ─────────────────────────────────────────────────────
//   // Error
//   // ─────────────────────────────────────────────────────

//   void _showErrorSnackBar(String message) {
//     ScaffoldMessenger.of(context).showSnackBar(
//       SnackBar(
//         content: Text(message),
//         backgroundColor: Colors.red.shade700,
//         behavior: SnackBarBehavior.floating,
//         shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
//         duration: const Duration(seconds: 3),
//       ),
//     );
//   }

//   // ─────────────────────────────────────────────────────
//   // Location
//   // ─────────────────────────────────────────────────────

//   Future<void> _initLocation() async {
//     final gpsEnabled = await Geolocator.isLocationServiceEnabled();
//     if (!gpsEnabled) {
//       if (mounted) setState(() => _gpsEnabled = false);
//       return;
//     }

//     final position = await LocationService.getCurrentPosition();
//     if (position == null) return;
//     if (!mounted) return;

//     setState(() {
//       _currentPosition = LatLng(position.latitude, position.longitude);
//       _gpsEnabled = true;
//     });

//     _mapController.move(_currentPosition!, 15.0);

//     _positionStream?.cancel();
//     _positionStream = LocationService.getPositionStream().listen((position) {
//       if (!mounted) return;
//       setState(() {
//         _currentPosition = LatLng(position.latitude, position.longitude);
//       });
//     });
//   }

//   // ─────────────────────────────────────────────────────
//   // Navigation
//   // ─────────────────────────────────────────────────────

//   void _handleNavTap(BuildContext context, int index, String routeName) {
//     if (index == 0) return;
//     final loc = AppLocalizations.of(context);

//     switch (routeName) {
//       // case '/trips':
//       //   _showComingSoon(context, 'Trips');
//       //   break;
//       case '/vehicle':
//         Navigator.of(context)
//             .push(MaterialPageRoute(builder: (_) => const VehicleScreen()));
//         break;
//       case '/profile':
//         Navigator.of(context)
//             .push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
//         break;
//     }
//   }

//   void _showComingSoon(BuildContext context, String feature) {
//     final loc = AppLocalizations.of(context);
//     ScaffoldMessenger.of(context).showSnackBar(
//       SnackBar(
//         content: Text(loc.comingSoon(feature)),
//         backgroundColor: AppColors.deepNavy,
//         behavior: SnackBarBehavior.floating,
//         shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
//         duration: const Duration(seconds: 2),
//       ),
//     );
//   }

//   // ─────────────────────────────────────────────────────
//   // Date formatting
//   // ─────────────────────────────────────────────────────

//   String _formatOrderDate(DateTime dt) {
//     final local = dt.toLocal();
//     final now = DateTime.now();
//     final today = DateTime(now.year, now.month, now.day);
//     final orderDate = DateTime(local.year, local.month, local.day);

//     String dayPrefix;
//     if (orderDate == today) {
//       dayPrefix = 'Today';
//     } else if (orderDate == today.subtract(const Duration(days: 1))) {
//       dayPrefix = 'Yesterday';
//     } else {
//       const months = [
//         'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
//         'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
//       ];
//       dayPrefix = '${months[local.month - 1]} ${local.day}';
//     }

//     final hour = local.hour.toString().padLeft(2, '0');
//     final min = local.minute.toString().padLeft(2, '0');
//     return '$dayPrefix, $hour:$min';
//   }

//   // ═══════════════════════════════════════════════════════════
//   // Build
//   // ═══════════════════════════════════════════════════════════

//   @override
//   Widget build(BuildContext context) {
//     return MainLayout(
//       currentNavIndex: 0,
//       backgroundColor: AppColors.background,
//       onNavTap: (index, routeName) => _handleNavTap(context, index, routeName),
//       body: SafeArea(
//         child: RefreshIndicator(
//           onRefresh: _onRefresh,
//           color: AppColors.fleetGreen,
//           backgroundColor: AppColors.surface,
//           displacement: 40,
//           child: SingleChildScrollView(
//             padding: const EdgeInsets.fromLTRB(16, 0, 16, kNavBarTotalOverlayHeight),
//             physics: const AlwaysScrollableScrollPhysics(),
//             child: AnimatedOpacity(
//               opacity: _showContent ? 1.0 : 0.0,
//               duration: const Duration(milliseconds: 600),
//               curve: Curves.easeOut,
//               child: Column(
//                 crossAxisAlignment: CrossAxisAlignment.start,
//                 children: [
//                   const SizedBox(height: 8),
//                   _buildAppBar(),
//                   const SizedBox(height: 20),
//                   _buildOnlineStatusCard(),
//                   const SizedBox(height: 16),
//                   _buildStatsRow(),
//                   const SizedBox(height: 24),
//                   _buildRecentActivityHeader(),
//                   const SizedBox(height: 12),
//                   _buildRecentActivityContent(),
//                   const SizedBox(height: 20),
//                   _buildMapSection(),
//                 ],
//               ),
//             ),
//           ),
//         ),
//       ),
//     );
//   }

//   // ═══════════════════════════════════════════════════════════
//   // APP BAR
//   // ═══════════════════════════════════════════════════════════
//   Widget _buildAppBar() {
//     final loc = AppLocalizations.of(context);
//     final hour = DateTime.now().hour;
//     final greeting = hour < 12
//         ? loc.goodMorning
//         : (hour < 17 ? loc.goodAfternoon : loc.goodEvening);

//     return Row(
//       mainAxisAlignment: MainAxisAlignment.spaceBetween,
//       children: [
//         Row(
//           children: [
//             Container(
//               width: 44,
//               height: 44,
//               decoration: BoxDecoration(
//                 shape: BoxShape.circle,
//                 color: AppColors.surfaceContainerHigh,
//                 border: Border.all(
//                     color: AppColors.outlineVariant, width: 1.5),
//                 image: const DecorationImage(
//                   image: AssetImage('assets/images/default_avatar.webp'),
//                   fit: BoxFit.cover,
//                 ),
//               ),
//             ),
//             const SizedBox(width: 12),
//             Column(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 Text(
//                   greeting,
//                   style: AppTypography.bodySm.copyWith(
//                     color: AppColors.onSurfaceVariant,
//                     fontSize: 13,
//                   ),
//                 ),
//                 Text(
//                   _userFirstName,
//                   style: AppTypography.labelLg.copyWith(
//                     fontSize: 16,
//                     color: AppColors.onSurface,
//                   ),
//                 ),
//               ],
//             ),
//           ],
//         ),
//       ],
//     );
//   }

//   // ═══════════════════════════════════════════════════════════
//   // ONLINE STATUS CARD
//   // ═══════════════════════════════════════════════════════════
//   Widget _buildOnlineStatusCard() {
//     final loc = AppLocalizations.of(context);

//     return Container(
//       padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
//       decoration: BoxDecoration(
//         color: AppColors.surfaceContainerLowest,
//         borderRadius: BorderRadius.circular(16),
//         border:
//             Border.all(color: AppColors.outlineVariant.withOpacity(0.5)),
//         boxShadow: [
//           BoxShadow(
//             color: AppColors.primary.withOpacity(0.04),
//             blurRadius: 8,
//             offset: const Offset(0, 2),
//           ),
//         ],
//       ),
//       child: Row(
//         children: [
//           AnimatedBuilder(
//             animation: _pulseAnimation,
//             builder: (context, child) {
//               return Container(
//                 width: 12,
//                 height: 12,
//                 decoration: BoxDecoration(
//                   shape: BoxShape.circle,
//                   color: _isAvailable
//                       ? AppColors.fleetGreen
//                       : AppColors.navOrange,
//                   boxShadow: [
//                     BoxShadow(
//                       color: (_isAvailable
//                               ? AppColors.fleetGreen
//                               : AppColors.navOrange)
//                           .withOpacity(
//                               0.4 * (_pulseAnimation.value - 1.0)),
//                       blurRadius: 8 * (_pulseAnimation.value - 1.0),
//                       spreadRadius: 4 * (_pulseAnimation.value - 1.0),
//                     ),
//                   ],
//                 ),
//               );
//             },
//           ),
//           const SizedBox(width: 12),
//           Expanded(
//             child: Column(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 Text(
//                   _isAvailable
//                       ? loc.youreAvailable
//                       : loc.youreOffline,
//                   style: AppTypography.labelLg.copyWith(
//                     fontSize: 16,
//                     color: AppColors.onSurface,
//                   ),
//                 ),
//                 const SizedBox(height: 2),
//                 Text(
//                   !_gpsEnabled
//                       ? loc.gpsDisabledAvailability
//                       : _isAvailable
//                           ? loc.readyForPickup
//                           : loc.noRideRequests,
//                   style: AppTypography.bodySm.copyWith(
//                     color: !_gpsEnabled
//                         ? AppColors.navOrange
//                         : AppColors.onSurfaceVariant,
//                     fontSize: 13,
//                   ),
//                 ),
//               ],
//             ),
//           ),
//           GestureDetector(
//             onTap: _isToggling ? null : _toggleAvailability,
//             child: AnimatedContainer(
//               duration: const Duration(milliseconds: 300),
//               width: 52,
//               height: 30,
//               decoration: BoxDecoration(
//                 borderRadius: BorderRadius.circular(15),
//                 color: _isAvailable
//                     ? AppColors.fleetGreen
//                     : AppColors.outlineVariant,
//               ),
//               child: AnimatedAlign(
//                 duration: const Duration(milliseconds: 300),
//                 curve: Curves.easeInOut,
//                 alignment: _isAvailable
//                     ? Alignment.centerRight
//                     : Alignment.centerLeft,
//                 child: Padding(
//                   padding: const EdgeInsets.all(3),
//                   child: Container(
//                     width: 24,
//                     height: 24,
//                     decoration: BoxDecoration(
//                       shape: BoxShape.circle,
//                       color: Colors.white,
//                       boxShadow: [
//                         BoxShadow(
//                           color: Colors.black.withOpacity(0.2),
//                           blurRadius: 4,
//                           offset: const Offset(0, 1),
//                         ),
//                       ],
//                     ),
//                     child: _isToggling
//                         ? Center(
//                             child: SizedBox(
//                               width: 14,
//                               height: 14,
//                               child: CircularProgressIndicator(
//                                 strokeWidth: 2,
//                                 color: _isAvailable
//                                     ? AppColors.fleetGreen
//                                     : AppColors.navOrange,
//                               ),
//                             ),
//                           )
//                         : null,
//                   ),
//                 ),
//               ),
//             ),
//           ),
//         ],
//       ),
//     );
//   }

//   // ═══════════════════════════════════════════════════════════
//   // STATS ROW
//   // ═══════════════════════════════════════════════════════════
//   Widget _buildStatsRow() {
//     final loc = AppLocalizations.of(context);

//     return Row(
//       children: [
//         _buildStatCard(
//           label: loc.totalTrips,
//           value: '$_trips',
//           hasStar: false,
//           isLoading: _statsLoading,
//         ),
//         const SizedBox(width: 10),
//         _buildStatCard(
//           label: loc.avgRating,
//           value: _rating > 0 ? _rating.toStringAsFixed(1) : '--',
//           hasStar: _rating > 0,
//           isLoading: _statsLoading,
//         ),
//       ],
//     );
//   }

//   Widget _buildStatCard({
//     required String label,
//     required String value,
//     required bool hasStar,
//     required bool isLoading,
//   }) {
//     return Expanded(
//       child: Container(
//         padding:
//             const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
//         decoration: BoxDecoration(
//           color: AppColors.surfaceContainerLowest,
//           borderRadius: BorderRadius.circular(12),
//           border: Border.all(
//             color: AppColors.outlineVariant.withOpacity(0.4),
//             width: 1,
//           ),
//         ),
//         child: Column(
//           crossAxisAlignment: CrossAxisAlignment.start,
//           children: [
//             Text(
//               label,
//               style: AppTypography.labelMd.copyWith(
//                 color: AppColors.onSurfaceVariant,
//                 fontWeight: FontWeight.w600,
//                 letterSpacing: 0.5,
//               ),
//             ),
//             const SizedBox(height: 8),
//             isLoading
//                 ? SizedBox(
//                     height: 20,
//                     width: 48,
//                     child: ClipRRect(
//                       borderRadius: BorderRadius.circular(4),
//                       child:
//                           Container(color: AppColors.surfaceContainer),
//                     ),
//                   )
//                 : Row(
//                     children: [
//                       Expanded(
//                         child: Text(
//                           value,
//                           style: AppTypography.headlineMd.copyWith(
//                             fontSize: 18,
//                             color: AppColors.onSurface,
//                           ),
//                           overflow: TextOverflow.ellipsis,
//                         ),
//                       ),
//                       if (hasStar) ...[
//                         const SizedBox(width: 4),
//                         const Icon(Icons.star,
//                             size: 16, color: Color(0xFFFFB800)),
//                       ],
//                     ],
//                   ),
//           ],
//         ),
//       ),
//     );
//   }

//   // ═══════════════════════════════════════════════════════════
//   // RECENT ACTIVITY — real order data
//   // ═══════════════════════════════════════════════════════════

//   Widget _buildRecentActivityHeader() {
//     final loc = AppLocalizations.of(context);

//     return Row(
//       mainAxisAlignment: MainAxisAlignment.spaceBetween,
//       children: [
//         Text(
//           loc.recentActivity,
//           style: AppTypography.headlineMd.copyWith(fontSize: 18),
//         ),
//         if (_recentOrders.isNotEmpty)
//           GestureDetector(
//             onTap: () {},
//             child: Text(
//               loc.viewAll,
//               style: AppTypography.labelLg.copyWith(
//                 color: AppColors.fleetGreen,
//                 fontWeight: FontWeight.w600,
//               ),
//             ),
//           ),
//       ],
//     );
//   }

//   Widget _buildRecentActivityContent() {
//     if (_ordersLoading) {
//       return Column(
//         children: [
//           _buildActivitySkeleton(),
//           _buildActivitySkeleton(),
//         ],
//       );
//     }

//     if (_recentOrders.isEmpty) {
//       return _buildEmptyOrders();
//     }

//     return Column(
//       children:
//           _recentOrders.map((o) => _buildActivityCard(o)).toList(),
//     );
//   }

//   Widget _buildEmptyOrders() {
//     return Container(
//       padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
//       decoration: BoxDecoration(
//         color: AppColors.surfaceContainerLowest,
//         borderRadius: BorderRadius.circular(12),
//         border:
//             Border.all(color: AppColors.outlineVariant.withOpacity(0.3)),
//       ),
//       child: Center(
//         child: Column(
//           mainAxisSize: MainAxisSize.min,
//           children: [
//             Container(
//               width: 48,
//               height: 48,
//               decoration: BoxDecoration(
//                 color: AppColors.surfaceContainerLow,
//                 shape: BoxShape.circle,
//               ),
//               child: const Icon(
//                 LucideIcons.package,
//                 size: 24,
//                 color: AppColors.outline,
//               ),
//             ),
//             const SizedBox(height: 12),
//             Text(
//               'No recent deliveries',
//               style: AppTypography.bodySm.copyWith(
//                 color: AppColors.onSurfaceVariant,
//               ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }

//   Widget _buildActivityCard(_RecentOrderDisplay order) {
//     return Container(
//       margin: const EdgeInsets.only(bottom: 10),
//       padding: const EdgeInsets.all(16),
//       decoration: BoxDecoration(
//         color: AppColors.surfaceContainerLowest,
//         borderRadius: BorderRadius.circular(12),
//         border:
//             Border.all(color: AppColors.outlineVariant.withOpacity(0.3)),
//       ),
//       child: Column(
//         children: [
//           // ── Pickup row ──
//           _locationRow(
//             icon: LucideIcons.package,
//             iconColor: AppColors.navOrange,
//             label: 'Pickup',
//             address: order.pickupAddress,
//           ),
//           const SizedBox(height: 10),

//           // ── Drop-off row ──
//           _locationRow(
//             icon: LucideIcons.map_pin,
//             iconColor: AppColors.error,
//             label: 'Drop-off',
//             address: order.dropoffAddress,
//           ),
//           const SizedBox(height: 12),

//           // ── Divider ──
//           Container(
//             height: 1,
//             color: AppColors.outlineVariant.withOpacity(0.3),
//           ),
//           const SizedBox(height: 12),

//           // ── Distance · Date | Price ──
//           Row(
//             mainAxisAlignment: MainAxisAlignment.spaceBetween,
//             children: [
//               Flexible(
//                 child: Row(
//                   mainAxisSize: MainAxisSize.min,
//                   children: [
//                     const Icon(LucideIcons.map,
//                         size: 14, color: AppColors.onSurfaceVariant),
//                     const SizedBox(width: 6),
//                     Text(
//                       '${order.distanceKm.toStringAsFixed(1)} km',
//                       style: AppTypography.labelMd.copyWith(
//                         color: AppColors.onSurfaceVariant,
//                       ),
//                     ),
//                     const SizedBox(width: 10),
//                     Container(
//                       width: 3,
//                       height: 3,
//                       decoration: const BoxDecoration(
//                         color: AppColors.outlineVariant,
//                         shape: BoxShape.circle,
//                       ),
//                     ),
//                     const SizedBox(width: 10),
//                     Flexible(
//                       child: Text(
//                         _formatOrderDate(order.createdAt),
//                         style: AppTypography.labelMd.copyWith(
//                           color: AppColors.onSurfaceVariant,
//                         ),
//                         overflow: TextOverflow.ellipsis,
//                         maxLines: 1,
//                       ),
//                     ),
//                   ],
//                 ),
//               ),
//               const SizedBox(width: 12),
//               Text(
//                 CurrencyFormatter.formatCompact(order.price),
//                 style: AppTypography.labelLg.copyWith(
//                   fontWeight: FontWeight.w700,
//                   color: AppColors.onSurface,
//                 ),
//               ),
//             ],
//           ),
//         ],
//       ),
//     );
//   }

//   /// Location row used in the activity card
//   Widget _locationRow({
//     required IconData icon,
//     required Color iconColor,
//     required String label,
//     required String address,
//   }) {
//     return Row(
//       crossAxisAlignment: CrossAxisAlignment.start,
//       children: [
//         Container(
//           width: 28,
//           height: 28,
//           decoration: BoxDecoration(
//             color: iconColor.withOpacity(0.1),
//             borderRadius: BorderRadius.circular(7),
//           ),
//           child: Icon(icon, size: 14, color: iconColor),
//         ),
//         const SizedBox(width: 10),
//         Expanded(
//           child: Column(
//             crossAxisAlignment: CrossAxisAlignment.start,
//             children: [
//               Text(
//                 label,
//                 style: AppTypography.labelMd.copyWith(
//                   color: AppColors.onSurfaceVariant,
//                   fontSize: 11,
//                 ),
//               ),
//               const SizedBox(height: 2),
//               Text(
//                 address,
//                 style: AppTypography.bodySm.copyWith(
//                   fontWeight: FontWeight.w500,
//                   color: AppColors.onSurface,
//                 ),
//                 softWrap: true,
//                 maxLines: 2,
//                 overflow: TextOverflow.ellipsis,
//               ),
//             ],
//           ),
//         ),
//       ],
//     );
//   }

//   /// Skeleton placeholder while orders are loading
//   Widget _buildActivitySkeleton() {
//     return Container(
//       margin: const EdgeInsets.only(bottom: 10),
//       padding: const EdgeInsets.all(16),
//       decoration: BoxDecoration(
//         color: AppColors.surfaceContainerLowest,
//         borderRadius: BorderRadius.circular(12),
//         border:
//             Border.all(color: AppColors.outlineVariant.withOpacity(0.3)),
//       ),
//       child: Column(
//         crossAxisAlignment: CrossAxisAlignment.start,
//         children: [
//           // Pickup skeleton
//           Row(
//             children: [
//               Container(
//                 width: 28,
//                 height: 28,
//                 decoration: BoxDecoration(
//                   color: AppColors.surfaceContainer,
//                   borderRadius: BorderRadius.circular(7),
//                 ),
//               ),
//               const SizedBox(width: 10),
//               Expanded(
//                 child: Column(
//                   crossAxisAlignment: CrossAxisAlignment.start,
//                   children: [
//                     Container(
//                       height: 10,
//                       width: 50,
//                       decoration: BoxDecoration(
//                         color: AppColors.surfaceContainer,
//                         borderRadius: BorderRadius.circular(4),
//                       ),
//                     ),
//                     const SizedBox(height: 6),
//                     Container(
//                       height: 12,
//                       width: double.infinity,
//                       decoration: BoxDecoration(
//                         color: AppColors.surfaceContainer,
//                         borderRadius: BorderRadius.circular(4),
//                       ),
//                     ),
//                   ],
//                 ),
//               ),
//             ],
//           ),
//           const SizedBox(height: 10),

//           // Dropoff skeleton
//           Row(
//             children: [
//               Container(
//                 width: 28,
//                 height: 28,
//                 decoration: BoxDecoration(
//                   color: AppColors.surfaceContainer,
//                   borderRadius: BorderRadius.circular(7),
//                 ),
//               ),
//               const SizedBox(width: 10),
//               Expanded(
//                 child: Column(
//                   crossAxisAlignment: CrossAxisAlignment.start,
//                   children: [
//                     Container(
//                       height: 10,
//                       width: 60,
//                       decoration: BoxDecoration(
//                         color: AppColors.surfaceContainer,
//                         borderRadius: BorderRadius.circular(4),
//                       ),
//                     ),
//                     const SizedBox(height: 6),
//                     Container(
//                       height: 12,
//                       width: double.infinity,
//                       decoration: BoxDecoration(
//                         color: AppColors.surfaceContainer,
//                         borderRadius: BorderRadius.circular(4),
//                       ),
//                     ),
//                   ],
//                 ),
//               ),
//             ],
//           ),
//           const SizedBox(height: 12),

//           // Divider
//           Container(
//             height: 1,
//             color: AppColors.outlineVariant.withOpacity(0.3),
//           ),
//           const SizedBox(height: 12),

//           // Stats skeleton
//           Row(
//             mainAxisAlignment: MainAxisAlignment.spaceBetween,
//             children: [
//               Container(
//                 height: 12,
//                 width: 120,
//                 decoration: BoxDecoration(
//                   color: AppColors.surfaceContainer,
//                   borderRadius: BorderRadius.circular(4),
//                 ),
//               ),
//               Container(
//                 height: 12,
//                 width: 90,
//                 decoration: BoxDecoration(
//                   color: AppColors.surfaceContainer,
//                   borderRadius: BorderRadius.circular(4),
//                 ),
//               ),
//             ],
//           ),
//         ],
//       ),
//     );
//   }

//   // ═══════════════════════════════════════════════════════════
//   // MAP SECTION
//   // ═══════════════════════════════════════════════════════════
//   Widget _buildMapSection() {
//     final loc = AppLocalizations.of(context);

//     return ClipRRect(
//       borderRadius: BorderRadius.circular(16),
//       child: Container(
//         height: 220,
//         decoration: BoxDecoration(
//           borderRadius: BorderRadius.circular(16),
//           border: Border.all(
//               color: AppColors.outlineVariant.withOpacity(0.4)),
//         ),
//         child: Stack(
//           children: [
//             FlutterMap(
//               mapController: _mapController,
//               options: MapOptions(
//                 initialCenter:
//                     _currentPosition ?? const LatLng(3.8480, 11.5021),
//                 initialZoom: 15.0,
//               ),
//               children: [
//                 TileLayer(
//                   urlTemplate:
//                       'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
//                   userAgentPackageName: 'com.transitoo.driver',
//                 ),
//                 if (_currentPosition != null)
//                   MarkerLayer(
//                     markers: [
//                       Marker(
//                         point: _currentPosition!,
//                         width: 50,
//                         height: 50,
//                         child: _buildLocationMarker(),
//                       ),
//                     ],
//                   ),
//               ],
//             ),
//             Positioned(
//               bottom: 12,
//               right: 12,
//               child: GestureDetector(
//                 onTap: _centerOnUser,
//                 child: Container(
//                   width: 48,
//                   height: 48,
//                   decoration: BoxDecoration(
//                     shape: BoxShape.circle,
//                     color: AppColors.fleetGreen,
//                     boxShadow: [
//                       BoxShadow(
//                         color: Colors.black.withOpacity(0.2),
//                         blurRadius: 8,
//                         offset: const Offset(0, 2),
//                       ),
//                     ],
//                   ),
//                   child: const Icon(
//                     LucideIcons.navigation,
//                     color: Colors.white,
//                     size: 22,
//                   ),
//                 ),
//               ),
//             ),
//             if (!_gpsEnabled)
//               Container(
//                 decoration: BoxDecoration(
//                   color: Colors.white.withOpacity(0.85),
//                   borderRadius: BorderRadius.circular(16),
//                 ),
//                 child: Center(
//                   child: Column(
//                     mainAxisSize: MainAxisSize.min,
//                     children: [
//                       const Icon(
//                         LucideIcons.map_pin_off,
//                         size: 32,
//                         color: AppColors.navOrange,
//                       ),
//                       const SizedBox(height: 8),
//                       Text(
//                         loc.gpsIsDisabled,
//                         style: AppTypography.labelLg.copyWith(
//                           color: AppColors.navOrange,
//                         ),
//                       ),
//                     ],
//                   ),
//                 ),
//               ),
//             if (_currentPosition == null && _gpsEnabled)
//               const Center(
//                 child: CircularProgressIndicator(
//                   color: AppColors.deepNavy,
//                   strokeWidth: 2,
//                 ),
//               ),
//           ],
//         ),
//       ),
//     );
//   }

//   Widget _buildLocationMarker() {
//     return Container(
//       width: 50,
//       height: 50,
//       decoration: BoxDecoration(
//         shape: BoxShape.circle,
//         color: AppColors.fleetGreen.withOpacity(0.2),
//       ),
//       child: Center(
//         child: Container(
//           width: 20,
//           height: 20,
//           decoration: BoxDecoration(
//             shape: BoxShape.circle,
//             color: AppColors.fleetGreen,
//             border: Border.all(color: Colors.white, width: 3),
//             boxShadow: [
//               BoxShadow(
//                 color: AppColors.fleetGreen.withOpacity(0.4),
//                 blurRadius: 8,
//                 spreadRadius: 2,
//               ),
//             ],
//           ),
//         ),
//       ),
//     );
//   }

//   Future<void> _centerOnUser() async {
//     final gpsEnabled = await Geolocator.isLocationServiceEnabled();
//     if (!gpsEnabled) {
//       if (mounted) setState(() => _gpsEnabled = false);
//       _showGpsWarningDialog();
//       return;
//     }

//     final position = await LocationService.getCurrentPosition();
//     if (position != null) {
//       final latLng = LatLng(position.latitude, position.longitude);
//       _mapController.move(latLng, 16.0);
//       setState(() => _currentPosition = latLng);
//     }
//   }
// }
