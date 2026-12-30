// lib/screens/post_login_loading_screen.dart
// FULLY LOCALIZED: task labels resolve from AppLocalizations in
// didChangeDependencies (they were previously hardcoded French).
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../core/l10n/app_localizations.dart';
import '../core/models/driver_request.dart';
import '../core/services/access_control_service.dart';
import 'account_blocked_screen.dart';
import '../core/services/auth_service.dart';
import '../core/services/device_service.dart';
import '../core/services/driver_service.dart';
import '../core/services/kyc_service.dart';
import '../core/services/notification_service.dart';
import '../core/services/user_service.dart';
import '../core/services/vehicle_service.dart';
import '../core/services/wallet_service.dart';
import '../core/services/app_update_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import 'home_screen.dart';
import 'kyc_upload_screen.dart';
import 'wallet_onboarding_screen.dart';
import 'login_screen.dart';

enum _TaskState { pending, running, success, failed, skipped }

class _TaskItem {
  final String label;
  final IconData icon;
  _TaskState state;
  _TaskItem({required this.label, required this.icon})
    : state = _TaskState.pending;
}

class PostLoginLoadingScreen extends StatefulWidget {
  const PostLoginLoadingScreen({super.key});

  @override
  State<PostLoginLoadingScreen> createState() => _PostLoginLoadingScreenState();
}

class _PostLoginLoadingScreenState extends State<PostLoginLoadingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;

  // Built in didChangeDependencies with localized labels.
  List<_TaskItem> _tasks = [];

  String _statusTextKey = 'preparing';
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final loc = AppLocalizations.of(context);
      _tasks = [
        _TaskItem(label: loc.taskVehicleCheck, icon: LucideIcons.truck),
        _TaskItem(label: loc.taskKycCheck, icon: LucideIcons.shield_check),
        _TaskItem(label: loc.taskWalletCheck, icon: LucideIcons.wallet),
        _TaskItem(label: loc.taskNotifications, icon: LucideIcons.bell),
      ];
      _runPostLoginTasks();
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  String _resolveStatusText() {
    final loc = AppLocalizations.of(context);
    switch (_statusTextKey) {
      case 'preparing':
        return loc.preparingAccount;
      case 'notification':
        return loc.notificationConnecting;
      case 'done':
        return loc.allSet;
      default:
        return loc.preparingAccount;
    }
  }

  void _updateTask(int index, _TaskState state) {
    if (!mounted) return;
    setState(() => _tasks[index].state = state);
  }

  Future<void> _runPostLoginTasks() async {
    final token = await AuthService.getToken();
    final user = await UserService.getUser();
    final driverId = user?['id']?.toString();
    final roleName =
        (await UserService.getRoleName() ?? 'DRIVER').toUpperCase();
    final isFreelance = roleName == 'DRIVER_FREELANCE';

    if (token == null || driverId == null || !mounted) {
      _navigateToLogin();
      return;
    }
        // ── ACCESS GATE — account + device kill switch (same as client) ──
    // Runs right after login so a banned driver is blocked even on a
    // brand-new phone, before any vehicle/KYC/wallet work happens.
    final blocked = await AccessControlService.instance.onLogin();
    if (!mounted) return;
    if (blocked) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AccountBlockedScreen()),
        (route) => false,
      );
      return; // 🛑 HARD STOP
    }

    // ── TASK 1: Vehicle Assignment (HARD GATE) ──
    _updateTask(0, _TaskState.running);
    final assignment = await VehicleService.checkAssignment(driverId);
    if (!mounted) return;

    if (assignment == null) {
      _updateTask(0, _TaskState.failed);
    } else if (!assignment.hasVehicle) {
      _updateTask(0, _TaskState.failed);
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      _showNoVehicleModal();
      return; // 🛑 HARD STOP
    } else {
      _updateTask(0, _TaskState.success);
    }

    // ── TASK 2: KYC Status (HARD GATE) ──
    _updateTask(1, _TaskState.running);
    bool needsKyc = false;
    try {
      if (isFreelance) {
        final result = await KycService.checkDriverApplicationKyc(
          driverId: driverId,
          token: token,
        );
        needsKyc =
            !(result['success'] == true &&
                result['complete'] == true &&
                result['identityComplete'] == true);
      } else {
        final result = await KycService.checkKycStatus(
          driverId: driverId,
          token: token,
        );
        needsKyc =
            !(result['success'] == true && result['hasDocuments'] == true);
      }
    } catch (e) {
      needsKyc = true; // Fail-safe
    }
    if (!mounted) return;

    if (needsKyc) {
      _updateTask(1, _TaskState.failed);
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const KycUploadScreen()),
      );
      return; // 🛑 HARD STOP
    } else {
      _updateTask(1, _TaskState.success);
    }

    // ── TASK 3: Wallet Check (HARD GATE for DRIVER_FREELANCE ONLY) ──
    if (isFreelance) {
      _updateTask(2, _TaskState.running);
      final walletResult = await WalletService.checkWalletExists(
        ownerId: driverId,
        token: token,
      );
      if (!mounted) return;

      if (walletResult['success'] == false &&
          walletResult['notFound'] == true) {
        _updateTask(2, _TaskState.failed);
        await Future.delayed(const Duration(milliseconds: 500));
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const WalletOnboardingScreen()),
        );
        return; // 🛑 HARD STOP
      } else if (walletResult['success'] == true) {
        _updateTask(2, _TaskState.success);
      } else {
        _updateTask(2, _TaskState.failed); // Network error, proceed softly
      }
    } else {
      _updateTask(2, _TaskState.skipped); // Not applicable for regular DRIVER
    }

    // ── TASK 4: Notifications & Device (SOFT GATE) ──
    _updateTask(3, _TaskState.running);
    try {
      final deviceInfo = await DeviceService.getDeviceInfo();
      await DriverService.registerDevice(driverId: driverId, token: token);
      if (!mounted) return;

      NotificationService.instance.initialize(
        socketUrl: 'https://tnot.digitalissa.com',
        authToken: token,
        driverId: driverId,
        deviceInfo: deviceInfo,
        onAccept:
            (req) async => print('[POST_LOGIN] ACCEPTED: ${req.requestId}'),
        onDecline:
            (req) async => print('[POST_LOGIN] DECLINED: ${req.requestId}'),
      );
      _updateTask(3, _TaskState.success);
    } catch (e) {
      print('[POST_LOGIN] Device/Notification init failed: $e');
      _updateTask(3, _TaskState.failed);
    }

    // ── DONE ──
    if (!mounted) return;
    _statusTextKey = 'done';
    await Future.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    _navigateToHome();
  }

  void _navigateToHome() {
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));

    // Optional update sheet after landing (throttled — the splash's
    // force-check result is reused, no extra network call).
    AppUpdateService.instance.checkNow().then((info) {
      if (info != null) AppUpdateService.instance.maybePrompt();
    });
  }

  void _navigateToLogin() {
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  void _showNoVehicleModal() {
    final loc = AppLocalizations.of(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: AppColors.deepNavy.withOpacity(0.95),
      builder:
          (ctx) => Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 28,
              vertical: 24,
            ),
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
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await AuthService.logout();
                        _navigateToLogin();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.error,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        loc.signOut,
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
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: AppColors.surfaceContainerLowest,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 88,
                  height: 88,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 88,
                        height: 88,
                        child: CircularProgressIndicator(
                          strokeWidth: 4,
                          color: AppColors.deepNavy,
                          backgroundColor: AppColors.surfaceContainer,
                        ),
                      ),
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceContainerLowest,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.deepNavy.withOpacity(0.06),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: const Icon(
                          LucideIcons.truck,
                          size: 26,
                          color: AppColors.deepNavy,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 36),
                Text(
                  loc.settingUpAccount,
                  style: AppTypography.headlineMd,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Text(
                    _resolveStatusText(),
                    key: ValueKey(_statusTextKey),
                    style: AppTypography.bodySm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
