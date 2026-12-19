// lib/screens/vehicle_screen.dart
// Driver vehicle screen: read-only view of the assigned vehicle.
// OPTIMIZED: Cache-first loading (vehicle AND assignment).
//   1) Fresh vehicle cache → instant paint, ZERO network.
//   2) Stale/missing → cached assignment check (negative result cached
//      too, so unassigned drivers don't hit TDS on every visit).
//   3) Pull-to-refresh always forces both checks.
// FULLY LOCALIZED: header, sections, offline banner, error fallbacks.
import 'package:driver_app/core/widgets/bottom_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../core/l10n/app_localizations.dart';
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
import 'wallet_screen.dart';

class VehicleScreen extends StatefulWidget {
  const VehicleScreen({super.key});

  @override
  State<VehicleScreen> createState() => _VehicleScreenState();
}

class _VehicleScreenState extends State<VehicleScreen>
    with SingleTickerProviderStateMixin {
  VehicleModel? _vehicle;
  bool _isLoading = true;
  String? _roleName;
  bool _hasError = false;
  String _errorMessage = '';
  bool _isRefreshing = false;

  static const Duration _cacheMaxAge = Duration(minutes: 3);

  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _loadRole();
    print('[VehicleScreen] Initializing');
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOut,
    );
    _loadVehicle();
  }

  Future<void> _loadRole() async {
    _roleName = await UserService.getRoleName();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────
  // Data loading: Cache-first (vehicle + assignment)
  // ─────────────────────────────────────────────────────
  Future<void> _loadVehicle() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    final user = await UserService.getUser();
    final driverId = user?['id']?.toString();
    print('[VehicleScreen] _loadVehicle driverId=$driverId');

    if (driverId == null || driverId.isEmpty) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _vehicle = null;
        });
      }
      return;
    }

    // 1. Vehicle cache (driver-scoped)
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
        'age=${cacheAge?.inMinutes ?? 0}min',
      );
    }

    // 2. Fresh vehicle cache → ZERO network this visit.
    final cacheFresh =
        cached != null && cacheAge != null && cacheAge <= _cacheMaxAge;
    if (cacheFresh) {
      print('[VehicleScreen] Cache fresh — skipping network entirely');
      return;
    }

    // 3. Stale/missing → assignment check (itself cache-first).
    await _fetchFromNetwork(driverId);
  }

  /// Assignment check (cached unless [forceAssignment]) → vehicle fetch.
  Future<void> _fetchFromNetwork(
    String driverId, {
    bool forceAssignment = false,
  }) async {
    final loc = AppLocalizations.of(context);

    if (_vehicle == null) {
      setState(() => _isLoading = true);
    }
    _hasError = false;

    // ── Step 1: assignment (cache-first; negative cached too) ──
    final assignment = await VehicleService.checkAssignment(
      driverId,
      forceRefresh: forceAssignment,
    );
    if (!mounted) return;

    if (assignment == null) {
      // Backend unreachable AND nothing cached → connection error,
      // NOT "no vehicle".
      _handleNetworkFailure(loc.couldNotVerifyAssignment);
      return;
    }

    if (!assignment.hasVehicle) {
      print('[VehicleScreen] No assignment (cache=${assignment.fromCache})');
      await VehicleService.clearVehicleCache();
      if (mounted) {
        setState(() {
          _isLoading = false;
          _vehicle = null;
        });
      }
      return;
    }

    final vehiculeId = assignment.vehiculeId!;
    print('[VehicleScreen] Assigned vehicule_id=$vehiculeId');

    // Cache shows a DIFFERENT vehicle → drop it until the fetch returns.
    if (_vehicle != null && _vehicle!.id != vehiculeId) {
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
    } else {
      // backendMessage() translates known service/backend messages;
      // 'Failed to load vehicle' maps to the localized fallback.
      _handleNetworkFailure(
        loc.backendMessage(
          vehicleResult['message']?.toString() ?? 'Failed to load vehicle',
        ),
      );
    }
  }

  void _handleNetworkFailure(String message) {
    final loc = AppLocalizations.of(context);
    if (_vehicle != null) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.cloud_off, size: 18, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(child: Text(loc.offlineCachedData)),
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
    }
  }

  // ── Pull-to-refresh: force BOTH checks ──
  Future<void> _onRefresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);

    final user = await UserService.getUser();
    final driverId = user?['id']?.toString();
    if (driverId != null && driverId.isNotEmpty) {
      await _fetchFromNetwork(driverId, forceAssignment: true);
    }
    if (mounted) setState(() => _isRefreshing = false);
  }

  // ─────────────────────────────────────────────────────
  // Navigation (unchanged)
  // ─────────────────────────────────────────────────────
  void _handleNavTap(BuildContext context, int index, String routeName) {
    if (routeName == '/vehicle') return;
    switch (routeName) {
      case '/home':
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()),
        );
        break;
      case '/wallet':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const WalletScreen()),
        );
        break;
      case '/profile':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ProfileScreen()),
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      currentRouteName: '/vehicle',
      roleName: _roleName,
      backgroundColor: AppColors.background,
      onNavTap: (index, routeName) => _handleNavTap(context, index, routeName),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    final loc = AppLocalizations.of(context);

    if (_isLoading) {
      return const SafeArea(child: VehicleLoadingSkeleton());
    }
    if (_hasError) {
      return SafeArea(
        child: VehicleErrorState(message: _errorMessage, onRetry: _loadVehicle),
      );
    }
    if (_vehicle == null) {
      return SafeArea(child: VehicleEmptyState(onRefresh: _onRefresh));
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
            padding: const EdgeInsets.fromLTRB(
              16,
              0,
              16,
              kNavBarTotalOverlayHeight,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 8),
                _buildHeader(),
                const SizedBox(height: 20),
                VehicleHeroCard(vehicle: _vehicle!),
                const SizedBox(height: 24),
                _buildSectionTitle(loc.vehicleIdentity),
                const SizedBox(height: 12),
                VehicleIdentityCard(vehicle: _vehicle!),
                const SizedBox(height: 24),
                _buildSectionTitle(loc.vehicleSpecifications),
                const SizedBox(height: 12),
                VehicleSpecificationsGrid(vehicle: _vehicle!),
                const SizedBox(height: 24),
                if (_vehicle!.documents.isNotEmpty) ...[
                  _buildSectionTitle(loc.vehicleDocuments),
                  const SizedBox(height: 12),
                  _buildDocumentsList(),
                  const SizedBox(height: 24),
                ],
                if (_vehicle!.photos.isNotEmpty) ...[
                  _buildSectionTitle(loc.vehiclePhotos),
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

  Widget _buildHeader() {
    final loc = AppLocalizations.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loc.myVehicle, style: AppTypography.headlineLgMobile),
            const SizedBox(height: 4),
            Text(
              loc.assignedVehicleDetails,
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
    return Text(title, style: AppTypography.headlineMd.copyWith(fontSize: 18));
  }

  Widget _buildDocumentsList() {
    return Column(
      children: _vehicle!.documents
          .map((doc) => VehicleDocumentTile(document: doc))
          .toList(),
    );
  }
}