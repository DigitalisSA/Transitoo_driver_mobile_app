// lib/core/widgets/points_gate_modal.dart
//
// Blocking modal shown when the points gate refuses an acceptance.
// Returns the driver's choice; the CALLER removes the request from the
// queue afterwards (which auto-stops the ring via the queue listener).
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../l10n/app_localizations.dart';
import '../services/points_gate_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../utils/currency_formatter.dart';
import 'custom_button.dart';

enum PointsGateAction { closeRequest, topUpWallet, retry }

class PointsGateModal extends StatelessWidget {
  final PointsCheckResult result;
  const PointsGateModal({super.key, required this.result});

  static Future<PointsGateAction?> show(
    BuildContext context,
    PointsCheckResult result,
  ) {
    return showDialog<PointsGateAction>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PointsGateModal(result: result),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    IconData icon;
    Color color;
    String title;
    String message;
    String primaryLabel;
    PointsGateAction primaryAction;
    bool showStats = false;
    bool showCloseSecondary = true;

    switch (result.status) {
      case PointsCheckStatus.insufficientPoints:
        icon = LucideIcons.wallet;
        color = AppColors.navOrange;
        title = l10n.insufficientPointsTitle;
        message = l10n.insufficientPointsMessage(
          PointsGateService.formatPoints(result.requiredPoints),
          PointsGateService.formatPoints(result.availablePoints),
          result.orderAmount != null
              ? CurrencyFormatter.formatFCFA(result.orderAmount!)
              : '—',
        );
        primaryLabel = l10n.topUpWallet;
        primaryAction = PointsGateAction.topUpWallet;
        showStats = true;
        break;
      case PointsCheckStatus.noWallet:
        icon = LucideIcons.wallet;
        color = AppColors.navOrange;
        title = l10n.noPointsWalletTitle;
        message = l10n.noPointsWalletMessage;
        primaryLabel = l10n.setupWalletButton; // existing key, reused
        primaryAction = PointsGateAction.topUpWallet;
        break;
      case PointsCheckStatus.walletInactive:
        icon = LucideIcons.circle_alert;
        color = AppColors.error;
        title = l10n.walletInactiveTitle;
        message = l10n.walletInactiveMessage;
        primaryLabel = l10n.closeRequest;
        primaryAction = PointsGateAction.closeRequest;
        showCloseSecondary = false;
        break;
      case PointsCheckStatus.checkFailed:
      case PointsCheckStatus.allowed: // never shown; safe default
        icon = LucideIcons.wifi_off;
        color = AppColors.error;
        title = l10n.pointsCheckFailedTitle;
        message = l10n.pointsCheckFailedMessage;
        primaryLabel = l10n.retry;
        primaryAction = PointsGateAction.retry;
        break;
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.18),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: color.withOpacity(0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: color),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTypography.headlineSm.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            if (showStats) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _statBox(
                      label: l10n.requiredPointsLabel,
                      value:
                          '${PointsGateService.formatPoints(result.requiredPoints)} PTS',
                      color: AppColors.navOrange,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _statBox(
                      label: l10n.availablePointsLabel,
                      value:
                          '${PointsGateService.formatPoints(result.availablePoints)} PTS',
                      color: AppColors.error,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                l10n.pointsRateInfo(
                  PointsGateService.formatPoints(result.fcfaPerPoint),
                ),
                style: AppTypography.labelMd.copyWith(
                  color: AppColors.outline,
                ),
              ),
            ],
            const SizedBox(height: 20),
            CustomButton(
              text: primaryLabel,
              height: 48,
              backgroundColor: primaryAction == PointsGateAction.retry
                  ? AppColors.deepNavy
                  : AppColors.fleetGreen,
              onPressed: () => Navigator.of(context).pop(primaryAction),
            ),
            if (showCloseSecondary) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.of(context).pop(PointsGateAction.closeRequest),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.outlineVariant),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    l10n.closeRequest,
                    style: AppTypography.labelLg.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statBox({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Column(
        children: [
          Text(
            label.toUpperCase(),
            style: AppTypography.labelSm.copyWith(
              color: AppColors.onSurfaceVariant,
              letterSpacing: 0.06,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: AppTypography.labelLg.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}