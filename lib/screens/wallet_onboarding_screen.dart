// lib/screens/wallet_onboarding_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../core/l10n/app_localizations.dart';
import '../core/services/auth_service.dart';
import '../core/services/user_service.dart';
import '../core/services/wallet_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../core/widgets/custom_button.dart';
import 'home_screen.dart';

class WalletOnboardingScreen extends StatefulWidget {
  const WalletOnboardingScreen({super.key});

  @override
  State<WalletOnboardingScreen> createState() => _WalletOnboardingScreenState();
}

class _WalletOnboardingScreenState extends State<WalletOnboardingScreen>
    with SingleTickerProviderStateMixin {
  bool _isCreating = false;
  late AnimationController _bounceController;
  late Animation<double> _bounceAnimation;

  @override
  void initState() {
    super.initState();
    _bounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _bounceAnimation = Tween<double>(begin: 0.0, end: 15.0).animate(
      CurvedAnimation(parent: _bounceController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _bounceController.dispose();
    super.dispose();
  }

  Future<void> _createWallet() async {
    setState(() => _isCreating = true);
    final loc = AppLocalizations.of(context);

    final token = await AuthService.getToken();
    final user = await UserService.getUser();
    final ownerId = user?['id']?.toString();
    final ownerType = (await UserService.getRoleName() ?? 'DRIVER').toUpperCase();
    final phoneNumber = (await UserService.getPhone()) ?? '';

    if (token == null || ownerId == null) {
      setState(() => _isCreating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(loc.errorGeneric),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final result = await WalletService.createWallet(
      ownerId: ownerId,
      ownerType: ownerType,
      phoneNumber: phoneNumber,
      token: token,
    );

    if (!mounted) return;
    setState(() => _isCreating = false);

    if (result['success'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(loc.walletSetupSuccess),
          backgroundColor: AppColors.fleetGreen,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
        (route) => false,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result['message'] ?? loc.walletSetupFailed),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: AppColors.surfaceContainerLowest,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AnimatedBuilder(
                animation: _bounceAnimation,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(0, -_bounceAnimation.value),
                    child: child,
                  );
                },
                child: Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    color: AppColors.fleetGreen.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    LucideIcons.wallet,
                    size: 60,
                    color: AppColors.fleetGreen,
                  ),
                ),
              ),
              const SizedBox(height: 32),
              Text(
                loc.walletSetupTitle,
                style: AppTypography.headlineLg,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                loc.walletSetupSubtitle,
                style: AppTypography.bodyMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 48),
              CustomButton(
                text: loc.setupWalletButton,
                onPressed: _isCreating ? null : _createWallet,
                isLoading: _isCreating,
              ),
            ],
          ),
        ),
      ),
    );
  }
}