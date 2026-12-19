// lib/core/widgets/vehicle/vehicle_status_card.dart
// Status card: status badge, creation date, last update. FULLY LOCALIZED.
import 'package:flutter/material.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/models/vehicle_model.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';

class VehicleStatusCard extends StatelessWidget {
  final VehicleModel vehicle;
  const VehicleStatusCard({super.key, required this.vehicle});

  /// Localized display of the raw backend status.
  String _statusLabel(AppLocalizations l10n) {
    final s = (vehicle.statut ?? '').trim().toUpperCase();
    if (s.isEmpty) return l10n.notAvailable;
    if (s == 'ACTIVE') return l10n.active.toUpperCase();
    if (s == 'INACTIVE') return l10n.inactive.toUpperCase();
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.outlineVariant.withOpacity(0.3),
        ),
      ),
      child: Column(
        children: [
          _buildStatusRow(
            l10n.statusLabel,
            _statusLabel(l10n),
            vehicle.isActive ? AppColors.fleetGreen : AppColors.navOrange,
          ),
          const SizedBox(height: 14),
          _buildInfoRow(
            l10n.createdLabel,
            vehicle.createdAt != null
                ? _formatDate(vehicle.createdAt!)
                : l10n.notAvailable,
          ),
          const SizedBox(height: 14),
          _buildInfoRow(
            l10n.lastUpdatedLabel,
            vehicle.updatedAt != null
                ? _formatDate(vehicle.updatedAt!)
                : l10n.notAvailable,
          ),
        ],
      ),
    );
  }

  Widget _buildStatusRow(String label, String value, Color color) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: AppTypography.labelLg.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            value,
            style: AppTypography.labelMd.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: AppTypography.labelLg.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ),
        Text(
          value,
          style: AppTypography.labelLg.copyWith(
            color: AppColors.onSurface,
          ),
        ),
      ],
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }
}