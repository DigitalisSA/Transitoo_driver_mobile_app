// lib/core/widgets/vehicle/vehicle_specifications_grid.dart
// Specifications grid: Color, Fuel, Transmission, Generation, Capacity,
// Description. FULLY LOCALIZED.
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/models/vehicle_model.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';

class VehicleSpecificationsGrid extends StatelessWidget {
  final VehicleModel vehicle;
  const VehicleSpecificationsGrid({super.key, required this.vehicle});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final specs = [
      _SpecData(
        LucideIcons.palette,
        l10n.specColor,
        vehicle.couleur ?? l10n.notAvailable,
      ),
      _SpecData(
        LucideIcons.fuel,
        l10n.specFuel,
        vehicle.carburant ?? l10n.notAvailable,
      ),
      _SpecData(
        LucideIcons.settings,
        l10n.specTransmission,
        vehicle.transmission ?? l10n.notAvailable,
      ),
      _SpecData(
        LucideIcons.calendar,
        l10n.specGeneration,
        vehicle.generation ?? l10n.notAvailable,
      ),
      _SpecData(
        LucideIcons.package,
        l10n.specCapacity,
        vehicle.capaciteCharge ?? l10n.notAvailable,
      ),
      _SpecData(
        LucideIcons.file_text,
        l10n.specDescription,
        vehicle.description ?? l10n.notAvailable,
      ),
    ];

    final crossAxisCount = MediaQuery.of(context).size.width > 600 ? 3 : 2;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.5,
      ),
      itemCount: specs.length,
      itemBuilder: (context, index) {
        final spec = specs[index];
        return _VehicleSpecItem(
          icon: spec.icon,
          label: spec.label,
          value: spec.value,
        );
      },
    );
  }
}

class _VehicleSpecItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _VehicleSpecItem({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.outlineVariant.withOpacity(0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.fleetGreen),
          const Spacer(),
          Text(
            label,
            style: AppTypography.labelMd.copyWith(
              color: AppColors.onSurfaceVariant,
              fontSize: 11,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppTypography.labelLg.copyWith(
              fontSize: 14,
              color: AppColors.onSurface,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _SpecData {
  final IconData icon;
  final String label;
  final String value;
  _SpecData(this.icon, this.label, this.value);
}