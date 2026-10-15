// lib/screens/otp_verification_screen.dart
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../core/l10n/app_localizations.dart';
import '../core/services/auth_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../core/widgets/custom_button.dart';
import 'post_login_loading_screen.dart';

class OtpVerificationScreen extends StatefulWidget {
  final String email;
  final String password;

  const OtpVerificationScreen({
    super.key,
    required this.email,
    required this.password,
  });

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen>
    with SingleTickerProviderStateMixin {
  final List<TextEditingController> _controllers =
      List.generate(6, (_) => TextEditingController());

  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());

  Timer? _timer;
  int _secondsRemaining = 39;
  bool _canResend = false;
  bool _isLoading = false;

  late final AnimationController _shakeController;

  String get _otp => _controllers.map((c) => c.text).join();

  @override
  void initState() {
    super.initState();
    print('[OtpVerificationScreen] Initialized for: ${widget.email}');

    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );

    _startTimer();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNodes[0].requestFocus();
    });
  }

  void _startTimer() {
    _canResend = false;
    _secondsRemaining = 39;
    _timer?.cancel();

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {
        if (_secondsRemaining > 0) {
          _secondsRemaining--;
        } else {
          _canResend = true;
          timer.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _controllers) c.dispose();
    for (final f in _focusNodes) f.dispose();
    _shakeController.dispose();
    print('[OtpVerificationScreen] Disposed');
    super.dispose();
  }

  void _triggerShake() {
    _shakeController.forward(from: 0);
    HapticFeedback.mediumImpact();
  }

  void _clearOtp() {
    for (final c in _controllers) c.clear();
    _focusNodes[0].requestFocus();
  }

  void _onDigitChanged(int index, String value) {
    if (value.isEmpty) {
      if (index > 0) _focusNodes[index - 1].requestFocus();
      return;
    }

    final digit = value.characters.first;

    if (digit.length == 1) {
      if (index < 5) {
        _focusNodes[index + 1].requestFocus();
      } else {
        _focusNodes[index].unfocus();
      }
    }

    if (_otp.length == 6 && !_otp.contains('')) {
      _handleVerify();
    }
  }

  Future<void> _handleVerify() async {
    if (_isLoading) return;

    final otp = _otp;
    final loc = AppLocalizations.of(context);

    if (otp.length != 6) {
      _triggerShake();
      _showSnackBar(loc.enterAllDigits, isError: true);
      return;
    }

    setState(() => _isLoading = true);

    print('[OtpVerificationScreen] Verifying OTP: $otp');

    final result = await AuthService.login(
      email: widget.email,
      password: widget.password,
      otp: otp,
    );

    if (!mounted) return;

    setState(() => _isLoading = false);

    if (result['success'] == true && result['requiresOtp'] == false) {
      print('[OtpVerificationScreen] OTP verification successful');
      _showSnackBar(loc.loginSuccessful, isError: false);

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const PostLoginLoadingScreen()),
      );
    } else {
      print('[OtpVerificationScreen] OTP verification failed');
      _triggerShake();
      // Backend message — displayed as-is
      _showSnackBar(loc.backendMessage(result['message']), isError: true);
      _clearOtp();
    }
  }

  Future<void> _handleResend() async {
    if (!_canResend || _isLoading) return;
    final loc = AppLocalizations.of(context);

    print('[OtpVerificationScreen] Resending OTP...');
    setState(() => _isLoading = true);

    final result = await AuthService.login(
      email: widget.email,
      password: widget.password,
    );

    if (!mounted) return;

    setState(() => _isLoading = false);

    if (result['success'] == true) {
      _startTimer();
      _showSnackBar(loc.otpResent, isError: false);
    } else {
      // Backend message — displayed as-is
      _showSnackBar(
        loc.backendMessage(result['message']),
        isError: true,
      );
    }
  }

  void _showSnackBar(String message, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.fleetGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  Widget _buildOtpBox(int index) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: AspectRatio(
          aspectRatio: 0.78,
          child: TextField(
            controller: _controllers[index],
            focusNode: _focusNodes[index],
            keyboardType: TextInputType.number,
            textInputAction:
                index == 5 ? TextInputAction.done : TextInputAction.next,
            textAlign: TextAlign.center,
            textAlignVertical: TextAlignVertical.center,
            maxLength: 1,
            style: AppTypography.headlineMd.copyWith(
              color: AppColors.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 20,
            ),
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            autofillHints: const [AutofillHints.oneTimeCode],
            decoration: InputDecoration(
              counterText: '',
              contentPadding: EdgeInsets.zero,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: AppColors.outlineVariant,
                  width: 1.4,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: AppColors.outlineVariant,
                  width: 1.4,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(
                  color: AppColors.deepNavy,
                  width: 2.2,
                ),
              ),
            ),
            onChanged: (value) => _onDigitChanged(index, value),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final timeStr = _secondsRemaining.toString().padLeft(2, '0');

    return Scaffold(
      backgroundColor: AppColors.surfaceContainerLowest,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrow_left, color: AppColors.onSurface),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          loc.verifyAccount,
          style: AppTypography.bodyMd.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.onSurface,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: CustomScrollView(
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const SizedBox(height: 20),
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: AppColors.deepNavy.withValues(alpha: 0.08),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.shield_check,
                        size: 34,
                        color: AppColors.deepNavy,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      loc.verificationCode,
                      style: AppTypography.headlineLgMobile,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      loc.otpSubtitle,
                      textAlign: TextAlign.center,
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 34),
                    AnimatedBuilder(
                      animation: _shakeController,
                      builder: (context, child) {
                        final shakeValue = _shakeController.value;
                        final offsetX =
                            math.sin(shakeValue * math.pi * 8) * 8;
                        return Transform.translate(
                          offset: Offset(offsetX, 0),
                          child: child,
                        );
                      },
                      child: Row(
                        children: List.generate(6, _buildOtpBox),
                      ),
                    ),
                    const SizedBox(height: 26),
                    GestureDetector(
                      onTap: _canResend ? _handleResend : null,
                      child: AnimatedOpacity(
                        opacity: _canResend ? 1.0 : 0.6,
                        duration: const Duration(milliseconds: 250),
                        child: Text(
                          _canResend
                              ? loc.resendCode
                              : loc.resendCodeIn(timeStr),
                          style: AppTypography.bodySm.copyWith(
                            color: _canResend
                                ? AppColors.deepNavy
                                : AppColors.outline,
                            fontWeight: _canResend
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    CustomButton(
                      text: loc.verify,
                      onPressed: _handleVerify,
                      isLoading: _isLoading,
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}