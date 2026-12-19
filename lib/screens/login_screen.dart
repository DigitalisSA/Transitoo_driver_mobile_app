// lib/screens/login_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../core/l10n/app_localizations.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../core/services/auth_service.dart';
import '../core/widgets/custom_button.dart';
import '../core/widgets/custom_input_field.dart';
import 'otp_verification_screen.dart';
import 'post_login_loading_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _rememberMe = false;
  bool _obscurePassword = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleSignIn() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    final result = await AuthService.login(
      email: _emailController.text.trim(),
      password: _passwordController.text,
    );

    // ── LIFECYCLE GUARD ──
    // Never call setState after an async gap without checking mounted first.
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (!mounted) return;

    final loc = AppLocalizations.of(context);

    if (result['success'] == true) {
      if (result['requiresOtp'] == true) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => OtpVerificationScreen(
              email: _emailController.text.trim(),
              password: _passwordController.text,
            ),
          ),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => const PostLoginLoadingScreen(),
          ),
        );
      }
    } else {
      _showAuthError(result);
    }
  }

  // ═══════════════════════════════════════════════════════
  // USER-FRIENDLY ERROR SURFACE
  //
  // Maps technical error categories to localized, actionable copy.
  // Sanitizes any unexpected backend text so the user never sees
  // exception names, stack traces, or HTML dumps.
  // ═══════════════════════════════════════════════════════
  void _showAuthError(Map<String, dynamic> result) {
    final loc = AppLocalizations.of(context);
    final errorType = result['errorType'] as String?;
    final String message = _resolveErrorMessage(result);
    final bool isRetryable = _isRetryableError(errorType);

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        // Give the user more time to read and act when retry is offered.
        duration:
            isRetryable ? const Duration(seconds: 6) : const Duration(seconds: 4),
        action: isRetryable
            ? SnackBarAction(
                label: loc.retry,
                textColor: Colors.white,
                onPressed: _handleSignIn,
              )
            : null,
      ),
    );
  }

  /// Returns true for errors where an immediate retry is a sensible recovery path.
  bool _isRetryableError(String? errorType) {
    return errorType == AuthService.errorNetworkUnreachable ||
        errorType == AuthService.errorServerTimeout ||
        errorType == AuthService.errorServerError;
  }

  /// Resolves the best possible user-facing message.
  /// Priority: known category copy → translated backend message → generic fallback.
  String _resolveErrorMessage(Map<String, dynamic> result) {
    final loc = AppLocalizations.of(context);
    final errorType = result['errorType'] as String?;

    switch (errorType) {
      case AuthService.errorNetworkUnreachable:
        return loc.errorNoConnection;
      case AuthService.errorServerTimeout:
        return loc.errorServerTimeout;
      case AuthService.errorServerError:
        return loc.errorServerUnavailable;
      case AuthService.errorInvalidCredentials:
        return loc.errorInvalidCredentials;
      case AuthService.errorTooManyAttempts:
        return loc.errorTooManyAttempts;
      case AuthService.errorAccountLocked:
        // Role gate ("Access denied… drivers only") or a real lock.
        // backendMessage() translates the known role-gate sentence;
        // anything else falls back to the localized locked-account copy.
        final msg = result['message'] as String?;
        if (msg != null && msg.isNotEmpty) {
          final translated = loc.backendMessage(msg);
          if (translated != msg || msg.length <= 300) return translated;
        }
        return loc.errorAccountLocked;
      default:
        final backendMsg = result['message'] as String?;
        if (backendMsg != null && backendMsg.isNotEmpty) {
          final lower = backendMsg.toLowerCase();
          // Heuristic sanitization: reject exception dumps, stack traces, or huge HTML.
          if (lower.contains('exception') ||
              lower.contains('error:') ||
              lower.contains('at ') ||
              backendMsg.length > 300) {
            return loc.errorGeneric;
          }
          return loc.backendMessage(backendMsg);
        }
        return loc.errorGeneric;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: AppColors.surfaceContainerLowest,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                const SizedBox(height: 40),
                Image.asset(
                  'assets/images/transitoo_icon.png',
                  width: 160,
                  height: 80,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 24),
                Text(loc.welcomeBack, style: AppTypography.headlineLgMobile),
                const SizedBox(height: 4),
                Text(
                  loc.signInSubtitle,
                  style: AppTypography.bodySm.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 32),
                CustomInputField(
                  label: loc.emailOrPhone,
                  hint: loc.enterCredentials,
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return loc.enterEmailError;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 20),
                CustomInputField(
                  label: loc.password,
                  hint: loc.enterPassword,
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? LucideIcons.eye_off
                          : LucideIcons.eye,
                      color: AppColors.outline,
                      size: 20,
                    ),
                    onPressed: () {
                      setState(() => _obscurePassword = !_obscurePassword);
                    },
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return loc.enterPasswordError;
                    }
                    if (value.length < 6) {
                      return loc.passwordLengthError;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 24),
                CustomButton(
                  text: loc.signIn,
                  onPressed: _handleSignIn,
                  isLoading: _isLoading,
                ),
                const SizedBox(height: 32),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      LucideIcons.shield_check,
                      size: 14,
                      color: AppColors.outline,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      loc.secureFleetGateway,
                      style: AppTypography.labelMd.copyWith(
                        color: AppColors.outline,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}