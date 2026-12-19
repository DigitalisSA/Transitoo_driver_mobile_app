// lib/core/widgets/main_layout.dart
// FULLY LOCALIZED: nav labels + minimized request chip.
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../l10n/app_localizations.dart';
import '../models/driver_request.dart';
import '../services/request_manager.dart';
import '../services/request_queue_manager.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'bottom_nav_bar.dart';
import 'multi_request_alert_modal.dart';

class MainLayout extends StatelessWidget {
  final Widget body;
  final String currentRouteName;
  final PreferredSizeWidget? appBar;
  final FloatingActionButton? floatingActionButton;
  final Color? backgroundColor;
  final Function(int index, String routeName)? onNavTap;
  final String? roleName;

  const MainLayout({
    super.key,
    required this.body,
    required this.currentRouteName,
    this.appBar,
    this.floatingActionButton,
    this.backgroundColor,
    this.onNavTap,
    this.roleName,
  });

  List<NavItem> _buildNavItems(AppLocalizations l10n) {
    final items = <NavItem>[
      NavItem(
        icon: LucideIcons.house,
        label: l10n.navHome,
        routeName: '/home',
      ),
    ];
    if (roleName == 'DRIVER_FREELANCE') {
      items.add(NavItem(
        icon: LucideIcons.wallet,
        label: l10n.navWallet,
        routeName: '/wallet',
      ));
    }
    items.add(NavItem(
      icon: LucideIcons.car,
      label: l10n.navVehicle,
      routeName: '/vehicle',
    ));
    items.add(NavItem(
      icon: LucideIcons.user,
      label: l10n.navProfile,
      routeName: '/profile',
    ));
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final navItems = _buildNavItems(l10n);
    final currentIndex =
        navItems.indexWhere((item) => item.routeName == currentRouteName);
    final safeIndex = currentIndex != -1 ? currentIndex : 0;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: appBar,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: body),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: BottomNavBar(
              currentIndex: safeIndex,
              items: navItems,
              onTap: (index, routeName) {
                print('[MainLayout] Nav tap: index=$index, route=$routeName');
                if (onNavTap != null) {
                  onNavTap!(index, routeName);
                } else {
                  _defaultNavTap(context, index, routeName);
                }
              },
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: RequestManager.instance.minimizedNotifier,
            builder: (context, isMinimized, _) {
              if (!isMinimized) return const SizedBox.shrink();
              return Positioned(
                bottom: MediaQuery.paddingOf(context).bottom + 80,
                left: 12,
                right: 12,
                child: _buildMinimizedRequestChip(context),
              );
            },
          ),
        ],
      ),
      floatingActionButton: floatingActionButton,
    );
  }

  Widget _buildMinimizedRequestChip(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ValueListenableBuilder<List<DriverRequest>>(
      valueListenable: RequestQueueManager.instance.queueNotifier,
      builder: (context, queue, _) {
        final count = queue.length;
        final rawName = queue.isNotEmpty ? queue.first.clientName : '';
        final firstName =
            (rawName.isEmpty || rawName == 'Unknown')
                ? l10n.unknownClient
                : rawName;
        return Material(
          color: Colors.transparent,
          child: GestureDetector(
            onTap: () {
              RequestManager.instance.minimizedNotifier.value = false;
              MultiRequestAlertModal.show();
            },
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.deepNavy,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.25),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.navOrange.withOpacity(0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.bell,
                      color: AppColors.navOrange,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          count > 1
                              ? l10n.rideRequestsWaiting(count)
                              : l10n.rideRequestFrom(firstName),
                          style: AppTypography.labelLg.copyWith(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.tapToViewDetails,
                          style: AppTypography.bodySm.copyWith(
                            color: const Color(0xFF94A3B8),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (count > 1)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.navOrange,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$count',
                        style: AppTypography.labelLg.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(
                        LucideIcons.chevron_up,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _defaultNavTap(BuildContext context, int index, String routeName) {
    // Default fallback handled by individual screens
  }
}