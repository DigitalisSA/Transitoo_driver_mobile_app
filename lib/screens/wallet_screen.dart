// lib/screens/wallet_screen.dart
//
// FIXES
// 1. CRASH: TWS returns balances as STRINGS ("0.00"). All numeric fields
//    go through _parseAmount() — never .toDouble() on a raw dynamic.
// 2. BOTTOM NAV PARITY with Home / Vehicle / Profile.
// 3. Deposit sheet returns a result; THIS screen shows the dialogs.
//
// FULLY LOCALIZED: deposit dialogs, Mobile Money sheet, validation and
// backend errors (via AppLocalizations.backendMessage).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../core/l10n/app_localizations.dart';
import '../core/services/auth_service.dart';
import '../core/services/user_service.dart';
import '../core/services/wallet_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../core/utils/currency_formatter.dart';
import '../core/widgets/bottom_nav_bar.dart';
import '../core/widgets/custom_button.dart';
import '../core/widgets/main_layout.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'vehicle_screen.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  Map<String, dynamic>? _walletData;
  bool _isLoading = true;
  String? _errorMessage;
  String? _roleName;

  @override
  void initState() {
    super.initState();
    _loadRole();
    _loadWalletData();
  }

  Future<void> _loadRole() async {
    final role = await UserService.getRoleName();
    if (mounted) setState(() => _roleName = role);
  }

  /// TWS sends monetary values as "0.00" (String) OR num depending on the
  /// field. NEVER call .toDouble() on the raw dynamic.
  static double _parseAmount(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toDouble();
    if (value is String) {
      return double.tryParse(value.replaceAll(',', '').trim()) ?? 0;
    }
    return 0;
  }

  /// Delegates to the shared backend translator: known TWS messages are
  /// localized, network/timeout failures get friendly copy, and raw
  /// exception dumps are never shown.
  String _friendlyError(Object? raw) {
    final loc = AppLocalizations.of(context);
    final msg = raw?.toString() ?? '';
    if (msg.isEmpty) return loc.errorGeneric;
    return loc.backendMessage(msg);
  }

  Future<void> _loadWalletData() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final token = await AuthService.getToken();
      final driverId = await UserService.getDriverId();
      if (!mounted) return;

      if (token == null || driverId == null) {
        setState(() {
          _isLoading = false;
          _errorMessage = AppLocalizations.of(context).authRequired;
        });
        return;
      }

      final result = await WalletService.checkWalletExists(
        ownerId: driverId,
        token: token,
      );
      if (!mounted) return;

      final data = result['data'];
      if (result['success'] == true && data is Map) {
        setState(() {
          _walletData = Map<String, dynamic>.from(data);
          _isLoading = false;
        });
      } else if (result['notFound'] == true) {
        await _createWallet(token, driverId);
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage = _friendlyError(result['message']);
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = _friendlyError(e);
      });
    }
  }

  Future<void> _createWallet(String token, String driverId) async {
    try {
      // No fake fallback number — a bogus phone would break Mobile Money.
      final phone = (await UserService.getPhone()) ?? '';
      final role =
          (await UserService.getRoleName() ?? 'DRIVER_FREELANCE').toUpperCase();

      final result = await WalletService.createWallet(
        ownerId: driverId,
        ownerType: role,
        phoneNumber: phone,
        token: token,
      );
      if (!mounted) return;

      final data = result['data'];
      if (result['success'] == true && data is Map) {
        setState(() {
          _walletData = Map<String, dynamic>.from(data);
          _isLoading = false;
        });
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage = _friendlyError(result['message']);
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = _friendlyError(e);
      });
    }
  }

  Future<void> _refreshBalance() => _loadWalletData();

  // ── Bottom nav — SAME contract as Home / Vehicle / Profile ──
  void _handleNavTap(BuildContext context, int index, String routeName) {
    if (routeName == '/wallet') return; // already here
    switch (routeName) {
      case '/home':
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()),
        );
        break;
      case '/vehicle':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const VehicleScreen()),
        );
        break;
      case '/profile':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ProfileScreen()),
        );
        break;
    }
  }

  Future<void> _showDepositModal() async {
    final walletId = _walletData?['id']?.toString() ?? '';
    if (walletId.isEmpty) {
      _showSnack(AppLocalizations.of(context).errorGeneric, error: true);
      return;
    }

    final outcome = await showModalBottomSheet<_DepositOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DepositBottomSheet(
        walletId: walletId,
        currentBalance: _parseAmount(_walletData?['pointsBalance']),
      ),
    );

    if (!mounted || outcome == null) return;

    // Dialogs are shown HERE (live screen context), never from the
    // sheet's context after it has been popped.
    if (outcome.pending) {
      await _showPendingDialog(outcome.phone);
    } else {
      await _showSuccessDialog(outcome.amount);
    }
    await _refreshBalance();
  }

  void _showSnack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppColors.error : AppColors.fleetGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  Future<void> _showSuccessDialog(double amount) {
    final l10n = AppLocalizations.of(context);
    return showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.depositSuccessful),
        content: Text(
          l10n.depositSuccessMessage(amount.toStringAsFixed(0)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.ok),
          ),
        ],
      ),
    );
  }

  Future<void> _showPendingDialog(String phone) {
    final l10n = AppLocalizations.of(context);
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.checkYourPhone),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.smartphone,
                size: 48, color: AppColors.navOrange),
            const SizedBox(height: 16),
            Text(
              l10n.paymentRequestSent(phone),
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.ivePaid),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return MainLayout(
      currentRouteName: '/wallet',
      roleName: _roleName, // ← Wallet tab visible + correctly highlighted
      backgroundColor: AppColors.background,
      onNavTap: (index, routeName) => _handleNavTap(context, index, routeName),
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.deepNavy),
              )
            : _errorMessage != null
                ? _buildErrorState(l10n)
                : RefreshIndicator(
                    onRefresh: _refreshBalance,
                    color: AppColors.fleetGreen,
                    backgroundColor: AppColors.surfaceContainerLowest,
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
                          const SizedBox(height: 20),
                          _buildBalanceCard(l10n),
                          const SizedBox(height: 24),
                          Text(
                            l10n.recentActivity,
                            style: AppTypography.headlineSm,
                          ),
                          const SizedBox(height: 12),
                          _buildEmptyHistory(l10n),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }

  Widget _buildErrorState(AppLocalizations l10n) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 100,
              height: 100,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.errorContainer,
              ),
              child: const Icon(
                LucideIcons.circle_alert,
                size: 48,
                color: AppColors.error,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              _errorMessage ?? l10n.errorGeneric,
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: 200,
              child: CustomButton(
                text: l10n.retry,
                onPressed: _loadWalletData,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBalanceCard(AppLocalizations l10n) {
    // ★ Safe parsing — String or num.
    final points = _parseAmount(_walletData?['pointsBalance']);
    final money = _parseAmount(_walletData?['balance']);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.deepNavy,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.deepNavy.withOpacity(0.3),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.myWallet,
            style: AppTypography.labelLg.copyWith(color: Colors.white70),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                points.toStringAsFixed(0),
                style: AppTypography.headlineXl.copyWith(
                  color: Colors.white,
                  fontSize: 42,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'PTS', // universal unit symbol
                  style: AppTypography.labelLg.copyWith(
                    color: AppColors.navOrange,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '≈ ${CurrencyFormatter.formatFCFA(money)}',
            style: AppTypography.bodyMd.copyWith(color: Colors.white60),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: CustomButton(
                  text: l10n.purchasePoints,
                  onPressed: _showDepositModal,
                  backgroundColor: AppColors.fleetGreen,
                  height: 48,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyHistory(AppLocalizations l10n) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          const Icon(LucideIcons.receipt, size: 48, color: AppColors.outline),
          const SizedBox(height: 12),
          Text(
            l10n.noRecentTransactions,
            style: AppTypography.bodyMd.copyWith(color: AppColors.outline),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.outlineVariant.withOpacity(0.3)),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: AppTypography.labelLg.copyWith(fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// DEPOSIT RESULT — the sheet pops with this; WalletScreen shows the
// dialog from its own (still-mounted) context.
// ═══════════════════════════════════════════════════════════════════
class _DepositOutcome {
  final bool pending; // true = USSD push sent, false = confirmed success
  final double amount;
  final String phone;

  const _DepositOutcome({
    required this.pending,
    required this.amount,
    required this.phone,
  });
}

// ═══════════════════════════════════════════════════════════════════
// DEPOSIT BOTTOM SHEET (Mobile Money) — FULLY LOCALIZED
// ═══════════════════════════════════════════════════════════════════
class _DepositBottomSheet extends StatefulWidget {
  final String walletId;
  final double currentBalance;

  const _DepositBottomSheet({
    required this.walletId,
    required this.currentBalance,
  });

  @override
  State<_DepositBottomSheet> createState() => _DepositBottomSheetState();
}

class _DepositBottomSheetState extends State<_DepositBottomSheet> {
  final _amountController = TextEditingController();
  final _phoneController = TextEditingController();
  String _selectedOperator = 'MTNCM';
  bool _isProcessing = false;
  bool _finished = false; // popped with a result → skip the finally-setState

  @override
  void initState() {
    super.initState();
    _prefillPhone();
  }

  Future<void> _prefillPhone() async {
    final phone = await UserService.getPhone();
    if (!mounted || phone == null || phone.isEmpty) return;
    setState(() => _phoneController.text = phone);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _processDeposit() async {
    final l10n = AppLocalizations.of(context);
    final amount = double.tryParse(_amountController.text.trim());
    final phone = _phoneController.text.trim();

    if (amount == null || amount <= 0) {
      _showError(l10n.enterValidAmount);
      return;
    }
    if (phone.length < 9) {
      _showError(l10n.enterValidPhone);
      return;
    }

    setState(() => _isProcessing = true);

    try {
      final token = await AuthService.getToken();
      if (!mounted) return;
      if (token == null) {
        _showError(l10n.authRequired);
        return;
      }

      final result = await WalletService.depositFunds(
        walletId: widget.walletId,
        amount: amount,
        phoneNumber: phone,
        operator: _selectedOperator,
        token: token,
      );
      if (!mounted) return;

      if (result['success'] == true) {
        _finished = true;
        Navigator.of(context).pop(
          _DepositOutcome(pending: false, amount: amount, phone: phone),
        );
      } else if (result['status'] == 'PENDING') {
        // USSD push sent — the caller shows the "Check Your Phone" dialog.
        _finished = true;
        Navigator.of(context).pop(
          _DepositOutcome(pending: true, amount: amount, phone: phone),
        );
      } else {
        final msg = result['message']?.toString();
        _showError(
          (msg != null && msg.isNotEmpty)
              ? l10n.backendMessage(msg)
              : l10n.depositFailed,
        );
      }
    } catch (e) {
      if (mounted) _showError(AppLocalizations.of(context).errorGeneric);
    } finally {
      if (mounted && !_finished) setState(() => _isProcessing = false);
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppColors.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final viewInsets = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: viewInsets + 24,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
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
            Text(l10n.topUpWallet, style: AppTypography.headlineMd),
            const SizedBox(height: 8),
            Text(
              l10n.depositRateInfo,
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: l10n.amountInFcfa,
                prefixIcon: const Icon(LucideIcons.banknote),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                filled: true,
                fillColor: AppColors.surfaceContainerLow,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: l10n.phoneNumber,
                prefixIcon: const Icon(LucideIcons.phone),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                filled: true,
                fillColor: AppColors.surfaceContainerLow,
              ),
            ),
            const SizedBox(height: 16),
            Text(l10n.operatorLabel, style: AppTypography.labelLg),
            const SizedBox(height: 8),
            Row(
              children: [
                // Brand names are NOT translated.
                _buildOperatorChip('MTNCM', 'MTN Mobile Money', AppColors.navOrange),
                const SizedBox(width: 12),
                _buildOperatorChip('ORANGECM', 'Orange Money', Colors.orange),
              ],
            ),
            const SizedBox(height: 32),
            CustomButton(
              text: _isProcessing ? l10n.processing : l10n.depositNow,
              onPressed: _isProcessing ? null : _processDeposit,
              isLoading: _isProcessing,
              backgroundColor: AppColors.fleetGreen,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOperatorChip(String value, String label, Color color) {
    final isSelected = _selectedOperator == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedOperator = value),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected ? color.withOpacity(0.1) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? color : AppColors.outlineVariant,
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Center(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: AppTypography.labelLg.copyWith(
                color: isSelected ? color : AppColors.onSurfaceVariant,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}