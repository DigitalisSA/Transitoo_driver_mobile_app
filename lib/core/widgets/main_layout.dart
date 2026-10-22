// lib/core/widgets/main_layout.dart
// Main layout scaffold: wraps pages with shared bottom navigation.
//
// UPDATED: the minimized request chip now reopens MultiRequestAlertModal
// (which reads from RequestQueueManager) so the driver can choose between
// ALL pending requests — not just the first one that was minimized.
// The chip also shows a live count badge when there is more than one
// request waiting.
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../models/driver_request.dart';
import '../services/request_manager.dart';
import '../services/request_queue_manager.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'bottom_nav_bar.dart';
import 'multi_request_alert_modal.dart';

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
        fit: StackFit.expand,
        children: [
          // ── Main page content ──
          Positioned.fill(child: body),
          // ── Floating nav bar overlay ──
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

  /// Minimized chip. Reads the live queue from RequestQueueManager so it
  /// shows the correct count and reopens the full multi-request modal
  /// (not the old single modal) when tapped.
  Widget _buildMinimizedRequestChip(BuildContext context) {
    return ValueListenableBuilder<List<DriverRequest>>(
      valueListenable: RequestQueueManager.instance.queueNotifier,
      builder: (context, queue, _) {
        final count = queue.length;
        final firstName =
            queue.isNotEmpty ? queue.first.clientName : '';

        return Material(
          color: Colors.transparent,
          child: GestureDetector(
            onTap: () {
              // Reopen the multi-request modal — it reads the full queue.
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
                          count > 1
                              ? '$count ride requests waiting'
                              : 'Ride request from $firstName',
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
                  // Count badge when more than one request is waiting,
                  // otherwise a chevron icon.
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
                      child: const Icon(LucideIcons.chevron_up,
                          color: Colors.white, size: 18),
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
    if (index == currentNavIndex) return;
    print('[MainLayout] Default nav fallback for: $routeName');
  }
}