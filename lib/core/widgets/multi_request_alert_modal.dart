// lib/core/widgets/multi_request_alert_modal.dart
//
// Multi-request selection modal.
//
// PROBLEM
// ───────
// The previous flow opened one RequestAlertModal per incoming request.
// When several requests arrived in quick succession, dialogs stacked on
// top of each other and the driver had no way to compare them.
//
// SOLUTION
// ────────
// This modal reads from RequestQueueManager and renders every pending
// request as an expandable card. The driver can compare price, distance,
// ETA and addresses side-by-side, then tap to expand and accept/decline
// the one that suits them best.
//
// The accept/decline API calls are IDENTICAL to RequestAlertModal — only
// the presentation layer changed.

import 'dart:async';
import 'package:driver_app/screens/active_delivery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:latlong2/latlong.dart';
import '../models/driver_request.dart';
import '../services/auth_service.dart';
import '../services/geocoding_service.dart';
import '../services/navigation_service.dart';
import '../services/notification_service.dart';
import '../services/order_service.dart';
import '../services/request_manager.dart';
import '../services/request_queue_manager.dart';
import '../services/user_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../utils/currency_formatter.dart';
import 'custom_button.dart';

// ═══════════════════════════════════════════════════════════════════
// MultiRequestAlertModal
// ═══════════════════════════════════════════════════════════════════

class MultiRequestAlertModal extends StatefulWidget {
  const MultiRequestAlertModal({super.key});

  static Future<void> show() async {
    final context = NavigationService.currentContext;
    if (context == null) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.55),
      useSafeArea: true,
      builder: (_) => const MultiRequestAlertModal(),
    );
  }

  @override
  State<MultiRequestAlertModal> createState() => _MultiRequestAlertModalState();
}

class _MultiRequestAlertModalState extends State<MultiRequestAlertModal> {
  StreamSubscription<String>? _cancelledSub;

  /// Request IDs that the client has cancelled — shown briefly with a
  /// banner before being removed from the queue.
  final Set<String> _cancelledByClientIds = {};

  @override
  void initState() {
    super.initState();
    _cancelledSub = NotificationService.instance.requestCancelledStream
        .listen(_onRequestCancelled);
  }

  @override
  void dispose() {
    _cancelledSub?.cancel();
    super.dispose();
  }

  void _onRequestCancelled(String requestId) {
    if (!mounted) return;
    final queue = RequestQueueManager.instance.requests;
    if (!queue.any((r) => r.requestId == requestId)) return;

    setState(() => _cancelledByClientIds.add(requestId));

    // Give the driver a moment to see the cancellation banner, then
    // drop the request from the queue.
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      RequestQueueManager.instance.removeRequest(requestId);
      setState(() => _cancelledByClientIds.remove(requestId));
      if (RequestQueueManager.instance.isEmpty) {
        Navigator.of(context).maybePop();
      }
    });
  }

  void _handleMinimize() {
    final queue = RequestQueueManager.instance.requests;
    if (queue.isEmpty) {
      Navigator.of(context).maybePop();
      return;
    }
    // Store the first request so the floating chip has something to show.
    // The chip's onTap reopens THIS modal, which reads the full queue —
    // so no request is lost.
    RequestManager.instance.minimize(
      request: queue.first,
      onAccept: (r) => RequestQueueManager.instance.invokeAccept(r),
      onDecline: (r) => RequestQueueManager.instance.invokeDecline(r),
    );
    Navigator.of(context).maybePop();
  }

  // ─── Accept flow (identical API calls to RequestAlertModal) ──────────

  Future<void> _acceptRequest(DriverRequest request) async {
    try {
      final driverId = await UserService.getDriverId();
      final token = await AuthService.getToken();
      final companyId = await UserService.getCompanyId();
      if (driverId == null || token == null) {
        throw Exception('Authentication required');
      }

      final result = await OrderService.assignDriver(
        orderId: request.requestId,
        driverId: driverId,
        token: token,
        companyId: companyId,
      );
      print('[MultiRequestAlertModal] assignDriver result: $result');

      if (result['success'] == true) {
        final outerData = result['data'] as Map<String, dynamic>?;
        final apiData = outerData?['data'] as Map<String, dynamic>?;

        DriverRequest enriched = request;
        if (apiData != null) {
          double? parseDouble(dynamic v) {
            if (v == null) return null;
            if (v is double) return v;
            if (v is int) return v.toDouble();
            if (v is String) return double.tryParse(v);
            return null;
          }

          int? parseInt(dynamic v) {
            if (v == null) return null;
            if (v is int) return v;
            if (v is double) return v.toInt();
            if (v is String) return int.tryParse(v);
            return null;
          }

          final pickupLat = parseDouble(apiData['pickupLat']);
          final pickupLng = parseDouble(apiData['pickupLng']);
          final dropoffLat = parseDouble(apiData['dropoffLat']);
          final dropoffLng = parseDouble(apiData['dropoffLng']);

          enriched = request.copyWith(
            pickupLocation:
                (pickupLat != null && pickupLng != null)
                    ? LatLng(pickupLat, pickupLng)
                    : request.pickupLocation,
            dropoffLocation:
                (dropoffLat != null && dropoffLng != null)
                    ? LatLng(dropoffLat, dropoffLng)
                    : request.dropoffLocation,
            distanceKm: parseDouble(apiData['distanceKm']),
            etaMinutes: parseInt(apiData['durationMinutes']),
            clientPrice:
                apiData['price']?.toString() ?? request.clientPrice,
          );
        }

        // Invoke the caller's accept hook (e.g. mark driver as busy).
        await RequestQueueManager.instance.invokeAccept(enriched);

        // The driver is now busy — discard any remaining offers.
        RequestQueueManager.instance.clear();
        RequestManager.instance.dismiss();

        if (!mounted) return;
        Navigator.of(context).pop(); // close multi-modal

        // Navigate to the active delivery screen.
        final navContext = NavigationService.currentContext;
        if (navContext != null) {
          Navigator.of(navContext).push(
            MaterialPageRoute(
              builder: (_) => ActiveDeliveryScreen(request: enriched),
              fullscreenDialog: false,
            ),
          );
        }
      } else {
        throw Exception(result['message'] ?? 'Request already taken');
      }
    } catch (e, st) {
      print('[MultiRequestAlertModal] Accept error: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );
      // Remove the failed request — it's no longer actionable.
      RequestQueueManager.instance.removeRequest(request.requestId);
      if (RequestQueueManager.instance.isEmpty) {
        Navigator.of(context).maybePop();
      }
    }
  }

  // ─── Decline flow (opens cancellation sheet, same as RequestAlertModal) ──

  Future<void> _declineRequest(DriverRequest request) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      builder: (_) => _CancellationSheet(
        request: request,
        onCancelled: () {
          // Remove from queue after successful cancellation.
          RequestQueueManager.instance.removeRequest(request.requestId);
          if (RequestQueueManager.instance.isEmpty && mounted) {
            Navigator.of(context).maybePop();
          }
        },
      ),
    );
  }

  // ─── Build ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ValueListenableBuilder<List<DriverRequest>>(
        valueListenable: RequestQueueManager.instance.queueNotifier,
        builder: (context, requests, _) {
          if (requests.isEmpty) {
            // Queue drained (e.g. client cancelled the last one) — close.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) Navigator.of(context).maybePop();
            });
            return const SizedBox.shrink();
          }
          return ValueListenableBuilder<String?>(
            valueListenable:
                RequestQueueManager.instance.expandedRequestNotifier,
            builder: (context, expandedId, _) {
              return Container(
                constraints: const BoxConstraints(maxWidth: 440),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.18),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildHeader(requests.length),
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          padding:
                              const EdgeInsets.fromLTRB(12, 8, 12, 16),
                          itemCount: requests.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final req = requests[index];
                            return _RequestCard(
                              key: ValueKey(req.requestId),
                              request: req,
                              isExpanded: expandedId == req.requestId,
                              isCancelled: _cancelledByClientIds
                                  .contains(req.requestId),
                              onExpand: () => RequestQueueManager.instance
                                  .expand(req.requestId),
                              onAccept: () => _acceptRequest(req),
                              onDecline: () => _declineRequest(req),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildHeader(int count) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
      decoration: const BoxDecoration(color: AppColors.deepNavy),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Badge: "3 NEW REQUESTS" / "NEW REQUEST"
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.navOrange.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: AppColors.navOrange.withOpacity(0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.bell,
                        size: 14, color: AppColors.navOrange),
                    const SizedBox(width: 6),
                    Text(
                      count > 1 ? '$count NEW REQUESTS' : 'NEW REQUEST',
                      style: AppTypography.labelMd.copyWith(
                        color: AppColors.navOrange,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.08,
                      ),
                    ),
                  ],
                ),
              ),
              // Minimize button
              GestureDetector(
                onTap: _handleMinimize,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(LucideIcons.chevron_down,
                      color: Colors.white70, size: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            count > 1 ? 'Choose a request to accept' : 'New ride request',
            style: AppTypography.headlineLg.copyWith(
              color: AppColors.onPrimary,
              fontSize: 22,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            count > 1
                ? 'Compare price, distance and ETA before accepting'
                : 'A client needs a ride in your area',
            style: AppTypography.bodySm.copyWith(
              color: const Color(0xFF94A3B8),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// REQUEST CARD — one per pending request, expandable to reveal actions
// ═══════════════════════════════════════════════════════════════════

class _RequestCard extends StatefulWidget {
  final DriverRequest request;
  final bool isExpanded;
  final bool isCancelled;
  final VoidCallback onExpand;
  final Future<void> Function() onAccept;
  final Future<void> Function() onDecline;

  const _RequestCard({
    super.key,
    required this.request,
    required this.isExpanded,
    required this.isCancelled,
    required this.onExpand,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  String? _pickupAddress;
  String? _dropoffAddress;
  bool _isGeocoding = true;
  bool _isAccepting = false;
  bool _isDeclining = false;

  @override
  void initState() {
    super.initState();
    _loadAddresses();
  }

  // ─── Geocoding (same priority logic as RequestAlertModal) ───────────

  Future<void> _loadAddresses() async {
    final req = widget.request;

    // Priority 1: pre-parsed address fields from the payload
    final hasPickup = req.pickupAddressName != null &&
        req.pickupAddressName!.isNotEmpty &&
        req.pickupAddressName != 'Pickup Location';
    final hasDropoff = req.dropoffAddressName != null &&
        req.dropoffAddressName!.isNotEmpty &&
        req.dropoffAddressName != 'Drop-off Location';

    if (hasPickup && hasDropoff) {
      _pickupAddress = _buildAddress(req.pickupAddressName,
          req.pickupAddressStreet, req.pickupAddressCity);
      _dropoffAddress = _buildAddress(req.dropoffAddressName,
          req.dropoffAddressStreet, req.dropoffAddressCity);
      if (mounted) setState(() => _isGeocoding = false);
      return;
    }

    // Priority 2: reverse geocode from coordinates
    if (req.pickupLocation != null || req.dropoffLocation != null) {
      try {
        final results = await Future.wait([
          req.pickupLocation != null
              ? GeocodingService.reverseGeocode(
                  req.pickupLocation!.latitude,
                  req.pickupLocation!.longitude,
                )
              : Future.value(null),
          req.dropoffLocation != null
              ? GeocodingService.reverseGeocode(
                  req.dropoffLocation!.latitude,
                  req.dropoffLocation!.longitude,
                )
              : Future.value(null),
        ]);
        if (mounted) {
          setState(() {
            _pickupAddress = results[0] ?? 'Nearby location';
            _dropoffAddress = results[1] ?? 'Nearby location';
            _isGeocoding = false;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _pickupAddress = 'Nearby location';
            _dropoffAddress = 'Nearby location';
            _isGeocoding = false;
          });
        }
      }
    } else {
      if (mounted) {
        setState(() {
          _pickupAddress = 'Nearby location';
          _dropoffAddress = 'Nearby location';
          _isGeocoding = false;
        });
      }
    }
  }

  String _buildAddress(String? name, String? street, String? city) {
    final parts = <String>[];
    if (name != null && name.isNotEmpty) parts.add(name);
    if (street != null && street.isNotEmpty) parts.add(street);
    if (city != null && city.isNotEmpty) parts.add(city);
    return parts.isNotEmpty ? parts.join(', ') : 'Unknown location';
  }

  // ─── Display helpers ────────────────────────────────────────────────

  String get _initials {
    final parts = widget.request.clientName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    return parts
        .take(2)
        .map((p) => p.isNotEmpty ? p[0].toUpperCase() : '')
        .join();
  }

  String get _priceDisplay {
    try {
      final cleaned =
          widget.request.clientPrice.replaceAll(RegExp(r'[^\d.]'), '');
      final parsed = double.tryParse(cleaned);
      if (parsed != null) return CurrencyFormatter.formatFCFA(parsed);
    } catch (_) {}
    return widget.request.clientPrice;
  }

  String get _timeAgo {
    final received = widget.request.receivedAt;
    if (received == null) return '';
    final diff = DateTime.now().difference(received);
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }

  // ─── Build ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (widget.isCancelled) {
      return _buildCancelledCard();
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: widget.isExpanded
              ? AppColors.fleetGreen.withOpacity(0.4)
              : AppColors.outlineVariant.withOpacity(0.4),
          width: widget.isExpanded ? 1.5 : 1,
        ),
        boxShadow: widget.isExpanded
            ? [
                BoxShadow(
                  color: AppColors.fleetGreen.withOpacity(0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: widget.isExpanded ? null : widget.onExpand,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSummary(),
              if (widget.isExpanded) ...[
                Container(height: 1, color: const Color(0xFFE5E7EB)),
                _buildExpandedDetails(),
                _buildActions(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Collapsed summary — always visible. Shows client, addresses, stats, price.
  Widget _buildSummary() {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Avatar with initials
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: AppColors.deepNavy,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              _initials,
              style: AppTypography.labelLg.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Name + addresses + stats
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.request.clientName,
                  style: AppTypography.labelLg.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                _buildAddressLine(
                  icon: LucideIcons.map_pin,
                  color: AppColors.navOrange,
                  text: _isGeocoding
                      ? 'Loading pickup...'
                      : (_pickupAddress ?? 'Unknown'),
                ),
                const SizedBox(height: 4),
                _buildAddressLine(
                  icon: LucideIcons.flag,
                  color: AppColors.error,
                  text: _isGeocoding
                      ? 'Loading drop-off...'
                      : (_dropoffAddress ?? 'Unknown'),
                ),
                const SizedBox(height: 8),
                // Stats row: distance · ETA · time ago
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  children: [
                    if (widget.request.distanceKm != null)
                      _buildStatChip(
                        LucideIcons.map,
                        '${widget.request.distanceKm!.toStringAsFixed(1)} km',
                      ),
                    if (widget.request.etaMinutes != null)
                      _buildStatChip(
                        LucideIcons.clock,
                        '${widget.request.etaMinutes} min',
                      ),
                    _buildStatChip(LucideIcons.history, _timeAgo),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Price (right-aligned, big, fleet-green)
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 92,
                child: Text(
                  _priceDisplay,
                  style: AppTypography.labelLg.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.fleetGreen,
                  ),
                  textAlign: TextAlign.right,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!widget.isExpanded) ...[
                const SizedBox(height: 6),
                const Icon(
                  LucideIcons.chevron_down,
                  size: 16,
                  color: AppColors.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAddressLine({
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: AppTypography.bodySm.copyWith(
              fontSize: 12,
              color: AppColors.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildStatChip(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 11, color: AppColors.onSurfaceVariant),
        const SizedBox(width: 3),
        Text(
          text,
          style: AppTypography.labelMd.copyWith(
            fontSize: 11,
            color: AppColors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// Extra details shown only when expanded.
  Widget _buildExpandedDetails() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      child: Column(
        children: [
          _detailRow(
            LucideIcons.phone,
            'Phone',
            widget.request.clientPhone,
          ),
          const SizedBox(height: 8),
          _detailRow(
            LucideIcons.banknote,
            'Price',
            _priceDisplay,
            valueColor: AppColors.fleetGreen,
          ),
        ],
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value,
      {Color? valueColor}) {
    return Row(
      children: [
        Icon(icon, size: 14, color: AppColors.onSurfaceVariant),
        const SizedBox(width: 8),
        Text(
          label,
          style: AppTypography.labelMd.copyWith(
            color: AppColors.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            style: AppTypography.bodySm.copyWith(
              fontWeight: FontWeight.w600,
              color: valueColor ?? AppColors.onSurface,
            ),
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  /// Accept + Cancel buttons shown when expanded.
  Widget _buildActions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Column(
        children: [
          CustomButton(
            text: _isAccepting ? 'Accepting...' : 'Accept Request',
            onPressed: (_isAccepting || _isDeclining)
                ? null
                : () async {
                    setState(() => _isAccepting = true);
                    await widget.onAccept();
                    if (mounted) setState(() => _isAccepting = false);
                  },
            isLoading: _isAccepting,
            backgroundColor: AppColors.fleetGreen,
            textColor: AppColors.onPrimary,
            height: 48,
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: OutlinedButton(
              onPressed: (_isAccepting || _isDeclining)
                  ? null
                  : () async {
                      setState(() => _isDeclining = true);
                      await widget.onDecline();
                      if (mounted) setState(() => _isDeclining = false);
                    },
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppColors.error, width: 1.5),
                foregroundColor: AppColors.error,
                backgroundColor: AppColors.error.withOpacity(0.06),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: _isDeclining
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.error,
                      ),
                    )
                  : Text(
                      'Cancel Request',
                      style: AppTypography.labelLg.copyWith(
                        color: AppColors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// Card variant shown briefly when the client cancels a request.
  Widget _buildCancelledCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.error.withOpacity(0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.error.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(LucideIcons.circle_alert,
              color: AppColors.error, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Client cancelled: ${widget.request.clientName}',
              style: AppTypography.bodySm.copyWith(
                color: AppColors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// CANCELLATION SHEET — same flow as RequestAlertModal's sheet.
// Extracted here so the multi-modal can reuse it without depending on
// the single-request modal's private state.
// ═══════════════════════════════════════════════════════════════════

class _CancellationReason {
  final String id;
  final String code;
  final String label;
  _CancellationReason({
    required this.id,
    required this.code,
    required this.label,
  });
  factory _CancellationReason.fromJson(Map<String, dynamic> json) =>
      _CancellationReason(
        id: json['id'] as String,
        code: json['code'] as String,
        label: json['label'] as String,
      );
}

class _CancellationSheet extends StatefulWidget {
  final DriverRequest request;
  final VoidCallback onCancelled;

  const _CancellationSheet({
    required this.request,
    required this.onCancelled,
  });

  @override
  State<_CancellationSheet> createState() => _CancellationSheetState();
}

class _CancellationSheetState extends State<_CancellationSheet> {
  List<_CancellationReason> _reasons = [];
  _CancellationReason? _selected;
  final TextEditingController _commentController = TextEditingController();
  bool _isLoading = true;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _loadReasons();
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _loadReasons() async {
    try {
      final token = await AuthService.getToken();
      if (token == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      final result = await OrderService.getCancellationReasons(token: token);
      if (!mounted) return;
      if (result['success'] == true && result['data'] != null) {
        final data = result['data'] as List;
        setState(() {
          _reasons =
              data.map((j) => _CancellationReason.fromJson(j)).toList();
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      print('[MultiRequestAlertModal] loadReasons error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _submit() async {
    if (_selected == null || _isSubmitting) return;
    setState(() => _isSubmitting = true);

    final token = await AuthService.getToken();
    if (token == null) {
      if (mounted) setState(() => _isSubmitting = false);
      return;
    }
    final comment = _commentController.text.trim().isEmpty
        ? _selected!.label
        : _commentController.text.trim();

    final result = await OrderService.cancelOrder(
      orderId: widget.request.requestId,
      reasonId: _selected!.id,
      comment: comment,
      token: token,
    );
    if (!mounted) return;

    if (result['success'] == true) {
      // Invoke the caller's decline hook.
      await RequestQueueManager.instance.invokeDecline(widget.request);
      Navigator.pop(context); // close sheet
      widget.onCancelled();
    } else {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(result['message']?.toString() ?? 'Failed to cancel'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        top: 24,
        left: 24,
        right: 24,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Cancel Request',
              style: AppTypography.headlineMd.copyWith(fontSize: 20),
            ),
            const SizedBox(height: 8),
            Text(
              'Select a reason for cancelling this request',
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_reasons.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    const Icon(LucideIcons.triangle_alert,
                        size: 48, color: AppColors.navOrange),
                    const SizedBox(height: 12),
                    Text(
                      'No cancellation reasons available',
                      style: AppTypography.labelLg,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else ...[
              ..._reasons.map((r) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _buildReasonTile(r),
                  )),
              const SizedBox(height: 16),
              TextField(
                controller: _commentController,
                decoration: InputDecoration(
                  labelText: 'Additional comment (optional)',
                  hintText: 'Add more details about cancellation',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  filled: true,
                  fillColor: AppColors.surfaceContainerLow,
                ),
                maxLines: 3,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed:
                      (_selected != null && !_isSubmitting) ? _submit : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.error,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: AppColors.outline,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'Confirm Cancellation',
                          style: AppTypography.labelLg.copyWith(
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(
                onPressed:
                    _isSubmitting ? null : () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppColors.outline),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  'Back',
                  style: AppTypography.labelLg
                      .copyWith(color: AppColors.onSurface),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReasonTile(_CancellationReason reason) {
    final isSelected = _selected?.id == reason.id;
    return GestureDetector(
      onTap: () => setState(() => _selected = reason),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.error.withOpacity(0.10)
              : AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.error : AppColors.outlineVariant,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                reason.label,
                style: AppTypography.bodyMd.copyWith(
                  color: AppColors.onSurface,
                  fontWeight:
                      isSelected ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
            const SizedBox(width: 12),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? AppColors.error : AppColors.outline,
                  width: 2,
                ),
                color: isSelected ? AppColors.error : Colors.transparent,
              ),
              child: isSelected
                  ? const Icon(LucideIcons.check,
                      size: 14, color: Colors.white)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}