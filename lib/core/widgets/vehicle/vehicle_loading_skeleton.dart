// lib/core/widgets/vehicle/vehicle_loading_skeleton.dart
// Shimmer-style skeleton for the vehicle screen loading state.

import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';

class VehicleLoadingSkeleton extends StatefulWidget {
  const VehicleLoadingSkeleton({super.key});

  @override
  State<VehicleLoadingSkeleton> createState() => _VehicleLoadingSkeletonState();
}

class _VehicleLoadingSkeletonState extends State<VehicleLoadingSkeleton>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final color = Color.lerp(
            AppColors.surfaceContainerLow,
            AppColors.surfaceContainerHigh,
            _controller.value,
          )!;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              // Header
              Row(
                children: [
                  Container(width: 120, height: 24, color: color),
                  const Spacer(),
                  Container(
                    width: 44,
                    height: 44,
                    decoration:
                        BoxDecoration(shape: BoxShape.circle, color: color),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              // Hero
              Container(
                height: 280,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              const SizedBox(height: 24),
              // Section title
              Container(width: 80, height: 20, color: color),
              const SizedBox(height: 12),
              // Identity
              Container(
                height: 200,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              const SizedBox(height: 24),
              // Specs title
              Container(width: 120, height: 20, color: color),
              const SizedBox(height: 12),
              // Specs grid
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.5,
                children: List.generate(
                  6,
                  (index) => Container(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              // Status title
              Container(width: 80, height: 20, color: color),
              const SizedBox(height: 12),
              // Status card
              Container(
                height: 120,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              const SizedBox(height: 32),
            ],
          );
        },
      ),
    );
  }
}