// lib/core/widgets/vehicle/vehicle_empty_state.dart
// Empty state when no vehicle is assigned to the driver.

import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../custom_button.dart';

class VehicleEmptyState extends StatelessWidget {
  final VoidCallback onRefresh;

  const VehicleEmptyState({super.key, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.surfaceContainerLow,
              ),
              child: Icon(
                LucideIcons.car,
                size: 56,
                color: AppColors.outlineVariant,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'No vehicle assigned',
              style: AppTypography.headlineMd,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Your administrator has not assigned a vehicle yet.',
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
                text: 'Refresh',
                onPressed: onRefresh,
              ),
            ),
          ],
        ),
      ),
    );
  }
}