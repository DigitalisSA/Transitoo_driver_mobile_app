// lib/screens/profile_screen.dart
// Driver profile screen: user info, stats, settings, logout.
// Uses Lucide icons, live user data, smooth animations, MainLayout nav.
// KYC Verification tile with pulsing orange glow when documents are incomplete.
// Language switcher with auto-detect and manual toggle.
// Role-based KYC:
//   DRIVER_FREELANCE → TIAM (checkDriverApplicationKyc)
//   DRIVER           → TPS  (getDriverKycStatus)

import 'package:driver_app/core/l10n/app_localizations.dart';
import 'package:driver_app/core/services/kyc_service.dart';
import 'package:driver_app/core/services/language_service.dart';
import 'package:driver_app/core/widgets/bottom_nav_bar.dart';
import 'package:driver_app/screens/home_screen.dart';
import 'package:driver_app/screens/kyc_status_screen.dart';
import 'package:driver_app/screens/kyc_upload_screen.dart';
import 'package:driver_app/screens/vehicle_screen.dart';
import '../core/services/app_update_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../core/services/auth_service.dart';
import '../core/services/user_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../core/services/kyc_cache_service.dart';
import '../core/widgets/main_layout.dart';
import 'login_screen.dart';
import 'wallet_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with TickerProviderStateMixin {
  // User data
  String _firstName = 'Driver';
  String _lastName = '';
  String _email = '';
  String _phone = '';
  String _role = 'DRIVER';
  String _status = 'active';
  String _kycStatus = 'PENDING';
  String? _driverId;
  String? _authToken;

  final int _memberSince = 2024;

  bool _isLoading = true;

  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  // ── KYC glow ──
  bool _kycIncomplete = false;
  bool _kycChecking = false;
  late AnimationController _kycGlowController;
  late Animation<double> _kycGlowAnimation;

  @override
  void initState() {
    super.initState();
    print('[ProfileScreen] Initializing');

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOut,
    );

    // KYC glow animation (pulsing orange glow)
    _kycGlowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _kycGlowAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _kycGlowController, curve: Curves.easeInOut),
    );

    // Listen to language changes so the language tile updates live
    LanguageService.instance.localeNotifier.addListener(_onLanguageChanged);

    _loadUserData();
  }

  void _onLanguageChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadUserData() async {
    final firstName = await UserService.getFirstName();
    final lastName = await UserService.getLastName();
    final email = await UserService.getEmail();
    final phone = await UserService.getPhone();
    final user = await UserService.getUser();
    final token = await AuthService.getToken();
    final roleName =
        (await UserService.getRoleName() ?? 'DRIVER').toUpperCase();

    if (!mounted) return;

    setState(() {
      _firstName = firstName ?? 'Driver';
      _lastName = lastName ?? '';
      _email = email ?? '';
      _phone = phone ?? '';
      _driverId = user?['id']?.toString();
      _authToken = token;
      _role = roleName;
      _isLoading = false;
    });

    _animationController.forward();
    print('[ProfileScreen] User loaded: $_firstName $_lastName | role: $_role');

    // Check KYC status for glow effect
    await _checkKycStatus();
  }

  // ─────────────────────────────────────────────────────
  // KYC status — CACHE FIRST (role-based)
  // APPROVED cached 24 h, PENDING/NOT_SUBMITTED 2 min.
  // forceRefresh=true bypasses the cache (after KYC screens).
  // ─────────────────────────────────────────────────────
  Future<void> _checkKycStatus({bool forceRefresh = false}) async {
    if (_driverId == null || _authToken == null) return;
    final isFreelance = _role == 'DRIVER_FREELANCE';

    // 1) Fresh cache → zero network this visit.
    if (!forceRefresh) {
      final cached = await KycCacheService.read(_driverId!, _role);
      if (!mounted) return;
      if (cached != null) {
        setState(() {
          _kycStatus = cached.status;
          _kycIncomplete = cached.status != 'APPROVED';
        });
        print('[ProfileScreen] KYC from cache: ${cached.status}');
        return;
      }
    }

    // 2) Network (role-based) — cache only CONFIRMED results.
    print(
      '[ProfileScreen] KYC network check via '
      '${isFreelance ? "TIAM" : "TPS"}',
    );
    try {
      if (isFreelance) {
        final result = await KycService.checkDriverApplicationKyc(
          driverId: _driverId!,
          token: _authToken!,
        );
        if (!mounted) return;
        if (result['success'] == true) {
          final complete = result['complete'] == true;
          final identityComplete = result['identityComplete'] == true;
          final submitted = result['submitted'] == true;
          final kycStatus =
              (complete && identityComplete)
                  ? 'APPROVED'
                  : submitted
                  ? 'PENDING'
                  : 'NOT_SUBMITTED';
          setState(() {
            _kycStatus = kycStatus;
            _kycIncomplete = kycStatus != 'APPROVED';
          });
          await KycCacheService.write(_driverId!, _role, kycStatus);
        } else {
          setState(() {
            _kycStatus = 'PENDING';
            _kycIncomplete = true;
          });
        }
      } else {
        final result = await KycService.getDriverKycStatus(
          driverId: _driverId!,
          token: _authToken!,
        );
        if (!mounted) return;
        final kycStatus =
            (result['kycStatus'] as String? ?? 'PENDING').toUpperCase();
        setState(() {
          _kycStatus = kycStatus;
          _kycIncomplete = kycStatus != 'APPROVED';
        });
        if (result['success'] == true) {
          await KycCacheService.write(_driverId!, _role, kycStatus);
        }
      }
    } catch (e) {
      print('[ProfileScreen] KYC status check error: $e');
      if (mounted) {
        setState(() {
          _kycStatus = 'PENDING';
          _kycIncomplete = true;
        });
      }
    }
  }

  /// Navigate to KYC screen — cache-first routing, force refresh after.
  Future<void> _handleKycTap() async {
    final loc = AppLocalizations.of(context);
    if (_driverId == null || _authToken == null) {
      _showErrorSnackBar(loc.authRequired);
      return;
    }
    setState(() => _kycChecking = true);
    final isFreelance = _role == 'DRIVER_FREELANCE';

    try {
      // 1) Fresh cache → route WITHOUT any network call.
      final cached = await KycCacheService.read(_driverId!, _role);
      if (!mounted) return;

      if (cached != null) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder:
                (_) =>
                    cached.status == 'APPROVED'
                        ? KycStatusScreen(
                          driverId: _driverId!,
                          token: _authToken!,
                        )
                        : const KycUploadScreen(),
          ),
        );
      } else if (isFreelance) {
        // 2) TIAM check (unchanged logic) + cache write.
        final result = await KycService.checkDriverApplicationKyc(
          driverId: _driverId!,
          token: _authToken!,
        );
        if (!mounted) return;
        if (result['success'] == true) {
          final complete = result['complete'] == true;
          final identityComplete = result['identityComplete'] == true;
          final submitted = result['submitted'] == true;
          final kycStatus =
              (complete && identityComplete)
                  ? 'APPROVED'
                  : submitted
                  ? 'PENDING'
                  : 'NOT_SUBMITTED';
          await KycCacheService.write(_driverId!, _role, kycStatus);
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder:
                  (_) =>
                      kycStatus == 'APPROVED'
                          ? KycStatusScreen(
                            driverId: _driverId!,
                            token: _authToken!,
                          )
                          : const KycUploadScreen(),
            ),
          );
        } else {
          await Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const KycUploadScreen()));
        }
      } else {
        // 3) TPS check (unchanged logic) + cache write.
        final result = await KycService.getDriverKycStatus(
          driverId: _driverId!,
          token: _authToken!,
        );
        if (!mounted) return;
        if (result['success'] == true) {
          await KycCacheService.write(
            _driverId!,
            _role,
            (result['kycStatus'] as String? ?? 'PENDING').toUpperCase(),
          );
        }
        final hasDocuments = result['hasDocuments'] == true;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder:
                (_) =>
                    hasDocuments
                        ? KycStatusScreen(
                          driverId: _driverId!,
                          token: _authToken!,
                        )
                        : const KycUploadScreen(),
          ),
        );
      }
    } catch (e) {
      print('[ProfileScreen] KYC check error on tap: $e');
      if (!mounted) return;
      _showErrorSnackBar(loc.kycCheckFailed);
    } finally {
      if (mounted) setState(() => _kycChecking = false);
    }

    // Documents may have been submitted → force a fresh check.
    _checkKycStatus(forceRefresh: true);
  }

  @override
  void dispose() {
    _animationController.dispose();
    _kycGlowController.dispose();
    LanguageService.instance.localeNotifier.removeListener(_onLanguageChanged);
    print('[ProfileScreen] Disposed');
    super.dispose();
  }

  // ── Handle bottom nav navigation ──
  void _handleNavTap(BuildContext context, int index, String routeName) {
    if (routeName == '/profile') return;
    print('[ProfileScreen] Navigating to: $routeName');
    switch (routeName) {
      case '/home':
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()),
        );
        break;
      case '/wallet':
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const WalletScreen()));
        break;
      case '/vehicle':
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const VehicleScreen()));
        break;
    }
  }

  void _showComingSoon(BuildContext context, String feature) {
    final loc = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(loc.comingSoon(feature)),
        backgroundColor: AppColors.deepNavy,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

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

  // ── Logout handler ──
  Future<void> _handleLogout() async {
    final loc = AppLocalizations.of(context);
    print('[ProfileScreen] Logout initiated');

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              loc.signOutConfirmTitle,
              style: AppTypography.headlineMd.copyWith(fontSize: 20),
            ),
            content: Text(
              loc.signOutConfirmMessage,
              style: AppTypography.bodyMd,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(
                  loc.cancel,
                  style: AppTypography.labelLg.copyWith(
                    color: AppColors.outline,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(loc.signOut),
              ),
            ],
          ),
    );

    if (confirmed == true) {
      await AuthService.logout();
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      currentRouteName: '/profile', // <-- UPDATED
      roleName: _role,
      backgroundColor: AppColors.background,
      onNavTap: (index, routeName) => _handleNavTap(context, index, routeName),
      body:
          _isLoading
              ? const Center(
                child: CircularProgressIndicator(color: AppColors.deepNavy),
              )
              : SafeArea(
                child: FadeTransition(
                  opacity: _fadeAnimation,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      0,
                      16,
                      kNavBarTotalOverlayHeight,
                    ),
                    child: Column(
                      children: [
                        const SizedBox(height: 16),
                        _buildProfileHeader(),
                        const SizedBox(height: 24),
                        _buildAccountSection(),
                        const SizedBox(height: 16),
                        _buildPreferencesSection(),
                        const SizedBox(height: 16),
                        _buildSupportSection(),
                        const SizedBox(height: 24),
                        _buildLogoutButton(),
                        const SizedBox(height: 32),
                      ],
                    ),
                  ),
                ),
              ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // PROFILE HEADER
  // ═══════════════════════════════════════════════════════════
  Widget _buildProfileHeader() {
    final loc = AppLocalizations.of(context);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Stack(
            children: [
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.surfaceContainerHigh,
                  border: Border.all(color: AppColors.fleetGreen, width: 3),
                  image: const DecorationImage(
                    image: AssetImage('assets/images/default_avatar.webp'),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.fleetGreen,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(
                    LucideIcons.camera,
                    color: Colors.white,
                    size: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            '$_firstName $_lastName'.trim(),
            style: AppTypography.headlineLgMobile,
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.fleetGreen.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _role,
                  style: AppTypography.labelLg.copyWith(
                    color: AppColors.fleetGreen,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color:
                      _status == 'active'
                          ? AppColors.fleetGreen
                          : AppColors.error,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _status == 'active' ? loc.active : loc.inactive,
                style: AppTypography.bodySm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            loc.memberSince(_memberSince),
            style: AppTypography.bodySm.copyWith(color: AppColors.outline),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // ACCOUNT SECTION (KYC tile with glow)
  // ═══════════════════════════════════════════════════════════
  Widget _buildAccountSection() {
    final loc = AppLocalizations.of(context);

    return _buildSection(
      title: loc.account,
      children: [
        _buildListTile(
          icon: LucideIcons.user,
          iconColor: AppColors.deepNavy,
          title: loc.personalInformation,
          subtitle: '$_firstName $_lastName',
          onTap: () {
            print('[ProfileScreen] Personal info tapped');
            _showEditProfileSheet();
          },
        ),
        _buildListTile(
          icon: LucideIcons.mail,
          iconColor: AppColors.navOrange,
          title: loc.emailAddress,
          subtitle: _email.isNotEmpty ? _email : loc.notSet,
          onTap: () {},
        ),
        _buildListTile(
          icon: LucideIcons.phone,
          iconColor: AppColors.fleetGreen,
          title: loc.phoneNumber,
          subtitle: _phone.isNotEmpty ? _phone : loc.notSet,
          onTap: () {},
        ),
        _buildKycListTile(),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════
  // KYC LIST TILE (with pulsing orange glow when incomplete)
  // ═══════════════════════════════════════════════════════════
  Widget _buildKycListTile() {
    final loc = AppLocalizations.of(context);

    final bool isApproved = _kycStatus == 'APPROVED';
    final bool isNotSubmitted = _kycStatus == 'NOT_SUBMITTED';

    final Color statusColor = AppColors.navOrange;
    final Color finalStatusColor =
        isApproved ? AppColors.fleetGreen : statusColor;

    final String statusText =
        isApproved
            ? loc.kycVerified
            : (isNotSubmitted ? loc.kycNotSubmitted : loc.kycUnderReview);

    final String badgeText =
        isApproved
            ? loc.kycDone
            : (isNotSubmitted ? loc.kycAction : loc.kycPending);

    return AnimatedBuilder(
      animation: _kycGlowAnimation,
      builder: (context, child) {
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            boxShadow:
                _kycIncomplete
                    ? [
                      BoxShadow(
                        color: AppColors.navOrange.withOpacity(
                          0.08 + 0.14 * _kycGlowAnimation.value,
                        ),
                        blurRadius: 6 + 10 * _kycGlowAnimation.value,
                        spreadRadius: 1 + 3 * _kycGlowAnimation.value,
                      ),
                    ]
                    : [],
          ),
          child: child,
        );
      },
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _kycChecking ? null : _handleKycTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        _kycIncomplete
                            ? AppColors.navOrange.withOpacity(0.12)
                            : AppColors.deepNavy.withOpacity(0.1),
                    border:
                        _kycIncomplete
                            ? Border.all(
                              color: AppColors.navOrange.withOpacity(0.4),
                              width: 1.5,
                            )
                            : null,
                  ),
                  child:
                      _kycChecking
                          ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: Padding(
                              padding: EdgeInsets.all(10),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.navOrange,
                              ),
                            ),
                          )
                          : Icon(
                            LucideIcons.shield,
                            color:
                                _kycIncomplete
                                    ? AppColors.navOrange
                                    : AppColors.deepNavy,
                            size: 20,
                          ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loc.kycVerification,
                        style: AppTypography.labelLg.copyWith(
                          fontSize: 15,
                          color: AppColors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        statusText,
                        style: AppTypography.bodySm.copyWith(
                          color:
                              _kycIncomplete
                                  ? AppColors.navOrange
                                  : AppColors.onSurfaceVariant,
                          fontSize: 12,
                          fontWeight:
                              _kycIncomplete
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: finalStatusColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    badgeText,
                    style: AppTypography.labelMd.copyWith(
                      color: finalStatusColor,
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  LucideIcons.chevron_right,
                  color:
                      _kycIncomplete ? AppColors.navOrange : AppColors.outline,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // PREFERENCES SECTION — language switcher
  // ═══════════════════════════════════════════════════════════
  Widget _buildPreferencesSection() {
    final loc = AppLocalizations.of(context);

    return _buildSection(
      title: loc.preferences,
      children: [
        _buildListTile(
          icon: LucideIcons.globe,
          iconColor: AppColors.fleetGreen,
          title: loc.language,
          subtitle: LanguageService.instance.currentLanguageName,
          onTap: _showLanguageSwitcherSheet,
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════
  // LANGUAGE SWITCHER BOTTOM SHEET
  // ═══════════════════════════════════════════════════════════
  void _showLanguageSwitcherSheet() {
    final loc = AppLocalizations.of(context);
    final currentCode = LanguageService.instance.currentLanguageCode;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          decoration: BoxDecoration(
            color: AppColors.surfaceContainerLowest,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),

              // Title
              Text(
                loc.selectLanguage,
                style: AppTypography.headlineMd.copyWith(fontSize: 18),
              ),
              const SizedBox(height: 20),

              // English option
              _buildLanguageOption(
                code: 'en',
                label: 'English',
                greeting: 'Hello',
                isSelected: currentCode == 'en',
                onTap: () => _selectLanguage(ctx, 'en'),
              ),
              const SizedBox(height: 10),

              // French option
              _buildLanguageOption(
                code: 'fr',
                label: 'Français',
                greeting: 'Bonjour',
                isSelected: currentCode == 'fr',
                onTap: () => _selectLanguage(ctx, 'fr'),
              ),

              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLanguageOption({
    required String code,
    required String label,
    required String greeting,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color:
              isSelected
                  ? AppColors.fleetGreen.withOpacity(0.08)
                  : AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color:
                isSelected
                    ? AppColors.fleetGreen.withOpacity(0.4)
                    : AppColors.outlineVariant.withOpacity(0.3),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color:
                    isSelected
                        ? AppColors.fleetGreen.withOpacity(0.12)
                        : AppColors.surfaceContainerHigh,
              ),
              child: Center(
                child: Text(
                  code == 'fr' ? 'FR' : 'EN',
                  style: AppTypography.labelLg.copyWith(
                    fontSize: 13,
                    color:
                        isSelected
                            ? AppColors.fleetGreen
                            : AppColors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AppTypography.labelLg.copyWith(
                      fontSize: 15,
                      color: AppColors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    greeting,
                    style: AppTypography.bodySm.copyWith(
                      color: AppColors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.fleetGreen,
                ),
                child: const Icon(
                  LucideIcons.check,
                  color: Colors.white,
                  size: 14,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectLanguage(
    BuildContext bottomSheetContext,
    String code,
  ) async {
    Navigator.of(bottomSheetContext).pop();

    await LanguageService.instance.setLanguage(code);

    if (!mounted) return;

    final loc = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(loc.languageChanged),
        backgroundColor: AppColors.fleetGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }
    
  // ═══════════════════════════════════════════════════════════
  // SUPPORT SECTION
  // ═══════════════════════════════════════════════════════════
  Widget _buildSupportSection() {
    final loc = AppLocalizations.of(context);
    return _buildSection(
      title: loc.support,
      children: [
        _buildListTile(
          icon: LucideIcons.badge_alert,
          iconColor: AppColors.navOrange,
          title: loc.helpCenter,
          onTap: () {},
        ),
        _buildListTile(
          icon: LucideIcons.message_square,
          iconColor: AppColors.deepNavy,
          title: loc.contactSupport,
          onTap: () {},
        ),
        _buildListTile(
          icon: LucideIcons.file_text,
          iconColor: AppColors.fleetGreen,
          title: loc.termsOfService,
          onTap: () {},
        ),
        _buildListTile(
          icon: LucideIcons.lock,
          iconColor: AppColors.fleetGreen,
          title: loc.privacyPolicy,
          onTap: () {},
        ),
        // ── NEW: manual self-update check (always fresh, always prompts) ──
        _buildListTile(
          icon: LucideIcons.refresh_cw,
          iconColor: AppColors.deepNavy,
          title: loc.updateCheck,
          subtitle: 'v${AppUpdateService.instance.currentVersion}',
          onTap: () async {
            final found = await AppUpdateService.instance.checkAndPromptNow();
            if (!found && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(loc.updateUpToDate),
                  backgroundColor: AppColors.fleetGreen,
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  duration: const Duration(seconds: 2),
                ),
              );
            }
          },
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════
  // LOGOUT BUTTON
  // ═══════════════════════════════════════════════════════════
  Widget _buildLogoutButton() {
    final loc = AppLocalizations.of(context);

    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton.icon(
        onPressed: _handleLogout,
        icon: const Icon(LucideIcons.log_out, color: Colors.white),
        label: Text(
          loc.signOut,
          style: AppTypography.labelLg.copyWith(
            color: Colors.white,
            fontSize: 16,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.error,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // REUSABLE SECTION WRAPPER
  // ═══════════════════════════════════════════════════════════
  Widget _buildSection({
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              title,
              style: AppTypography.headlineMd.copyWith(fontSize: 16),
            ),
          ),
          ...children,
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // REUSABLE LIST TILE
  // ═══════════════════════════════════════════════════════════
  Widget _buildListTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    String? subtitle,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: iconColor.withOpacity(0.1),
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.labelLg.copyWith(
                      fontSize: 15,
                      color: AppColors.onSurface,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            trailing ??
                const Icon(
                  LucideIcons.chevron_right,
                  color: AppColors.outline,
                  size: 20,
                ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // EDIT PROFILE BOTTOM SHEET
  // ═══════════════════════════════════════════════════════════
  void _showEditProfileSheet() {
    final loc = AppLocalizations.of(context);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
            top: 24,
            left: 24,
            right: 24,
          ),
          decoration: BoxDecoration(
            color: AppColors.surfaceContainerLowest,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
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
              const SizedBox(height: 24),
              Text(loc.editProfile, style: AppTypography.headlineLgMobile),
              const SizedBox(height: 4),
              Text(
                loc.editProfileSubtitle,
                style: AppTypography.bodySm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              Text(loc.firstNameLabel(_firstName), style: AppTypography.bodyMd),
              const SizedBox(height: 12),
              Text(loc.lastNameLabel(_lastName), style: AppTypography.bodyMd),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.deepNavy,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(loc.close),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}
