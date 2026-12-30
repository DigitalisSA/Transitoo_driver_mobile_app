// lib/screens/splash_screen.dart
// Animated splash + UPDATE WALL + ACCESS GATE.
// A mandatory update blocks before login; a persisted/live account or
// device block replaces the login route with the blocked screen.
import 'package:flutter/material.dart';
import 'dart:async';
import '../core/l10n/app_localizations.dart';
import '../core/services/access_control_service.dart';
import '../core/services/app_update_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import 'account_blocked_screen.dart';
import 'app_update_screen.dart';
import 'login_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    print('[SplashScreen] Initializing splash screen');
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    );
    _controller.forward();
    _initialize();
  }

  Future<void> _initialize() async {
    // Keep the brand moment, then run the gates.
    await Future.delayed(const Duration(milliseconds: 2200));
    if (!mounted) return;

    // 1) UPDATE WALL — applies even before login (public endpoint).
    await AppUpdateService.instance.init();
    final update = await AppUpdateService.instance.checkNow(force: true);
    if (!mounted) return;
    if (update != null && AppUpdateService.instance.isMandatory) {
      print('[SplashScreen] Mandatory update — showing update wall');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const ForceUpdateScreen()),
      );
      return;
    }

    // 2) ACCESS GATE — persisted block first, then live register + check.
    final blocked = await AccessControlService.instance.onAppStart();
    if (!mounted) return;
    if (blocked) {
      print('[SplashScreen] Account/device blocked — showing blocked screen');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const AccountBlockedScreen()),
      );
      return;
    }

    print('[SplashScreen] Navigating to LoginScreen');
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    print('[SplashScreen] Disposed');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF6B8FBD),
              Color(0xFF3D5A80),
              Color(0xFF1B3A5C),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.15),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Image.asset(
                      'assets/images/transitoo_icon.png',
                      width: 180,
                      height: 100,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    loc.splashTagline,
                    style: AppTypography.bodyLg.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 48),
                  Container(
                    width: 120,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.6),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}