// lib/core/widgets/main_layout.dart
// Main layout scaffold: wraps pages with shared bottom navigation.
// FIXED: Nav bar overlays body via Stack — content scrolls behind it.
// No solid background from Scaffold.bottomNavigationBar.

import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../services/request_manager.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'bottom_nav_bar.dart';
import 'request_alert_modal.dart';

class MainLayout extends StatelessWidget {
  final Widget body;
  final int currentNavIndex;
  final PreferredSizeWidget? appBar;
  final FloatingActionButton? floatingActionButton;
  final Color? backgroundColor;
  final Function(int index, String routeName)? onNavTap;

  const MainLayout({
    super.key,
    required this.body,
    required this.currentNavIndex,
    this.appBar,
    this.floatingActionButton,
    this.backgroundColor,
    this.onNavTap,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: appBar,
      // ── NO bottomNavigationBar here — we overlay it in the Stack below
      body: Stack(
        fit: StackFit.expand, // ← FIX: Force Stack to fill the Scaffold body
        children: [
          // ── Main page content — explicitly fill the entire Stack area
          Positioned.fill(child: body), // ← FIX: body always fills the Stack
          // ── Floating nav bar overlay — transparent background, content shows through
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: BottomNavBar(
              currentIndex: currentNavIndex,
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
          // ── Minimized request floating indicator ──
          ValueListenableBuilder<bool>(
            valueListenable: RequestManager.instance.minimizedNotifier,
            builder: (context, isMinimized, _) {
              if (!isMinimized) return const SizedBox.shrink();
              return Positioned(
                // Position above the nav bar pill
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
    final manager = RequestManager.instance;
    final request = manager.request;
    if (request == null) return const SizedBox.shrink();

    return Material(
      color: Colors.transparent,
      child: GestureDetector(
        onTap: () {
          final req = manager.request;
          final onAccept = manager.onAccept;
          final onDecline = manager.onDecline;
          if (req == null || onAccept == null || onDecline == null) return;

          manager.minimizedNotifier.value = false;

          RequestAlertModal.show(
            request: req,
            onAccept: onAccept,
            onDecline: onDecline,
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                child: const Icon(LucideIcons.bell,
                    color: AppColors.navOrange, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Ride request from ${request.clientName}',
                      style: AppTypography.labelLg.copyWith(
                        color: Colors.white,
                        fontSize: 14,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tap to view details',
                      style: AppTypography.bodySm.copyWith(
                        color: const Color(0xFF94A3B8),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(LucideIcons.chevron_up,
                    color: Colors.white, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _defaultNavTap(BuildContext context, int index, String routeName) {
    if (index == currentNavIndex) return;
    print('[MainLayout] Default nav fallback for: $routeName');
  }
}