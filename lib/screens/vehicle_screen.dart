// lib/screens/vehicle_screen.dart
// Driver vehicle screen: read-only view of the assigned vehicle.
// OPTIMIZED: Cache-first loading. Shows local data instantly, refreshes
//            in background only when cache is stale (>3 min) or on pull-to-refresh.
// Flow: 1) Load cache → 2) Conditionally fetch network → 3) Update UI.

import 'package:driver_app/core/widgets/bottom_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../core/models/vehicle_model.dart';
import '../core/services/auth_service.dart';
import '../core/services/user_service.dart';
import '../core/services/vehicle_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../core/widgets/main_layout.dart';
import '../core/widgets/vehicle/vehicle_document_tile.dart';
import '../core/widgets/vehicle/vehicle_empty_state.dart';
import '../core/widgets/vehicle/vehicle_error_state.dart';
import '../core/widgets/vehicle/vehicle_hero_card.dart';
import '../core/widgets/vehicle/vehicle_identity_card.dart';
import '../core/widgets/vehicle/vehicle_loading_skeleton.dart';
import '../core/widgets/vehicle/vehicle_photo_gallery.dart';
import '../core/widgets/vehicle/vehicle_specifications_grid.dart';
import 'home_screen.dart';
import 'profile_screen.dart';

class VehicleScreen extends StatefulWidget {
  const VehicleScreen({super.key});

  @override
  State<VehicleScreen> createState() => _VehicleScreenState();
}

class _VehicleScreenState extends State<VehicleScreen>
    with SingleTickerProviderStateMixin {
  VehicleModel? _vehicle;
  bool _isLoading = true;
  bool _hasError = false;
  String _errorMessage = '';
  bool _isRefreshing = false;

  // Cache staleness threshold
  static const Duration _cacheMaxAge = Duration(minutes: 3);

  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  // ─────────────────────────────────────────────────────
  // Lifecycle
  // ─────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    print('[VehicleScreen] Initializing');

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOut,
    );

    _loadVehicle(); // cache-first entry point
  }

  @override
  void dispose() {
    _animationController.dispose();
    print('[VehicleScreen] Disposed');
    super.dispose();
  }

  // ─────────────────────────────────────────────────────
  // Data loading: Cache-first, stale-while-revalidate
  // ─────────────────────────────────────────────────────

   // ─────────────────────────────────────────────────────
  // Data loading: Cache-first, scoped to current driver
  // ─────────────────────────────────────────────────────

  /// Entry point: cache only if it belongs to THIS driver, then network.
  Future<void> _loadVehicle() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    final user = await UserService.getUser();
    final driverId = user?['id']?.toString();

    print('[VehicleScreen] _loadVehicle driverId=$driverId');

    if (driverId == null || driverId.isEmpty) {
      print('[VehicleScreen] No driver_id — empty state');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _vehicle = null;
        });
      }
      return;
    }

    // 1. Load from cache ONLY for this driver
    final cached = await VehicleService.getCachedVehicle(driverId: driverId);
    final cacheAge = await VehicleService.getCacheAge();

    if (cached != null && mounted) {
      setState(() {
        _vehicle = cached;
        _isLoading = false;
      });
      _animationController.forward();
      print(
        '[VehicleScreen] Showing cache: id=${cached.id} '
        'name=${cached.displayName} age=${cacheAge?.inMinutes ?? 0}min',
      );
    }

    // 2. Network if missing or stale
    final bool cacheMissing = cached == null;
    final bool cacheStale = cacheAge == null || cacheAge > _cacheMaxAge;

    if (cacheMissing || cacheStale) {
      print('[VehicleScreen] Cache stale/missing — fetching network');
      await _fetchFromNetwork(driverId);
    } else {
      print('[VehicleScreen] Cache fresh for this driver — skip network');
    }
  }

  /// Always hits the backend. Validates assignment → vehicle for [driverId].
  Future<void> _fetchFromNetwork(String driverId) async {
    if (_vehicle == null) {
      setState(() => _isLoading = true);
    }
    _hasError = false;

    print('[VehicleScreen] Fetching assignments for driver: $driverId');

    // ── Step 1: assignments ──
    final assignmentResult =
        await VehicleService.getDriverAssignments(driverId);

    if (!mounted) return;

    if (assignmentResult['success'] != true) {
      _handleNetworkFailure(
        assignmentResult['message']?.toString() ??
            'Failed to load driver assignments',
      );
      return;
    }

    final body = assignmentResult['data'];
    if (body is! Map<String, dynamic>) {
      print('[VehicleScreen] Unexpected assignment body type: $body');
      await VehicleService.clearVehicleCache();
      if (mounted) {
        setState(() {
          _isLoading = false;
          _vehicle = null;
        });
      }
      return;
    }

    // ── FIX: robust vehicule_id extraction (handles list + object shapes) ──
    final vehiculeId = VehicleService.extractVehiculeId(body);

    if (vehiculeId == null) {
      print('[VehicleScreen] No active assignment for driver=$driverId');
      print('[VehicleScreen] Raw assignment body: $body');
      await VehicleService.clearVehicleCache();
      if (mounted) {
        setState(() {
          _isLoading = false;
          _vehicle = null;
        });
      }
      return;
    }

    print('[VehicleScreen] Assigned vehicule_id=$vehiculeId for driver=$driverId');

    // ── If cache shows a DIFFERENT vehicle id, drop it immediately ──
    if (_vehicle != null && _vehicle!.id != vehiculeId) {
      print(
        '[VehicleScreen] Cache vehicle id=${_vehicle!.id} != assigned '
        '$vehiculeId — clearing UI until network returns',
      );
      setState(() => _vehicle = null);
    }

    // ── Step 2: vehicle details ──
    final vehicleResult = await VehicleService.getVehicleById(
      vehiculeId,
      driverId: driverId,
    );

    if (!mounted) return;

    if (vehicleResult['success'] == true) {
      final vehicle = vehicleResult['data'] as VehicleModel?;
      setState(() {
        _vehicle = vehicle;
        _isLoading = false;
        _hasError = false;
      });
      _animationController.forward();
      print(
        '[VehicleScreen] Vehicle from network: id=${vehicle?.id} '
        'name=${vehicle?.displayName} plate=${vehicle?.immatriculation}',
      );
    } else {
      _handleNetworkFailure(
        vehicleResult['message']?.toString() ?? 'Failed to load vehicle',
      );
    }
  }

  /// Handles network errors: keep cache only if it is for this driver.
  void _handleNetworkFailure(String message) {
    if (_vehicle != null) {
      print('[VehicleScreen] Network error, keeping cached data: $message');
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                Icon(Icons.cloud_off, size: 18, color: Colors.white),
                SizedBox(width: 8),
                Expanded(child: Text('Offline mode — showing cached data')),
              ],
            ),
            backgroundColor: AppColors.deepNavy.withOpacity(0.9),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        );
      }
    } else {
      setState(() {
        _hasError = true;
        _errorMessage = message;
        _isLoading = false;
      });
      print('[VehicleScreen] Vehicle error: $_errorMessage');
    }
  }

  // ── Pull-to-refresh: always network ──
  Future<void> _onRefresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);

    final user = await UserService.getUser();
    final driverId = user?['id']?.toString();
    if (driverId != null && driverId.isNotEmpty) {
      await _fetchFromNetwork(driverId);
    }

    if (mounted) {
      setState(() => _isRefreshing = false);
    }
  }

  // ─────────────────────────────────────────────────────
  // Navigation
  // ─────────────────────────────────────────────────────

  void _handleNavTap(BuildContext context, int index, String routeName) {
    if (index == 1) return; // Already on vehicle

    print('[VehicleScreen] Navigating to: $routeName');

    switch (routeName) {
      case '/home':
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()),
        );
        break;
      case '/wallet':
        _showComingSoon(context, 'Wallet');
        break;
      case '/profile':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ProfileScreen()),
        );
        break;
    }
  }

  void _showComingSoon(BuildContext context, String feature) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$feature screen coming soon!'),
        backgroundColor: AppColors.deepNavy,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ─────────────────────────────────────────────────────
  // Build
  // ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      currentNavIndex: 1,
      backgroundColor: AppColors.background,
      onNavTap: (index, routeName) => _handleNavTap(context, index, routeName),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const SafeArea(child: VehicleLoadingSkeleton());
    }

    if (_hasError) {
      return SafeArea(
        child: VehicleErrorState(
          message: _errorMessage,
          onRetry: _loadVehicle,
        ),
      );
    }

    if (_vehicle == null) {
      return SafeArea(
        child: VehicleEmptyState(onRefresh: _loadVehicle),
      );
    }

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _onRefresh,
        color: AppColors.fleetGreen,
        backgroundColor: AppColors.surfaceContainerLowest,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, kNavBarTotalOverlayHeight),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 8),
                _buildHeader(),
                const SizedBox(height: 20),
                VehicleHeroCard(vehicle: _vehicle!),
                const SizedBox(height: 24),
                _buildSectionTitle('Identity'),
                const SizedBox(height: 12),
                VehicleIdentityCard(vehicle: _vehicle!),
                const SizedBox(height: 24),
                _buildSectionTitle('Specifications'),
                const SizedBox(height: 12),
                VehicleSpecificationsGrid(vehicle: _vehicle!),
                const SizedBox(height: 24),
                if (_vehicle!.documents.isNotEmpty) ...[
                  _buildSectionTitle('Documents'),
                  const SizedBox(height: 12),
                  _buildDocumentsList(),
                  const SizedBox(height: 24),
                ],
                if (_vehicle!.photos.isNotEmpty) ...[
                  _buildSectionTitle('Photos'),
                  const SizedBox(height: 12),
                  VehiclePhotoGallery(photos: _vehicle!.photos),
                  const SizedBox(height: 24),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // HEADER
  // ═══════════════════════════════════════════════════════════
  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'My Vehicle',
              style: AppTypography.headlineLgMobile,
            ),
            const SizedBox(height: 4),
            Text(
              'Your assigned vehicle details',
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.surfaceContainerLow,
          ),
          child: const Icon(
            LucideIcons.car,
            color: AppColors.onSurface,
            size: 20,
          ),
        ),
      ],
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: AppTypography.headlineMd.copyWith(fontSize: 18),
    );
  }

  Widget _buildDocumentsList() {
    return Column(
      children: _vehicle!.documents
          .map((doc) => VehicleDocumentTile(document: doc))
          .toList(),
    );
  }
}