// lib/core/widgets/vehicle/vehicle_identity_card.dart
// Identity card: VIN, Chassis, NIU with copy-to-clipboard.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../../../core/models/vehicle_model.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';

class VehicleIdentityCard extends StatelessWidget {
  final VehicleModel vehicle;

  const VehicleIdentityCard({super.key, required this.vehicle});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.outlineVariant.withOpacity(0.3),
        ),
      ),
      child: Column(
        children: [
          _VehicleInfoRow(label: 'VIN', value: vehicle.vin ?? 'N/A'),
          _divider(),
          _VehicleInfoRow(
            label: 'Chassis Number',
            value: vehicle.numeroChassis ?? 'N/A',
          ),
          _divider(),
          _VehicleInfoRow(label: 'NIU', value: vehicle.niu ?? 'N/A'),
          _divider(),
          _VehicleInfoRow(
            label: 'Registration',
            value: vehicle.immatriculation ?? 'N/A',
          ),
        ],
      ),
    );
  }

  Widget _divider() {
    return Divider(
      height: 1,
      indent: 16,
      endIndent: 16,
      color: AppColors.outlineVariant.withOpacity(0.3),
    );
  }
}

class _VehicleInfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _VehicleInfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => _copyToClipboard(context, value, label),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AppTypography.labelMd.copyWith(
                      color: AppColors.onSurfaceVariant,
                      fontSize: 11,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    style: AppTypography.labelLg.copyWith(
                      fontSize: 15,
                      color: AppColors.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              LucideIcons.copy,
              size: 18,
              color: AppColors.outline,
            ),
          ],
        ),
      ),
    );
  }

  void _copyToClipboard(BuildContext context, String value, String label) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied'),
        backgroundColor: AppColors.deepNavy,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}