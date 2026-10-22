// lib/core/widgets/request_alert_modal.dart
import 'package:driver_app/screens/active_delivery_screen.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../models/driver_request.dart';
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
import 'dart:async'; // ← ADD
import '../services/notification_service.dart'; // ← ADD
import '../services/driver_service.dart'; // ← NEW: TDS dispatch accept

class CancellationReason {
  final String id;
  final String code;
  final String label;

  CancellationReason({
    required this.id,
    required this.code,
    required this.label,
  });

  factory CancellationReason.fromJson(Map<String, dynamic> json) {
    return CancellationReason(
      id: json['id'] as String,
      code: json['code'] as String,
      label: json['label'] as String,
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
  bool _cancelledByClient = false; // ← ADD
  StreamSubscription<String>? _cancelledSub;

  // Cancellation reason state
  List<CancellationReason> _cancellationReasons = [];
  CancellationReason? _selectedReason;
  final TextEditingController _commentController = TextEditingController();
  bool _isLoadingReasons = false;

  // ── Geocoding state ──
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

  /// NEW: the client cancelled → show banner, then auto-close the modal.
  void _onRequestCancelled(String requestId) {
    if (requestId != widget.request.requestId) return; // not our request
    if (!mounted || _cancelledByClient) return;
    print('[RequestAlertModal] Client cancelled ${requestId} — closing modal');
    setState(() => _cancelledByClient = true);
    Future.delayed(const Duration(milliseconds: 1600), () {
      RequestManager.instance.dismiss(); // clear minimized chip too
      if (mounted) Navigator.of(context).pop();
    });
  }

  /// "15 000 FCFA" / "15000" / "58 495.00" → 15000.0 (0.0 fallback)
  double _parseAcceptAmount(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^\d.]'), '');
    return double.tryParse(cleaned) ?? 0.0;
  }

  // ─────────────────────────────────────────────────────
  // LOAD CANCELLATION REASONS
  // ─────────────────────────────────────────────────────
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
            data.map((json) => CancellationReason.fromJson(json)).toList();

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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to load cancellation reasons: ${result['message']}',
            ),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } catch (e) {
      print('[RequestAlertModal] Exception loading reasons: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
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
    print('[RequestAlertModal] Cancel request tapped');
    _showCancellationModal();
  }

  // ─────────────────────────────────────────────────────
  // CANCELLATION BOTTOM SHEET
  //
  // IMPORTANT: the sheet is a SEPARATE route. Its UI only rebuilds
  // when we call `setModalState` (the StatefulBuilder setter).
  // Using the outer `setState` here would NOT refresh the sheet.
  // ─────────────────────────────────────────────────────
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
    print('[RequestAlertModal] Building cancellation sheet');
    print('[RequestAlertModal] isLoadingReasons: $_isLoadingReasons');
    print('[RequestAlertModal] reasons count: ${_cancellationReasons.length}');
    print('[RequestAlertModal] selected: ${_selectedReason?.label}');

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
            // Drag handle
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

            // Title
            Text(
              'Cancel Request',
              style: AppTypography.headlineMd.copyWith(fontSize: 20),
            ),
            const SizedBox(height: 8),
            Text(
              'Please select a reason for cancelling this request',
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),

            // ── Loading state ──
            if (_isLoadingReasons) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ] else if (_cancellationReasons.isEmpty) ...[
              // ── Empty state ──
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
                    Icon(
                      LucideIcons.triangle_alert,
                      size: 48,
                      color: AppColors.navOrange,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No cancellation reasons available',
                      style: AppTypography.labelLg.copyWith(
                        color: AppColors.onSurface,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Please try again or contact support',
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
              // ── Reason list (highlight driven by setModalState) ──
              ..._cancellationReasons.map(
                (reason) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildReasonTile(reason, setModalState),
                ),
              ),

              const SizedBox(height: 16),

              // Comment field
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

              // Submit button — enabled only when a reason is selected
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
                            'Confirm Cancellation',
                            style: AppTypography.labelLg.copyWith(
                              color: Colors.white,
                              fontSize: 16,
                            ),
                          ),
                ),
              ),
            ],

            // Back button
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
                  'Back',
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

  // ─────────────────────────────────────────────────────
  // REASON TILE — FIX: use setModalState (NOT setState) so the
  // sheet actually rebuilds and shows the selected highlight.
  // ─────────────────────────────────────────────────────
  Widget _buildReasonTile(
    CancellationReason reason,
    void Function(void Function()) setModalState,
  ) {
    final isSelected = _selectedReason?.id == reason.id;

    return GestureDetector(
      onTap: () {
        print('[RequestAlertModal] Selected reason: ${reason.label}');
        // ✅ KEY FIX: rebuild the SHEET, not the dialog behind it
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
            // Radio-style indicator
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

  // ─────────────────────────────────────────────────────
  // SUBMIT CANCELLATION
  // Keeps the sheet open on failure so the driver can retry.
  // Comment falls back to the selected reason's label.
  // ─────────────────────────────────────────────────────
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

      // 1) Close the bottom sheet (top-most route)
      Navigator.pop(context);

      // 2) Notify parent + dismiss manager
      await widget.onDecline(widget.request);
      RequestManager.instance.dismiss();

      // 3) Close the request dialog
      if (mounted) Navigator.of(context).pop();
    } else {
      print('[RequestAlertModal] Cancellation failed: ${result['message']}');

      // Keep sheet open so the driver can retry
      setModalState(() => _isDeclining = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result['message']?.toString() ?? 'Failed to cancel'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  // ─────────────────────────────────────────────────────
  // GEOCODING (unchanged)
  // ─────────────────────────────────────────────────────
  Future<void> _loadAddresses() async {
    print('[_loadAddresses] Starting');
    print('[_loadAddresses] pickupLocation: ${widget.request.pickupLocation}');
    print(
      '[_loadAddresses] dropoffLocation: ${widget.request.dropoffLocation}',
    );
    print(
      '[_loadAddresses] pickupAddressName: ${widget.request.pickupAddressName}',
    );
    print(
      '[_loadAddresses] dropoffAddressName: ${widget.request.dropoffAddressName}',
    );

    final pickup = widget.request.pickupLocation;
    final dropoff = widget.request.dropoffLocation;

    // ── PRIORITY 1: Use pre-parsed address fields if available ──
    final hasPickupAddress =
        widget.request.pickupAddressName != null &&
        widget.request.pickupAddressName!.isNotEmpty &&
        widget.request.pickupAddressName != 'Pickup Location';
    final hasDropoffAddress =
        widget.request.dropoffAddressName != null &&
        widget.request.dropoffAddressName!.isNotEmpty &&
        widget.request.dropoffAddressName != 'Drop-off Location';

    print('[_loadAddresses] hasPickupAddress: $hasPickupAddress');
    print('[_loadAddresses] hasDropoffAddress: $hasDropoffAddress');

    if (hasPickupAddress && hasDropoffAddress) {
      print('[_loadAddresses] Using pre-parsed address fields');
      _pickupAddress = _buildAddressString(
        name: widget.request.pickupAddressName,
        street: widget.request.pickupAddressStreet,
        city: widget.request.pickupAddressCity,
      );
      _dropoffAddress = _buildAddressString(
        name: widget.request.dropoffAddressName,
        street: widget.request.dropoffAddressStreet,
        city: widget.request.dropoffAddressCity,
      );
      if (mounted) setState(() => _isGeocoding = false);
      return;
    }

    // ── PRIORITY 2: Reverse geocode from coordinates ──
    if (pickup != null || dropoff != null) {
      print('[_loadAddresses] Attempting geocoding');
      try {
        final results = await Future.wait([
          pickup != null
              ? GeocodingService.reverseGeocode(
                pickup.latitude,
                pickup.longitude,
              )
              : Future.value(null),
          dropoff != null
              ? GeocodingService.reverseGeocode(
                dropoff.latitude,
                dropoff.longitude,
              )
              : Future.value(null),
        ]);
        print(
          '[_loadAddresses] Geocoding results: pickup=${results[0]}, dropoff=${results[1]}',
        );
        if (mounted) {
          setState(() {
            _pickupAddress = results[0] ?? 'Nearby location';
            _dropoffAddress = results[1] ?? 'Nearby location';
            _isGeocoding = false;
          });
        }
      } catch (e) {
        print('[_loadAddresses] Geocoding error: $e');
        if (mounted) {
          setState(() {
            _pickupAddress = 'Nearby location';
            _dropoffAddress = 'Nearby location';
            _isGeocoding = false;
          });
        }
      }
    } else {
      print('[_loadAddresses] No coordinates available');
      if (mounted) {
        setState(() {
          _pickupAddress = 'Nearby location';
          _dropoffAddress = 'Nearby location';
          _isGeocoding = false;
        });
      }
    }
  }

  String _buildAddressString({String? name, String? street, String? city}) {
    final parts = <String>[];
    if (name != null && name.isNotEmpty) parts.add(name);
    if (street != null && street.isNotEmpty) parts.add(street);
    if (city != null && city.isNotEmpty) parts.add(city);
    return parts.isNotEmpty ? parts.join(', ') : 'Unknown location';
  }

  // ─────────────────────────────────────────────────────
  // ACCEPT (unchanged)
  // ─────────────────────────────────────────────────────
    Future<void> _handleAccept() async {
    if (_isAccepting || _isDeclining || _isTaken || _cancelledByClient) return;
    setState(() => _isAccepting = true);

    try {
      final driverId = await UserService.getDriverId();
      final token = await AuthService.getToken();

      if (driverId == null || token == null) {
        throw Exception('Authentication required');
      }

      // // ── NEW STEP 1: claim the dispatch offer on TDS ──
      // // profile_id = driver id · order_id + amount in the body.
      // // Must succeed BEFORE the TOS assignment, otherwise another driver
      // // may have already taken the dispatch offer.
      // final dispatchResult = await DriverService.acceptDispatch(
      //   orderId: widget.request.requestId,
      //   profileId: driverId,
      //   amount: _parseAcceptAmount(widget.request.clientPrice),
      //   token: token,
      // );
      // print('[RequestAlertModal] dispatch accept result: $dispatchResult');

      // if (dispatchResult['success'] != true) {
      //   // Offer gone / refused → reuse the existing "already taken" path.
      //   throw Exception(
      //     dispatchResult['message']?.toString() ?? 'Request already taken',
      //   );
      // }
      final companyId = await UserService.getCompanyId();

      final result = await OrderService.assignDriver(
        orderId: widget.request.requestId,
        driverId: driverId,
        token: token,
        companyId: companyId, // ← NEW: TOS requires company_id in the path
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
        throw Exception(result['message'] ?? 'Request already taken');
      }
    } catch (e, stackTrace) {
      print('[RequestAlertModal] Accept error: $e');
      print('[RequestAlertModal] Stack: $stackTrace');
      if (!mounted) return;
      setState(() {
        _isAccepting = false;
        _isTaken = true;
      });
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

  // ─────────────────────────────────────────────────────
  // BUILD (dialog — unchanged)
  // ─────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final isSmall = MediaQuery.of(context).size.width < 360;

    String priceDisplay = widget.request.clientPrice;
    try {
      final cleaned = widget.request.clientPrice.replaceAll(
        RegExp(r'[^\d.]'),
        '',
      );
      final parsed = double.tryParse(cleaned);
      if (parsed != null) {
        priceDisplay = CurrencyFormatter.formatFCFA(parsed);
      }
    } catch (_) {}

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
                // ── Header with minimize button ──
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
                                  'NEW REQUEST',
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
                        'New ride request',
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
                        'A client needs a ride in your area',
                        style: AppTypography.bodySm.copyWith(
                          color: const Color(0xFF94A3B8),
                        ),
                        textAlign: TextAlign.center,
                        softWrap: true,
                      ),
                    ],
                  ),
                ),

                // ── Request Details ──
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      _DetailRow(
                        icon: LucideIcons.user,
                        iconColor: AppColors.deepNavy,
                        label: 'Client',
                        value: widget.request.clientName,
                        isHighlighted: true,
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1, color: Color(0xFFE5E7EB)),
                      const SizedBox(height: 12),
                      _DetailRow(
                        icon: LucideIcons.phone,
                        iconColor: AppColors.onSurfaceVariant,
                        label: 'Phone',
                        value: widget.request.clientPhone,
                      ),
                      const SizedBox(height: 12),
                      _DetailRow(
                        icon: LucideIcons.banknote,
                        iconColor: AppColors.fleetGreen,
                        label: 'Price',
                        value: priceDisplay,
                        valueColor: AppColors.fleetGreen,
                      ),
                      const SizedBox(height: 12),
                      _isGeocoding
                          ? _buildLoadingRow(
                            'Pickup',
                            LucideIcons.map_pin,
                            AppColors.fleetGreen,
                          )
                          : _buildLocationRow(
                            icon: LucideIcons.map_pin,
                            iconColor: AppColors.fleetGreen,
                            label: 'Pickup',
                            address: _pickupAddress ?? 'Unknown location',
                          ),
                      const SizedBox(height: 12),
                      _isGeocoding
                          ? _buildLoadingRow(
                            'Delivery',
                            LucideIcons.flag,
                            AppColors.navOrange,
                          )
                          : _buildLocationRow(
                            icon: LucideIcons.flag,
                            iconColor: AppColors.navOrange,
                            label: 'Delivery',
                            address: _dropoffAddress ?? 'Unknown location',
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
                                  'This request was already taken by another driver.',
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
                            // ← client cancelled banner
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
                                    'The client cancelled this request',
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
                            // ← existing buttons, unchanged
                            children: [
                              CustomButton(
                                text:
                                    _isAccepting
                                        ? 'Accepting...'
                                        : 'Accept Request',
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
                                            'Cancel Request',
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
                    'Loading address...',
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

// ═══════════════════════════════════════════════════════════
// Detail Row (unchanged)
// ═══════════════════════════════════════════════════════════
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
