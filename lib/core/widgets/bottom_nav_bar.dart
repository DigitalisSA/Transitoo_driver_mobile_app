// lib/core/widgets/bottom_nav_bar.dart
// Telegram-style floating oval bottom navigation bar.
// FIXED: Properly respects system navigation bar (back/home buttons).
// Light theme, pill-shaped container, subtle shadow, clean active indicator.

import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

// ═══════════════════════════════════════════════════════════
// SHARED CONSTANTS — import these in any screen that needs
// to pad its scrollable content above the floating nav bar
// ═══════════════════════════════════════════════════════════
const double kNavBarPillHeight = 64;
const double kNavBarBottomMargin = 12;
const double kNavBarTotalOverlayHeight = kNavBarPillHeight + kNavBarBottomMargin;

/// Navigation item definition
class NavItem {
  final IconData icon;
  final String label;
  final String routeName;

  const NavItem({
    required this.icon,
    required this.label,
    required this.routeName,
  });
}

/// Centralized nav items for all screens
class NavItems {
  NavItems._();

  static const List<NavItem> all = [
    NavItem(icon: LucideIcons.house, label: 'Home', routeName: '/home'),
    NavItem(icon: LucideIcons.car, label: 'Vehicle', routeName: '/vehicle'),
    NavItem(icon: LucideIcons.user, label: 'Profile', routeName: '/profile'),
  ];
}

class BottomNavBar extends StatelessWidget {
  final int currentIndex;
  final Function(int index, String routeName) onTap;

  const BottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // Get system navigation bar height (back/home buttons area)
    final systemNavBarHeight = MediaQuery.paddingOf(context).bottom;
    // Extra gap so pill floats above system buttons
    final bottomPadding = systemNavBarHeight + kNavBarBottomMargin;

    final navBackground = AppColors.surfaceContainerLowest;
    final inactiveColor = AppColors.onSurfaceVariant.withOpacity(0.6);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPadding),
      child: Container(
        height: kNavBarPillHeight,
        decoration: BoxDecoration(
          color: navBackground,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(
            color: AppColors.outlineVariant.withOpacity(0.4),
            width: 0.5,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.onSurface.withOpacity(0.08),
              blurRadius: 20,
              offset: const Offset(0, 8),
              spreadRadius: -4,
            ),
            BoxShadow(
              color: AppColors.onSurface.withOpacity(0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(32),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(NavItems.all.length, (index) {
              final item = NavItems.all[index];
              final isActive = index == currentIndex;

              return GestureDetector(
                onTap: () => onTap(index, item.routeName),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeInOut,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedScale(
                        scale: isActive ? 1.1 : 1.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeInOut,
                        child: Icon(
                          item.icon,
                          color: isActive
                              ? AppColors.fleetGreen
                              : inactiveColor,
                          size: isActive ? 22 : 20,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.label,
                        style: AppTypography.labelMd.copyWith(
                          color: isActive
                              ? AppColors.fleetGreen
                              : inactiveColor,
                          fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                          fontSize: 10,
                          letterSpacing: 0.2,
                        ),
                      ),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.only(top: 3),
                        width: isActive ? 4 : 0,
                        height: isActive ? 4 : 0,
                        decoration: BoxDecoration(
                          color: AppColors.fleetGreen,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}