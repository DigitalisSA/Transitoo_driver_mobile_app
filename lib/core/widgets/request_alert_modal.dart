// lib/core/widgets/request_alert_modal.dart
import 'package:driver_app/screens/active_delivery_screen.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons/lucide_icons.dart';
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

  // ── Geocoding state ──
  String? _pickupAddress;
  String? _dropoffAddress;
  bool _isGeocoding = true;

  @override
  void initState() {
    super.initState();
    _loadAddresses();
  }

    Future<void> _loadAddresses() async {
    print('[_loadAddresses] Starting');
    print('[_loadAddresses] pickupLocation: ${widget.request.pickupLocation}');
    print('[_loadAddresses] dropoffLocation: ${widget.request.dropoffLocation}');
    print('[_loadAddresses] pickupAddressName: ${widget.request.pickupAddressName}');
    print('[_loadAddresses] dropoffAddressName: ${widget.request.dropoffAddressName}');
    
    final pickup = widget.request.pickupLocation;
    final dropoff = widget.request.dropoffLocation;

    // ── PRIORITY 1: Use pre-parsed address fields if available ──
    final hasPickupAddress = widget.request.pickupAddressName != null &&
        widget.request.pickupAddressName!.isNotEmpty &&
        widget.request.pickupAddressName != 'Pickup Location';
    final hasDropoffAddress = widget.request.dropoffAddressName != null &&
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
              ? GeocodingService.reverseGeocode(pickup.latitude, pickup.longitude)
              : Future.value(null),
          dropoff != null
              ? GeocodingService.reverseGeocode(dropoff.latitude, dropoff.longitude)
              : Future.value(null),
        ]);
        print('[_loadAddresses] Geocoding results: pickup=${results[0]}, dropoff=${results[1]}');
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
      // ── LAST RESORT: No coordinates available ──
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

  String _buildAddressString({
    String? name,
    String? street,
    String? city,
  }) {
    final parts = <String>[];
    if (name != null && name.isNotEmpty) parts.add(name);
    if (street != null && street.isNotEmpty) parts.add(street);
    if (city != null && city.isNotEmpty) parts.add(city);
    return parts.isNotEmpty ? parts.join(', ') : 'Unknown location';
  }

  Future<void> _handleAccept() async {
    if (_isAccepting || _isDeclining || _isTaken) return;
    setState(() => _isAccepting = true);

    try {
      final driverId = await UserService.getDriverId();
      final token = await AuthService.getToken();

      if (driverId == null || token == null) {
        throw Exception('Authentication required');
      }

      final result = await OrderService.assignDriver(
        orderId: widget.request.requestId,
        driverId: driverId,
        token: token,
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
            pickupLocation: (pickupLat != null && pickupLng != null)
                ? LatLng(pickupLat, pickupLng)
                : widget.request.pickupLocation,
            dropoffLocation: (dropoffLat != null && dropoffLng != null)
                ? LatLng(dropoffLat, dropoffLng)
                : widget.request.dropoffLocation,
            distanceKm: parseDouble(apiData['distanceKm']),
            etaMinutes: parseInt(apiData['durationMinutes']),
            clientPrice: apiData['price']?.toString() ?? widget.request.clientPrice,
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

  Future<void> _handleDecline() async {
    if (_isAccepting || _isDeclining) return;
    setState(() => _isDeclining = true);

    try {
      await widget.onDecline(widget.request);
      RequestManager.instance.dismiss();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isDeclining = false);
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
                                LucideIcons.chevronDown,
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

                      // ═══════════════════════════════════════════════════════════
                      // PICKUP LOCATION — styled like HomeScreen recent activity
                      // ═══════════════════════════════════════════════════════════
                      _isGeocoding
                          ? _buildLoadingRow('Pickup', LucideIcons.mapPin, AppColors.fleetGreen)
                          : _buildLocationRow(
                              icon: LucideIcons.mapPin,
                              iconColor: AppColors.fleetGreen,
                              label: 'Pickup',
                              address: _pickupAddress ?? 'Unknown location',
                            ),
                      const SizedBox(height: 12),

                      // ═══════════════════════════════════════════════════════════
                      // DELIVERY LOCATION — styled like HomeScreen recent activity
                      // ═══════════════════════════════════════════════════════════
                      _isGeocoding
                          ? _buildLoadingRow('Delivery', LucideIcons.flag, AppColors.navOrange)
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
                                LucideIcons.alertCircle,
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
                  child: Column(
                    children: [
                      // Accept button
                      CustomButton(
                        text: _isAccepting ? 'Accepting...' : 'Accept Request',
                        onPressed: _isTaken ? null : _handleAccept,
                        isLoading: _isAccepting,
                        backgroundColor: AppColors.fleetGreen,
                        textColor: AppColors.onPrimary,
                        height: 52,
                      ),
                      const SizedBox(height: 10),
                      // Cancel Request button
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
                              color: _isTaken ? AppColors.outline : AppColors.error,
                              width: 1.5,
                            ),
                            foregroundColor: _isTaken ? AppColors.onSurfaceVariant : AppColors.error,
                            backgroundColor: _isTaken ? null : AppColors.error.withOpacity(0.06),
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
                                    style: AppTypography.labelLg.copyWith(
                                      color: _isTaken ? AppColors.onSurfaceVariant : AppColors.error,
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

  // ═══════════════════════════════════════════════════════════
  // NEW: Location row styled like HomeScreen's _locationRow
  // ═══════════════════════════════════════════════════════════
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

  // ── Loading row for geocoding ──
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