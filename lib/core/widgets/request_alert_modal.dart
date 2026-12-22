// lib/core/widgets/request_alert_modal.dart
//
// LEGACY single-request modal. Superseded by MultiRequestAlertModal
// (NotificationService routes new offers to the queue), but kept for
// direct/minimized flows — so it gets the SAME localization treatment.
//
// FULLY LOCALIZED: labels, hints, fallbacks, cancellation sheet and
// every backend/service error (AppLocalizations.backendMessage).
// Model sentinels ('Unknown', 'N/A') are translated at DISPLAY time
// only — the API contract is untouched.
import 'package:driver_app/screens/active_delivery_screen.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../models/driver_request.dart';
import '../services/active_delivery_store.dart';
import '../services/auth_service.dart';
import '../services/navigation_service.dart';
import '../services/order_service.dart';
import '../services/request_manager.dart';
import '../services/user_service.dart';
import '../services/geocoding_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../utils/currency_formatter.dart';
import 'custom_button.dart';
import 'dart:async';
import '../services/notification_service.dart';
import 'package:driver_app/screens/top_up_to_accept_screen.dart';
import '../services/points_gate_service.dart';
import '../services/request_queue_manager.dart';
import 'points_gate_modal.dart';
import '../services/request_address_resolver.dart';
import '../l10n/app_localizations.dart';

class CancellationReason {
  final String id;
  final String code;
  final String label;

  CancellationReason({
    required this.id,
    required this.code,
    required this.label,
  });

  /// Defensive parsing: the API may send numeric ids — a raw `as String`
  /// cast would throw and silently empty the whole reason list.
  factory CancellationReason.fromJson(Map<String, dynamic> json) {
    return CancellationReason(
      id: json['id']?.toString() ?? '',
      code: json['code']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
    );
  }
}

class RequestAlertModal extends StatefulWidget {
  final DriverRequest request;
  final Future<void> Function(DriverRequest) onAccept;
  final Future<void> Function(DriverRequest) onDecline;

  const RequestAlertModal({
    super.key,
    required this.request,
    required this.onAccept,
    required this.onDecline,
  });

  static Future<void> show({
    required DriverRequest request,
    required Future<void> Function(DriverRequest) onAccept,
    required Future<void> Function(DriverRequest) onDecline,
  }) async {
    final context = NavigationService.currentContext;
    if (context == null) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.55),
      useSafeArea: true,
      builder:
          (_) => RequestAlertModal(
            request: request,
            onAccept: onAccept,
            onDecline: onDecline,
          ),
    );
  }

  @override
  State<RequestAlertModal> createState() => _RequestAlertModalState();
}

class _RequestAlertModalState extends State<RequestAlertModal> {
  bool _isAccepting = false;
  bool _isDeclining = false;
  bool _isTaken = false;
  bool _cancelledByClient = false;
  StreamSubscription<String>? _cancelledSub;

  List<CancellationReason> _cancellationReasons = [];
  CancellationReason? _selectedReason;
  final TextEditingController _commentController = TextEditingController();
  bool _isLoadingReasons = false;

  String? _pickupAddress;
  String? _dropoffAddress;
  bool _isGeocoding = true;

  @override
  void initState() {
    super.initState();
    _loadAddresses();
    _loadCancellationReasons();
    _cancelledSub = NotificationService.instance.requestCancelledStream.listen(
      _onRequestCancelled,
    );
  }

  @override
  void dispose() {
    _cancelledSub?.cancel();
    _commentController.dispose();
    super.dispose();
  }

  void _onRequestCancelled(String requestId) {
    if (requestId != widget.request.requestId) return;
    if (!mounted || _cancelledByClient) return;
    print('[RequestAlertModal] Client cancelled $requestId — closing modal');
    setState(() => _cancelledByClient = true);
    Future.delayed(const Duration(milliseconds: 1600), () {
      RequestManager.instance.dismiss();
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isCurrent) {
        Navigator.of(context).pop();
      }
    });
  }

  double _parseAcceptAmount(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^\d.]'), '');
    return double.tryParse(cleaned) ?? 0.0;
  }

  // ═══════════════════════════════════════════════════════════
  // CANCELLATION REASONS — errors are LOCALIZED, never raw dumps.
  // ═══════════════════════════════════════════════════════════
  Future<void> _loadCancellationReasons() async {
    print('[RequestAlertModal] Loading cancellation reasons...');
    setState(() => _isLoadingReasons = true);

    final token = await AuthService.getToken();
    if (token == null) {
      print('[RequestAlertModal] No auth token found');
      if (mounted) setState(() => _isLoadingReasons = false);
      return;
    }

    try {
      final result = await OrderService.getCancellationReasons(token: token);
      if (!mounted) return;
      print('[RequestAlertModal] API Result: $result');

      if (result['success'] == true && result['data'] != null) {
        final data = result['data'] as List;
        _cancellationReasons =
            data
                .map(
                  (json) =>
                      CancellationReason.fromJson(json as Map<String, dynamic>),
                )
                .where((r) => r.id.isNotEmpty)
                .toList();
        print(
          '[RequestAlertModal] Loaded ${_cancellationReasons.length} reasons',
        );
        for (var reason in _cancellationReasons) {
          print('[RequestAlertModal]   - ${reason.id}: ${reason.label}');
        }
      } else {
        print(
          '[RequestAlertModal] Failed to load reasons: ${result['message']}',
        );
        final l10n = AppLocalizations.of(context);
        final msg = result['message']?.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              (msg != null && msg.isNotEmpty)
                  ? l10n.backendMessage(msg)
                  : l10n.failedToFetchCancelReasons,
            ),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } catch (e) {
      print('[RequestAlertModal] Exception loading reasons: $e');
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            // Network / timeout / exception dumps → friendly localized copy.
            content: Text(l10n.backendMessage(e.toString())),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoadingReasons = false);
    }
  }

  Future<void> _handleDecline() async {
    if (_isAccepting || _isDeclining || _cancelledByClient) return;
    print('[RequestAlertModal] Refuse request tapped');
    _showCancellationModal();
  }

  void _showCancellationModal() {
    print('[RequestAlertModal] Showing cancellation modal');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      builder:
          (context) => StatefulBuilder(
            builder: (context, setModalState) {
              return _buildCancellationSheet(setModalState);
            },
          ),
    );
  }

  Widget _buildCancellationSheet(void Function(void Function()) setModalState) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        top: 24,
        left: 24,
        right: 24,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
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
            if (_isLoadingReasons) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ] else if (_cancellationReasons.isEmpty) ...[
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.outlineVariant.withOpacity(0.5),
                  ),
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
                      style: AppTypography.labelLg.copyWith(
                        color: AppColors.onSurface,
                      ),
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
              ),
              const SizedBox(height: 24),
            ] else ...[
              ..._cancellationReasons.map(
                (reason) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildReasonTile(reason, setModalState),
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
                      (_selectedReason != null && !_isDeclining)
                          ? () => _submitCancellation(setModalState)
                          : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.error,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: AppColors.outline,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child:
                      _isDeclining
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
                onPressed: _isDeclining ? null : () => Navigator.pop(context),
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

  Widget _buildReasonTile(
    CancellationReason reason,
    void Function(void Function()) setModalState,
  ) {
    final isSelected = _selectedReason?.id == reason.id;
    return GestureDetector(
      onTap: () {
        print('[RequestAlertModal] Selected reason: ${reason.label}');
        setModalState(() {
          _selectedReason = reason;
        });
      },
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

  Future<void> _submitCancellation(
    void Function(void Function()) setModalState,
  ) async {
    if (_selectedReason == null) {
      print('[RequestAlertModal] No reason selected');
      return;
    }

    final comment =
        _commentController.text.trim().isEmpty
            ? _selectedReason!.label
            : _commentController.text.trim();

    print('[RequestAlertModal] Submitting cancellation...');
    print('[RequestAlertModal] Reason: ${_selectedReason!.label}');
    print('[RequestAlertModal] Comment: $comment');

    setModalState(() => _isDeclining = true);

    final token = await AuthService.getToken();
    if (token == null) {
      print('[RequestAlertModal] No auth token');
      if (mounted) setModalState(() => _isDeclining = false);
      return;
    }

    final result = await OrderService.cancelOrder(
      orderId: widget.request.requestId,
      reasonId: _selectedReason!.id,
      comment: comment,
      token: token,
    );
    if (!mounted) return;

    if (result['success'] == true) {
      print('[RequestAlertModal] Cancellation successful');
      Navigator.pop(context);
      await widget.onDecline(widget.request);
      RequestManager.instance.dismiss();
      if (mounted) Navigator.of(context).pop();
    } else {
      print('[RequestAlertModal] Cancellation failed: ${result['message']}');
      setModalState(() => _isDeclining = false);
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

  // ═══════════════════════════════════════════════════════════
  // ACCEPT — points gate → assign → enrich → delivery screen.
  // ═══════════════════════════════════════════════════════════
  Future<void> _handleAccept() async {
    if (_isAccepting || _isDeclining || _isTaken || _cancelledByClient) return;

    // Capture BEFORE any await — safe context use.
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;

    setState(() => _isAccepting = true);

    try {
      final driverId = await UserService.getDriverId();
      final token = await AuthService.getToken();

      if (driverId == null || token == null) {
        throw Exception(l10n.authRequired);
      }

      final companyId = await UserService.getCompanyId();

      // ★ POINTS GATE (same rule as MultiRequestAlertModal).
      var gate = await PointsGateService.checkBeforeAccept(
        request: widget.request,
      );
      while (!gate.canAccept) {
        if (!mounted) return;
        final action = await PointsGateModal.show(context, gate);
        if (!mounted) return;

        if (action == PointsGateAction.retry) {
          gate = await PointsGateService.checkBeforeAccept(
            request: widget.request,
          );
          continue;
        }

        RequestQueueManager.instance.removeRequest(widget.request.requestId);
        RequestManager.instance.dismiss();
        setState(() => _isAccepting = false);
        // ★ Synchronous, self-only close BEFORE pushing (barrier fix).
        final gateRoute = ModalRoute.of(context);
        if (gateRoute != null && gateRoute.isCurrent) {
          Navigator.of(context).pop();
        }
        if (action == PointsGateAction.topUpWallet) {
          // Dynamic resume flow — see MultiRequestAlertModal (Edit H).
          final navContext = NavigationService.currentContext;
          if (navContext != null) {
            Navigator.of(navContext).push(
              MaterialPageRoute(
                builder:
                    (_) => TopUpToAcceptScreen(
                      request: widget.request,
                      gate: gate,
                    ),
              ),
            );
          }
        }
        return;
      }

      final result = await OrderService.assignDriver(
        orderId: widget.request.requestId,
        driverId: driverId,
        token: token,
        companyId: companyId,
      );
      print('[RequestAlertModal] driver accept result: $result');

      if (result['success'] == true) {
        final outerData = result['data'] as Map<String, dynamic>?;
        final apiData = outerData?['data'] as Map<String, dynamic>?;

        DriverRequest enrichedRequest = widget.request;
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

          enrichedRequest = widget.request.copyWith(
            pickupLocation:
                (pickupLat != null && pickupLng != null)
                    ? LatLng(pickupLat, pickupLng)
                    : widget.request.pickupLocation,
            dropoffLocation:
                (dropoffLat != null && dropoffLng != null)
                    ? LatLng(dropoffLat, dropoffLng)
                    : widget.request.dropoffLocation,
            distanceKm: parseDouble(apiData['distanceKm']),
            etaMinutes: parseInt(apiData['durationMinutes']),
            clientPrice:
                apiData['price']?.toString() ?? widget.request.clientPrice,
          );
        }

        // Carry real resolved addresses into the delivery screen.
        final resolved = await RequestAddressResolver.resolveForRequest(
          enrichedRequest,
          languageCode: lang,
        );
        enrichedRequest = enrichedRequest.copyWith(
          pickupAddressName: resolved.pickup,
          dropoffAddressName: resolved.dropoff,
        );

        await ActiveDeliveryStore.save(driverId: driverId, request: enrichedRequest);

        await widget.onAccept(enrichedRequest);
        RequestManager.instance.dismiss();

        if (!mounted) return;
        Navigator.of(context).pop();

        final navContext = NavigationService.currentContext;
        if (navContext != null) {
          Navigator.of(navContext).push(
            MaterialPageRoute(
              builder: (_) => ActiveDeliveryScreen(request: enrichedRequest),
              fullscreenDialog: false,
            ),
          );
        }
      } else {
        // LOCALIZED fallback; a real backend message is translated below.
        throw Exception(result['message'] ?? l10n.requestAlreadyTaken);
      }
    } catch (e, stackTrace) {
      print('[RequestAlertModal] Accept error: $e');
      print('[RequestAlertModal] Stack: $stackTrace');
      if (!mounted) return;

      setState(() {
        _isAccepting = false;
        _isTaken = true;
      });

      // ★ Surface the REAL reason, translated (was a silent banner only).
      final raw = e.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).backendMessage(raw)),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );
    }
  }

  void _handleMinimize() {
    RequestManager.instance.minimize(
      request: widget.request,
      onAccept: widget.onAccept,
      onDecline: widget.onDecline,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isSmall = MediaQuery.of(context).size.width < 360;

    // ── LOCALIZED display values (model sentinels never reach the UI) ──
    final rawName = widget.request.clientName.trim();
    final clientName =
        (rawName.isEmpty || rawName == 'Unknown')
            ? l10n.unknownClient
            : rawName;

    final rawPhone = widget.request.clientPhone.trim();
    final clientPhone =
        (rawPhone.isEmpty || rawPhone == 'N/A') ? l10n.notAvailable : rawPhone;

    String priceDisplay;
    final rawPrice = widget.request.clientPrice.trim();
    if (rawPrice.isEmpty || rawPrice == 'N/A') {
      priceDisplay = l10n.notAvailable;
    } else {
      priceDisplay = rawPrice;
      try {
        final cleaned = rawPrice.replaceAll(RegExp(r'[^\d.]'), '');
        final parsed = double.tryParse(cleaned);
        if (parsed != null) {
          priceDisplay = CurrencyFormatter.formatFCFA(parsed);
        }
      } catch (_) {}
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.15),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ── Header ──
                Container(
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
                                  l10n.newRequest,
                                  style: AppTypography.labelMd.copyWith(
                                    color: AppColors.navOrange,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.08,
                                  ),
                                ),
                              ],
                            ),
                          ),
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
                      const SizedBox(height: 14),
                      Text(
                        l10n.newRideRequest,
                        style:
                            isSmall
                                ? AppTypography.headlineLgMobile.copyWith(
                                  color: AppColors.onPrimary,
                                )
                                : AppTypography.headlineLg.copyWith(
                                  color: AppColors.onPrimary,
                                ),
                        textAlign: TextAlign.center,
                        softWrap: true,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.clientNeedsRide,
                        style: AppTypography.bodySm.copyWith(
                          color: const Color(0xFF94A3B8),
                        ),
                        textAlign: TextAlign.center,
                        softWrap: true,
                      ),
                    ],
                  ),
                ),

                // ── Request details ──
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      _DetailRow(
                        icon: LucideIcons.user,
                        iconColor: AppColors.deepNavy,
                        label: l10n.client,
                        value: clientName,
                        isHighlighted: true,
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1, color: Color(0xFFE5E7EB)),
                      const SizedBox(height: 12),
                      _DetailRow(
                        icon: LucideIcons.phone,
                        iconColor: AppColors.onSurfaceVariant,
                        label: l10n.phone,
                        value: clientPhone,
                      ),
                      const SizedBox(height: 12),
                      _DetailRow(
                        icon: LucideIcons.banknote,
                        iconColor: AppColors.fleetGreen,
                        label: l10n.price,
                        value: priceDisplay,
                        valueColor: AppColors.fleetGreen,
                      ),
                      const SizedBox(height: 12),
                      _isGeocoding
                          ? _buildLoadingRow(
                            l10n.pickup,
                            LucideIcons.map_pin,
                            AppColors.fleetGreen,
                          )
                          : _buildLocationRow(
                            icon: LucideIcons.map_pin,
                            iconColor: AppColors.fleetGreen,
                            label: l10n.pickup,
                            address: _pickupAddress ?? l10n.unknownLocation,
                          ),
                      const SizedBox(height: 12),
                      _isGeocoding
                          ? _buildLoadingRow(
                            l10n.delivery,
                            LucideIcons.flag,
                            AppColors.navOrange,
                          )
                          : _buildLocationRow(
                            icon: LucideIcons.flag,
                            iconColor: AppColors.navOrange,
                            label: l10n.delivery,
                            address: _dropoffAddress ?? l10n.unknownLocation,
                          ),
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: Color(0xFFE5E7EB)),
                      const SizedBox(height: 16),
                      if (_isTaken) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.error.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.error.withOpacity(0.2),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                LucideIcons.circle,
                                size: 18,
                                color: AppColors.error,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  l10n.requestAlreadyTaken,
                                  style: AppTypography.bodySm.copyWith(
                                    color: AppColors.error,
                                  ),
                                  softWrap: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                  ),
                ),

                // ── Actions ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child:
                      _cancelledByClient
                          ? Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.error.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppColors.error.withOpacity(0.3),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  LucideIcons.circle_alert,
                                  size: 18,
                                  color: AppColors.error,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    l10n.clientCancelledRequest,
                                    style: AppTypography.bodySm.copyWith(
                                      color: AppColors.error,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                          : Column(
                            children: [
                              CustomButton(
                                text:
                                    _isAccepting
                                        ? l10n.accepting
                                        : l10n.acceptRequest,
                                onPressed: _isTaken ? null : _handleAccept,
                                isLoading: _isAccepting,
                                backgroundColor: AppColors.fleetGreen,
                                textColor: AppColors.onPrimary,
                                height: 52,
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                height: 48,
                                child: OutlinedButton(
                                  onPressed:
                                      _isAccepting || _isDeclining
                                          ? null
                                          : _handleDecline,
                                  style: OutlinedButton.styleFrom(
                                    side: BorderSide(
                                      color:
                                          _isTaken
                                              ? AppColors.outline
                                              : AppColors.error,
                                      width: 1.5,
                                    ),
                                    foregroundColor:
                                        _isTaken
                                            ? AppColors.onSurfaceVariant
                                            : AppColors.error,
                                    backgroundColor:
                                        _isTaken
                                            ? null
                                            : AppColors.error.withOpacity(0.06),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  child:
                                      _isDeclining
                                          ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: AppColors.error,
                                            ),
                                          )
                                          : Text(
                                            l10n.cancelRequest,
                                            style: AppTypography.labelLg
                                                .copyWith(
                                                  color:
                                                      _isTaken
                                                          ? AppColors
                                                              .onSurfaceVariant
                                                          : AppColors.error,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                ),
                              ),
                            ],
                          ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLocationRow({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String address,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: iconColor.withOpacity(0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: iconColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTypography.labelMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
                softWrap: true,
              ),
              const SizedBox(height: 2),
              Text(
                address,
                style: AppTypography.bodySm.copyWith(
                  fontWeight: FontWeight.w500,
                  color: AppColors.onSurface,
                ),
                softWrap: true,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLoadingRow(String label, IconData icon, Color iconColor) {
    final l10n = AppLocalizations.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: iconColor.withOpacity(0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: iconColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTypography.labelMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
                softWrap: true,
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: iconColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l10n.loadingAddress,
                    style: AppTypography.bodySm.copyWith(
                      color: AppColors.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final bool isHighlighted;
  final Color? valueColor;

  const _DetailRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.isHighlighted = false,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: iconColor.withOpacity(0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: iconColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTypography.labelMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
                softWrap: true,
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style:
                    isHighlighted
                        ? AppTypography.bodyMd.copyWith(
                          fontWeight: FontWeight.w600,
                          color: valueColor ?? AppColors.onSurface,
                        )
                        : AppTypography.bodySm.copyWith(
                          fontWeight: FontWeight.w500,
                          color: valueColor ?? AppColors.onSurface,
                        ),
                softWrap: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
