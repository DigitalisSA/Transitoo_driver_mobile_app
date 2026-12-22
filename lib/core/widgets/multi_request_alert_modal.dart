// lib/core/widgets/multi_request_alert_modal.dart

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
import 'package:driver_app/screens/top_up_to_accept_screen.dart';
import '../services/order_alert_sound_service.dart';
import '../services/points_gate_service.dart';
import 'points_gate_modal.dart';
import '../services/request_manager.dart';
import '../services/request_queue_manager.dart';
import '../services/active_delivery_store.dart';
import '../services/user_service.dart';
import '../theme/app_colors.dart';
import '../services/request_address_resolver.dart';
import '../theme/app_typography.dart';
import '../utils/currency_formatter.dart';
import 'custom_button.dart';
import '../l10n/app_localizations.dart';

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
  final Set<String> _cancelledByClientIds = {};

  @override
  void initState() {
    super.initState();
    _cancelledSub = NotificationService.instance.requestCancelledStream.listen(
      _onRequestCancelled,
    );
  }

  @override
  void dispose() {
    _cancelledSub?.cancel();
    super.dispose();
  }

  /// ★ THE FIX. Closes THIS dialog only, synchronously, and only while it
  /// is still the navigator's current route.
  ///
  /// Never use maybePop() for auto-close here: it is asynchronous and pops
  /// whatever is on TOP. Once WalletScreen / ActiveDeliveryScreen has been
  /// pushed, a stray maybePop (post-frame rebuild or delayed callback)
  /// removes THAT screen instead, leaving this dialog's empty barrier
  /// stuck over Home — the grey screen.
  void _closeIfCurrent() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isCurrent) {
      Navigator.of(context).pop();
    }
  }

  void _onRequestCancelled(String requestId) {
    if (!mounted) return;
    final queue = RequestQueueManager.instance.requests;
    if (!queue.any((r) => r.requestId == requestId)) return;
    setState(() => _cancelledByClientIds.add(requestId));
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      RequestQueueManager.instance.removeRequest(requestId);
      setState(() => _cancelledByClientIds.remove(requestId));
      _closeIfCurrent();
    });
  }

  void _handleMinimize() {
    final queue = RequestQueueManager.instance.requests;
    if (queue.isEmpty) {
      _closeIfCurrent();
      return;
    }
    RequestManager.instance.minimize(
      request: queue.first,
      onAccept: (r) => RequestQueueManager.instance.invokeAccept(r),
      onDecline: (r) => RequestQueueManager.instance.invokeDecline(r),
    );
    _closeIfCurrent();
  }

  Future<void> _acceptRequest(DriverRequest request) async {
    // Capture BEFORE any await — safe context use.
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    try {
      final driverId = await UserService.getDriverId();
      final token = await AuthService.getToken();
      final companyId = await UserService.getCompanyId();

      if (driverId == null || token == null) {
        throw Exception(l10n.authRequired);
      }

      // ═══════════════════════════════════════════════════════
      // POINTS GATE — before ANY assignment call.
      // Freelance only; required = order price / fcfaPerPoint.
      // ═══════════════════════════════════════════════════════
      var gate = await PointsGateService.checkBeforeAccept(request: request);
      while (!gate.canAccept) {
        if (!mounted) return;
        final action = await PointsGateModal.show(context, gate);
        if (!mounted) return;

        if (action == PointsGateAction.retry) {
          gate = await PointsGateService.checkBeforeAccept(request: request);
          continue;
        }

        // 1) Close the offer locally (queue listener stops the ring
        //    when this was the only waiting request).
        RequestQueueManager.instance.removeRequest(request.requestId);
        if (RequestManager.instance.request?.requestId == request.requestId) {
          RequestManager.instance.dismiss();
        }

        // 2) Other offers still waiting? Keep them reachable through
        //    the minimized chip while the driver is paying.
        final remaining = RequestQueueManager.instance.requests;
        if (remaining.isNotEmpty) {
          RequestManager.instance.minimize(
            request: remaining.first,
            onAccept: (r) => RequestQueueManager.instance.invokeAccept(r),
            onDecline: (r) => RequestQueueManager.instance.invokeDecline(r),
          );
        }

        // 3) ★ Grey-barrier fix preserved: close THIS dialog
        //    synchronously BEFORE pushing anything.
        _closeIfCurrent();

        // 4) ★ DYNAMIC RESUME: TopUpToAcceptScreen pre-fills the exact
        //    missing amount, watches order availability during payment,
        //    then auto-accepts and opens ActiveDeliveryScreen — or shows
        //    a clear "taken/cancelled" message (points stay safe).
        //    NOTE: allowRequestAgain is NOT called here anymore — the
        //    screen calls it on abandon, so a re-broadcast cannot stack
        //    a new alert modal on top of the payment flow.
        if (action == PointsGateAction.topUpWallet) {
          final navContext = NavigationService.currentContext;
          if (navContext != null) {
            Navigator.of(navContext).push(
              MaterialPageRoute(
                builder:
                    (_) => TopUpToAcceptScreen(request: request, gate: gate),
              ),
            );
          }
        }
        return; // ← never reach assignDriver when blocked
      }

      // ═══════════════════════════════════════════════════════
      // Gate passed (or non-freelance) → original flow.
      // ═══════════════════════════════════════════════════════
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
            clientPrice: apiData['price']?.toString() ?? request.clientPrice,
          );
        }

        final resolved = await RequestAddressResolver.resolveForRequest(
          enriched,
          languageCode: lang,
        );
        enriched = enriched.copyWith(
          pickupAddressName: resolved.pickup,
          dropoffAddressName: resolved.dropoff,
        );

        // ★ Persist client identity + addresses → survives app kill / re-login.
        await ActiveDeliveryStore.save(driverId: driverId, request: enriched);

        await RequestQueueManager.instance.invokeAccept(enriched);
        RequestQueueManager.instance.clear();
        RequestManager.instance.dismiss();

        if (!mounted) return;
        _closeIfCurrent(); // synchronous close, THEN push delivery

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
        throw Exception(result['message'] ?? l10n.requestAlreadyTaken);
      }
    } catch (e, st) {
      print('[MultiRequestAlertModal] Accept error: $e\n$st');
      if (!mounted) return;
      final raw = e.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).backendMessage(raw)),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );
      RequestQueueManager.instance.removeRequest(request.requestId);
      _closeIfCurrent();
    }
  }

  Future<void> _declineRequest(DriverRequest request) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      builder:
          (_) => _CancellationSheet(
            request: request,
            onCancelled: () {
              RequestQueueManager.instance.removeRequest(request.requestId);
              _closeIfCurrent();
            },
          ),
    );
  }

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
            // ★ Guarded self-close only. The old unguarded maybePop()
            // popped whatever was on top — it killed WalletScreen right
            // after the points-gate "Top Up" push (grey barrier bug).
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _closeIfCurrent(),
            );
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
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                          itemCount: requests.length,
                          separatorBuilder:
                              (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final req = requests[index];
                            return _RequestCard(
                              key: ValueKey(req.requestId),
                              request: req,
                              isExpanded: expandedId == req.requestId,
                              isCancelled: _cancelledByClientIds.contains(
                                req.requestId,
                              ),
                              onExpand:
                                  () => RequestQueueManager.instance.expand(
                                    req.requestId,
                                  ),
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
    final l10n = AppLocalizations.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
      decoration: const BoxDecoration(color: AppColors.deepNavy),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.navOrange.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppColors.navOrange.withOpacity(0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      LucideIcons.bell,
                      size: 14,
                      color: AppColors.navOrange,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      count > 1 ? l10n.newRequests(count) : l10n.newRequest,
                      style: AppTypography.labelMd.copyWith(
                        color: AppColors.navOrange,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.08,
                      ),
                    ),
                  ],
                ),
              ),
              // Mute toggle + minimize, side by side.
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder<bool>(
                    valueListenable:
                        OrderAlertSoundService.instance.mutedNotifier,
                    builder: (context, muted, _) {
                      return GestureDetector(
                        onTap:
                            () => OrderAlertSoundService.instance.toggleMute(),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            muted ? LucideIcons.volume_x : LucideIcons.volume_2,
                            color: muted ? AppColors.navOrange : Colors.white70,
                            size: 18,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _handleMinimize,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        LucideIcons.chevron_down,
                        color: Colors.white70,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            count > 1 ? l10n.chooseRequestToAccept : l10n.newRideRequest,
            style: AppTypography.headlineLg.copyWith(
              color: AppColors.onPrimary,
              fontSize: 22,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            count > 1 ? l10n.compareBeforeAccepting : l10n.clientNeedsRide,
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
// REQUEST CARD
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

  // One resolver for every surface. Explicit usable address fields win;
  // otherwise the coordinates are reverse-geocoded into a REAL
  // street/city name (cached, in the driver's language). Failures return
  // null → the build shows the localized fallback and a later rebuild
  // can retry. Placeholders and raw coordinate strings are never
  // displayed as addresses.
  Future<void> _loadAddresses() async {
    final lang = Localizations.localeOf(context).languageCode;
    final resolved = await RequestAddressResolver.resolveForRequest(
      widget.request,
      languageCode: lang,
    );
    if (!mounted) return;
    setState(() {
      _pickupAddress = resolved.pickup;
      _dropoffAddress = resolved.dropoff;
      _isGeocoding = false;
    });
  }

  /// LOCALIZED: the model's 'Unknown' sentinel never reaches the UI.
  String _clientName(AppLocalizations l10n) {
    final n = widget.request.clientName.trim();
    if (n.isEmpty || n == 'Unknown') return l10n.unknownClient;
    return n;
  }

  String get _initials {
    final raw = widget.request.clientName.trim();
    if (raw.isEmpty || raw == 'Unknown') return '?';
    final parts = raw.split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    return parts
        .take(2)
        .map((p) => p.isNotEmpty ? p[0].toUpperCase() : '')
        .join();
  }

  String _priceDisplay(AppLocalizations l10n) {
    final raw = widget.request.clientPrice.trim();
    if (raw.isEmpty || raw == 'N/A') return l10n.notAvailable;
    try {
      final cleaned = raw.replaceAll(RegExp(r'[^\d.]'), '');
      final parsed = double.tryParse(cleaned);
      if (parsed != null) return CurrencyFormatter.formatFCFA(parsed);
    } catch (_) {}
    return raw;
  }

  /// LOCALIZED: 'N/A' phone sentinel → N/A / N/D.
  String _phoneDisplay(AppLocalizations l10n) {
    final p = widget.request.clientPhone.trim();
    if (p.isEmpty || p == 'N/A') return l10n.notAvailable;
    return p;
  }

  String get _timeAgo {
    final l10n = AppLocalizations.of(context);
    final received = widget.request.receivedAt;
    if (received == null) return '';
    final diff = DateTime.now().difference(received);
    if (diff.inSeconds < 60) return l10n.secondsAgo(diff.inSeconds);
    if (diff.inMinutes < 60) return l10n.minutesAgo(diff.inMinutes);
    return l10n.hoursAgo(diff.inHours);
  }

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
          color:
              widget.isExpanded
                  ? AppColors.fleetGreen.withOpacity(0.4)
                  : AppColors.outlineVariant.withOpacity(0.4),
          width: widget.isExpanded ? 1.5 : 1,
        ),
        boxShadow:
            widget.isExpanded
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

  Widget _buildSummary() {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _clientName(l10n),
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
                  text:
                      _isGeocoding
                          ? l10n.loadingPickup
                          : (_pickupAddress ?? l10n.unknownLocation),
                ),
                const SizedBox(height: 4),
                _buildAddressLine(
                  icon: LucideIcons.flag,
                  color: AppColors.error,
                  text:
                      _isGeocoding
                          ? l10n.loadingDropoff
                          : (_dropoffAddress ?? l10n.unknownLocation),
                ),
                const SizedBox(height: 8),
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
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 92,
                child: Text(
                  _priceDisplay(l10n),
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

  Widget _buildExpandedDetails() {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      child: Column(
        children: [
          _detailRow(LucideIcons.phone, l10n.phone, _phoneDisplay(l10n)),
          const SizedBox(height: 8),
          _detailRow(
            LucideIcons.banknote,
            l10n.price,
            _priceDisplay(l10n),
            valueColor: AppColors.fleetGreen,
          ),
        ],
      ),
    );
  }

  Widget _detailRow(
    IconData icon,
    String label,
    String value, {
    Color? valueColor,
  }) {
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

  Widget _buildActions() {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Column(
        children: [
          CustomButton(
            text: _isAccepting ? l10n.accepting : l10n.acceptRequest,
            onPressed:
                (_isAccepting || _isDeclining)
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
              onPressed:
                  (_isAccepting || _isDeclining)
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
              child:
                  _isDeclining
                      ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.error,
                        ),
                      )
                      : Text(
                        l10n.cancelRequest,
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

  Widget _buildCancelledCard() {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.error.withOpacity(0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.error.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(
            LucideIcons.circle_alert,
            color: AppColors.error,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              l10n.clientCancelledNamed(_clientName(l10n)),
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
// CANCELLATION SHEET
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

  /// Defensive parsing: the API may send numeric ids — a raw `as String`
  /// cast would throw and silently empty the reason list.
  factory _CancellationReason.fromJson(Map<String, dynamic> json) =>
      _CancellationReason(
        id: json['id']?.toString() ?? '',
        code: json['code']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
      );
}

class _CancellationSheet extends StatefulWidget {
  final DriverRequest request;
  final VoidCallback onCancelled;

  const _CancellationSheet({required this.request, required this.onCancelled});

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
              data
                  .map(
                    (j) =>
                        _CancellationReason.fromJson(j as Map<String, dynamic>),
                  )
                  .where((r) => r.id.isNotEmpty)
                  .toList();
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
    final comment =
        _commentController.text.trim().isEmpty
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
      await RequestQueueManager.instance.invokeDecline(widget.request);
      Navigator.pop(context);
      widget.onCancelled();
    } else {
      setState(() => _isSubmitting = false);
      final l10n = AppLocalizations.of(context);
      final msg = result['message']?.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            (msg != null && msg.isNotEmpty)
                ? l10n.backendMessage(msg)
                : l10n.failedToCancel,
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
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
              l10n.declineRequest,
              style: AppTypography.headlineMd.copyWith(fontSize: 20),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.selectCancellationReason,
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
                    const Icon(
                      LucideIcons.triangle_alert,
                      size: 48,
                      color: AppColors.navOrange,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.noCancellationReasons,
                      style: AppTypography.labelLg,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.tryAgainOrContactSupport,
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else ...[
              ..._reasons.map(
                (r) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildReasonTile(r),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _commentController,
                decoration: InputDecoration(
                  labelText: l10n.additionalCommentOptional,
                  hintText: l10n.addMoreDetailsCancellation,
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
                  child:
                      _isSubmitting
                          ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                          : Text(
                            l10n.confirmCancellation,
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
                onPressed: _isSubmitting ? null : () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppColors.outline),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  l10n.back,
                  style: AppTypography.labelLg.copyWith(
                    color: AppColors.onSurface,
                  ),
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
          color:
              isSelected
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
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w400,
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
              child:
                  isSelected
                      ? const Icon(
                        LucideIcons.check,
                        size: 14,
                        color: Colors.white,
                      )
                      : null,
            ),
          ],
        ),
      ),
    );
  }
}
