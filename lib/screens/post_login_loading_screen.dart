// lib/screens/post_login_loading_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../core/l10n/app_localizations.dart';
import '../core/models/driver_request.dart';
import '../core/services/auth_service.dart';
import '../core/services/device_service.dart';
import '../core/services/driver_service.dart';
import '../core/services/kyc_service.dart';
import '../core/services/notification_service.dart';
import '../core/services/user_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import 'home_screen.dart';
import 'kyc_upload_screen.dart';

enum _TaskState { pending, running, success, failed, skipped }

class _TaskItem {
  final String label;
  final String description;
  final IconData icon;
  _TaskState state;
  int attempts;

  _TaskItem({
    required this.label,
    required this.description,
    required this.icon,
  }) : state = _TaskState.pending,
       attempts = 0;
}

class PostLoginLoadingScreen extends StatefulWidget {
  const PostLoginLoadingScreen({super.key});

  @override
  State<PostLoginLoadingScreen> createState() => _PostLoginLoadingScreenState();
}

class _PostLoginLoadingScreenState extends State<PostLoginLoadingScreen>
    with SingleTickerProviderStateMixin {
  static const int _maxRetries = 3;
  static const Duration _retryDelay = Duration(seconds: 2);

  late final AnimationController _spinController;

  // Task list — labels/descriptions used internally and in the
  // (currently hidden) task-row UI. The visible status line is
  // localised separately via _statusTextKey.
  final List<_TaskItem> _tasks = [
    _TaskItem(
      label: 'Register Device',
      description: 'Connecting your device to the server',
      icon: LucideIcons.smartphone,
    ),
    _TaskItem(
      label: 'Verify KYC Status',
      description: 'Checking your verification documents',
      icon: LucideIcons.shield_check,
    ),
    _TaskItem(
      label: 'Connect Notifications',
      description: 'Enabling real-time request alerts',
      icon: LucideIcons.bell,
    ),
  ];

  // We store a key + optional parameter instead of a pre-rendered
  // string so that the text stays correct even after a locale change.
  String _statusTextKey = 'preparing';
  int _statusAttempt = 0;
  bool _hasNetworkIssues = false;

  bool _initialized = false;

  // ─────────────────────────────────────────────────────
  // Lifecycle — use didChangeDependencies so we have
  // access to AppLocalizations.of(context).
  // ─────────────────────────────────────────────────────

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
      _runPostLoginTasks();
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────
  // Resolve status text from key
  // ─────────────────────────────────────────────────────

  String _resolveStatusText() {
    final loc = AppLocalizations.of(context);
    switch (_statusTextKey) {
      case 'preparing':
        return loc.preparingAccount;
      case 'attempt':
        return loc.attemptOf(_statusAttempt, _maxRetries);
      case 'notification':
        return loc.notificationConnecting;
      case 'done':
        return loc.allSet;
      default:
        return loc.preparingAccount;
    }
  }

  // ─────────────────────────────────────────────────────
  // Retry wrapper
  // ─────────────────────────────────────────────────────

  Future<Map<String, dynamic>?> _retryTask({
    required Future<Map<String, dynamic>> Function() task,
    required int taskIndex,
  }) async {
    for (int attempt = 1; attempt <= _maxRetries; attempt++) {
      if (!mounted) return null;

      setState(() {
        _tasks[taskIndex].state = _TaskState.running;
        _tasks[taskIndex].attempts = attempt;
        _statusTextKey = 'attempt';
        _statusAttempt = attempt;
      });

      print(
        '[POST_LOGIN] "${_tasks[taskIndex].label}" attempt $attempt/$_maxRetries',
      );

      try {
        final result = await task();
        if (result['success'] == true) {
          if (!mounted) return null;
          setState(() => _tasks[taskIndex].state = _TaskState.success);
          print(
            '[POST_LOGIN] "${_tasks[taskIndex].label}" succeeded on attempt $attempt',
          );
          return result;
        }
        print(
          '[POST_LOGIN] "${_tasks[taskIndex].label}" attempt $attempt unsuccessful: ${result['message']}',
        );
      } catch (e) {
        print(
          '[POST_LOGIN] "${_tasks[taskIndex].label}" attempt $attempt error: $e',
        );
      }

      if (attempt < _maxRetries) await Future.delayed(_retryDelay);
    }

    if (!mounted) return null;
    setState(() {
      _tasks[taskIndex].state = _TaskState.failed;
      _hasNetworkIssues = true;
    });
    print(
      '[POST_LOGIN] "${_tasks[taskIndex].label}" FAILED after $_maxRetries attempts',
    );
    return null;
  }

  // ─────────────────────────────────────────────────────
  // Main task orchestration
  // ─────────────────────────────────────────────────────

  Future<void> _runPostLoginTasks() async {
    final token = await AuthService.getToken();
    final user = await UserService.getUser();
    final driverId = user?['id']?.toString();

    if (token == null || driverId == null || !mounted) {
      print('[POST_LOGIN] Missing token or driverId — skipping to home');
      _navigateToHome();
      return;
    }

    print('[POST_LOGIN] Starting tasks for driver: $driverId');

    // Task 1
    await _retryTask(
      task:
          () => DriverService.registerDevice(driverId: driverId, token: token),
      taskIndex: 0,
    );
    if (!mounted) return;

    // Task 2 — KYC check (role-based endpoint)
    // DRIVER_FREELANCE → TIAM only
    // DRIVER           → TPS only
    final roleName =
        (await UserService.getRoleName() ?? 'DRIVER').toUpperCase();
    final isFreelance = roleName == 'DRIVER_FREELANCE';

    print(
      '[POST_LOGIN] Role: $roleName → KYC via ${isFreelance ? "TIAM" : "TPS"}',
    );

    bool needsKyc = false;

    if (isFreelance) {
      // ── DRIVER_FREELANCE: TIAM endpoint only ──
      final tiamResult = await _retryTask(
        task:
            () => KycService.checkDriverApplicationKyc(
              driverId: driverId,
              token: token,
            ),
        taskIndex: 1,
      );
      if (!mounted) return;

      if (tiamResult != null && tiamResult['success'] == true) {
        final complete = tiamResult['complete'] == true;
        final identityComplete = tiamResult['identityComplete'] == true;
        needsKyc = !(complete && identityComplete);
        print(
          '[POST_LOGIN] TIAM KYC: complete=$complete, '
          'identity_complete=$identityComplete → needsKyc=$needsKyc',
        );
      } else {
        // TIAM failed after retries — require KYC
        needsKyc = true;
        print('[POST_LOGIN] TIAM KYC failed — defaulting to needsKyc=true');
      }
    } else {
      // ── DRIVER: TPS (profiler) endpoint only ──
      final kycResult = await _retryTask(
        task: () => KycService.checkKycStatus(driverId: driverId, token: token),
        taskIndex: 1,
      );
      if (!mounted) return;

      if (kycResult != null && kycResult['success'] == true) {
        final hasDocs = kycResult['hasDocuments'];
        needsKyc = hasDocs == false;
        print(
          '[POST_LOGIN] TPS KYC: hasDocuments=$hasDocs → needsKyc=$needsKyc',
        );
      } else {
        // TPS failed after retries — require KYC
        needsKyc = true;
        print('[POST_LOGIN] TPS KYC failed — defaulting to needsKyc=true');
      }
    }

    if (needsKyc) {
      print('[POST_LOGIN] KYC documents required — navigating to upload');
      setState(() => _tasks[2].state = _TaskState.skipped);
      await Future.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const KycUploadScreen()),
      );
      return;
    }

    // … continue with Task 3 (notifications) as before

    // Task 3
    if (!mounted) return;
    setState(() {
      _tasks[2].state = _TaskState.running;
      _statusTextKey = 'notification';
    });

    try {
      final deviceInfo = await DeviceService.getDeviceInfo();
      if (!mounted) return;

      NotificationService.instance.initialize(
        socketUrl: 'https://tnot.digitalissa.com',
        authToken: token,
        driverId: driverId,
        deviceInfo: deviceInfo,
        onAccept: (DriverRequest request) async {
          print('[POST_LOGIN] Driver ACCEPTED: ${request.requestId}');
        },
        onDecline: (DriverRequest request) async {
          print('[POST_LOGIN] Driver DECLINED: ${request.requestId}');
        },
      );

      if (!mounted) return;
      setState(() => _tasks[2].state = _TaskState.success);
      print('[POST_LOGIN] Notification service connected');
    } catch (e) {
      print('[POST_LOGIN] Notification init failed: $e');
      if (!mounted) return;
      setState(() => _tasks[2].state = _TaskState.failed);
    }

    // Done
    if (!mounted) return;
    setState(() => _statusTextKey = 'done');
    await Future.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;

    if (_hasNetworkIssues) {
      _showNetworkWarning();
    } else {
      _navigateToHome();
    }
  }

  // ─────────────────────────────────────────────────────
  // Navigation
  // ─────────────────────────────────────────────────────

  void _navigateToHome() {
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
  }

  void _showNetworkWarning() {
    final loc = AppLocalizations.of(context);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (ctx) => AlertDialog(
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
                LucideIcons.wifi_off,
                size: 28,
                color: AppColors.navOrange,
              ),
            ),
            title: Text(
              loc.connectionIssues,
              style: AppTypography.headlineMd,
              textAlign: TextAlign.center,
            ),
            content: Text(
              loc.connectionIssuesMessage(_maxRetries),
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
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _navigateToHome();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.deepNavy,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(
                    loc.continueToApp,
                    style: AppTypography.labelLg.copyWith(color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
    );
  }

  // ─────────────────────────────────────────────────────
  // Build
  // ─────────────────────────────────────────────────────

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
                _buildSpinner(),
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
                    key: ValueKey(_statusTextKey + _statusAttempt.toString()),
                    style: AppTypography.bodySm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 48),
                if (_hasNetworkIssues) ...[
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.navOrange.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.navOrange.withOpacity(0.2),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          LucideIcons.triangle_alert,
                          size: 18,
                          color: AppColors.navOrange,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            loc.networkWarning,
                            style: AppTypography.bodySm.copyWith(
                              color: AppColors.navOrange,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSpinner() {
    return SizedBox(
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
    );
  }

  // ── Task row helpers (for the commented-out task list UI) ──

  Widget _buildTaskRow(_TaskItem task) {
    final loc = AppLocalizations.of(context);
    return Row(
      children: [
        _buildTaskIcon(task),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                task.label,
                style: AppTypography.labelLg.copyWith(
                  fontSize: 13,
                  color: _labelColor(task.state),
                  decoration:
                      task.state == _TaskState.skipped
                          ? TextDecoration.lineThrough
                          : null,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _subtext(task, loc),
                style: AppTypography.labelMd.copyWith(
                  fontSize: 11,
                  color: _subtextColor(task.state),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Color _labelColor(_TaskState s) {
    switch (s) {
      case _TaskState.success:
        return AppColors.fleetGreen;
      case _TaskState.failed:
        return AppColors.error;
      case _TaskState.skipped:
        return AppColors.outline;
      default:
        return AppColors.onSurface;
    }
  }

  Color _subtextColor(_TaskState s) {
    switch (s) {
      case _TaskState.failed:
        return AppColors.error.withOpacity(0.7);
      default:
        return AppColors.outline;
    }
  }

  String _subtext(_TaskItem task, AppLocalizations loc) {
    switch (task.state) {
      case _TaskState.pending:
        return task.description;
      case _TaskState.running:
        return loc.attemptOf(task.attempts, _maxRetries);
      case _TaskState.success:
        return loc.completed;
      case _TaskState.failed:
        return loc.failedAfterAttempts(_maxRetries);
      case _TaskState.skipped:
        return loc.skipped;
    }
  }

  Widget _buildTaskIcon(_TaskItem task) {
    switch (task.state) {
      case _TaskState.pending:
        return Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.surfaceContainer,
          ),
          child: Icon(task.icon, size: 16, color: AppColors.outline),
        );
      case _TaskState.running:
        return Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: AppColors.deepNavy,
            ),
          ),
        );
      case _TaskState.success:
        return Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.fleetGreen.withOpacity(0.12),
          ),
          child: const Icon(
            LucideIcons.check,
            size: 16,
            color: AppColors.fleetGreen,
          ),
        );
      case _TaskState.failed:
        return Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.error.withOpacity(0.1),
          ),
          child: const Icon(LucideIcons.x, size: 16, color: AppColors.error),
        );
      case _TaskState.skipped:
        return Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.surfaceContainer,
          ),
          child: const Icon(
            LucideIcons.minus,
            size: 16,
            color: AppColors.outline,
          ),
        );
    }
  }
}
