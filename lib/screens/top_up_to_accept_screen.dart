// lib/screens/top_up_to_accept_screen.dart
//
// TOP UP & ACCEPT — the dynamic resume flow.
//
// When the points gate blocks an acceptance, this screen:
//   1. Verifies the ORDER IS STILL AVAILABLE before taking any money.
//   2. Pre-fills the deposit with the EXACT missing amount (FCFA).
//   3. Watches availability live while the driver types / pays.
//   4. After Mobile Money confirmation, re-checks balance + availability,
//      then accepts automatically and opens ActiveDeliveryScreen.
//   5. If the order was taken/cancelled meanwhile → clear localized
//      message; any points already bought stay safe in the wallet.
//
// Stack safety: pushed AFTER the alert dialog closed itself
// (_closeIfCurrent pattern). Success uses pushReplacement, so finishing
// the delivery returns to whatever screen was underneath.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:latlong2/latlong.dart';
import '../core/l10n/app_localizations.dart';
import '../core/models/driver_request.dart';
import '../core/services/auth_service.dart';
import '../core/services/active_delivery_store.dart';
import '../core/services/notification_service.dart';
import '../core/services/order_availability_service.dart';
import '../core/services/order_service.dart';
import '../core/services/points_gate_service.dart';
import '../core/services/request_address_resolver.dart';
import '../core/services/user_service.dart';
import '../core/services/wallet_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../core/utils/currency_formatter.dart';
import '../core/widgets/custom_button.dart';
import 'active_delivery_screen.dart';
import 'wallet_screen.dart';

enum _Stage {
  loading,
  initFailed,
  form,
  initiating,
  awaitingPayment,
  verifying,
  success,
  orderLost,
  paymentFailed,
  notConfirmed,
  verifyFailed,
}

enum _VerifyStep { balance, availability, assigning }

enum _LostReason { taken, cancelled, notFound }

class TopUpToAcceptScreen extends StatefulWidget {
  final DriverRequest request;
  final PointsCheckResult gate;

  const TopUpToAcceptScreen({
    super.key,
    required this.request,
    required this.gate,
  });

  @override
  State<TopUpToAcceptScreen> createState() => _TopUpToAcceptScreenState();
}

class _TopUpToAcceptScreenState extends State<TopUpToAcceptScreen> {
  static const Duration _availabilityInterval = Duration(seconds: 10);
  static const int _paymentWindowSeconds = 180; // 3 minutes
  static const int _pollEveryTicks = 5; // balance poll every 5 s

  _Stage _stage = _Stage.loading;
  _VerifyStep _verifyStep = _VerifyStep.balance;
  _LostReason _lostReason = _LostReason.taken;

  final _amountController = TextEditingController();
  final _phoneController = TextEditingController();
  String _operator = 'MTNCM';

  String? _token;
  String? _driverId;
  String? _walletId;

  double _requiredPoints = 0;
  double _availablePoints = 0;
  double _fcfaPerPoint = 1;
  int _neededFcfa = 0;

  bool _paid = false; // deposit initiated (PENDING or SUCCESS)
  bool _accepted = false;
  bool _polling = false;
  bool _checkingAvailability = false;
  bool _submitting = false;
  bool _resolvingAddresses = true;
  // ★ One-shot guard: bootstrap runs in didChangeDependencies (NOT
  //   initState) because it reads Localizations — an inherited widget
  //   that cannot be depended on before initState completes.
  bool _bootstrapped = false;

  OrderAvailability _availability = OrderAvailability.checkFailed;
  String? _failureMessage;
  String? _pickupAddress;
  String? _dropoffAddress;

  Timer? _availabilityTimer;
  Timer? _awaitTimer;
  int _awaitTicks = 0;
  int _secondsLeft = 0;
  StreamSubscription<String>? _cancelSub;

  // ═══════════════════════════════════════════════════════════
  // LIFECYCLE
  // ═══════════════════════════════════════════════════════════
  @override
  void initState() {
    super.initState();
    _requiredPoints = widget.gate.requiredPoints;
    _availablePoints = widget.gate.availablePoints;
    _fcfaPerPoint = widget.gate.fcfaPerPoint;
    _recomputeNeeded();
    if (_neededFcfa > 0) _amountController.text = '$_neededFcfa';

    // Context-FREE setup only. Stream events and timer ticks are
    // delivered asynchronously (after initState), so their setState /
    // context use is safe.
    _cancelSub = NotificationService.instance.requestCancelledStream.listen((id) {
      if (id.trim() != widget.request.requestId.trim()) return;
      _enterOrderLost(_LostReason.cancelled);
    });

    _availabilityTimer = Timer.periodic(_availabilityInterval, (_) {
      if (!mounted) return;
      if (_stage != _Stage.form && _stage != _Stage.awaitingPayment) return;
      _checkAvailability();
    });

    // ★ MOVED to didChangeDependencies:
    //   _bootstrap() reads AppLocalizations.of(context) and
    //   _resolveAddresses() reads Localizations.localeOf(context)
    //   SYNCHRONOUSLY (before their first await) — illegal in initState.
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // ★ Runs once, AFTER initState, when inherited widgets
    //   (Localizations, Theme, MediaQuery) are safe to depend on.
    //   Same pattern as PostLoginLoadingScreen._initialized.
    //   The guard also prevents a locale change mid-payment from
    //   restarting the bootstrap.
    if (_bootstrapped) return;
    _bootstrapped = true;
    _resolveAddresses();
    _bootstrap();
  }

  @override
  void dispose() {
    _availabilityTimer?.cancel();
    _awaitTimer?.cancel();
    _cancelSub?.cancel();
    _amountController.dispose();
    _phoneController.dispose();
    // If we leave WITHOUT accepting, let dispatch offer this order again.
    if (!_accepted) {
      NotificationService.instance.allowRequestAgain(widget.request.requestId);
    }
    super.dispose();
  }

  bool get _canPop => switch (_stage) {
        _Stage.initiating || _Stage.verifying || _Stage.success => false,
        _ => true,
      };

  // ═══════════════════════════════════════════════════════════
  // BOOTSTRAP — wallet + fresh gate + availability check #1
  // ═══════════════════════════════════════════════════════════
  Future<void> _bootstrap() async {
    setState(() {
      _stage = _Stage.loading;
      _failureMessage = null;
    });
    final l10n = AppLocalizations.of(context);

    final token = await AuthService.getToken();
    final driverId = await UserService.getDriverId();
    final phone = await UserService.getPhone();
    if (!mounted) return;
    if (token == null || driverId == null) {
      setState(() {
        _stage = _Stage.initFailed;
        _failureMessage = l10n.authRequired;
      });
      return;
    }
    _token = token;
    _driverId = driverId;
    if (phone != null && phone.isNotEmpty && _phoneController.text.isEmpty) {
      _phoneController.text = phone;
    }

    // Wallet (create it if the gate reported "no wallet").
    final walletRes =
        await WalletService.checkWalletExists(ownerId: driverId, token: token);
    if (!mounted) return;
    Map<String, dynamic>? wallet;
    if (walletRes['success'] == true && walletRes['data'] is Map) {
      wallet = Map<String, dynamic>.from(walletRes['data'] as Map);
    } else if (walletRes['notFound'] == true) {
      final role =
          (await UserService.getRoleName() ?? 'DRIVER_FREELANCE').toUpperCase();
      final created = await WalletService.createWallet(
        ownerId: driverId,
        ownerType: role,
        phoneNumber: _phoneController.text.trim(),
        token: token,
      );
      if (!mounted) return;
      if (created['success'] == true && created['data'] is Map) {
        wallet = Map<String, dynamic>.from(created['data'] as Map);
      }
    }
    if (wallet == null || wallet['id'] == null) {
      setState(() {
        _stage = _Stage.initFailed;
        _failureMessage = l10n.backendMessage(walletRes['message']?.toString());
      });
      return;
    }
    _walletId = wallet['id'].toString();

    // Fresh authoritative gate (rate + balance). Also covers the
    // "noWallet" gate result which carried requiredPoints = 0.
    final freshGate =
        await PointsGateService.checkBeforeAccept(request: widget.request);
    if (!mounted) return;
    if (freshGate.status == PointsCheckStatus.checkFailed) {
      setState(() {
        _stage = _Stage.initFailed;
        _failureMessage = l10n.pointsCheckFailedMessage;
      });
      return;
    }
    if (freshGate.status == PointsCheckStatus.walletInactive) {
      setState(() {
        _stage = _Stage.initFailed;
        _failureMessage = l10n.walletInactiveMessage;
      });
      return;
    }
    _applyGate(freshGate);
    _amountController.text = _neededFcfa > 0 ? '$_neededFcfa' : '';

    // AVAILABILITY CHECK #1 — never take money for a dead order.
    final avail = await OrderAvailabilityService.check(
      orderId: widget.request.requestId,
      myDriverId: driverId,
      token: token,
    );
    if (!mounted) return;
    if (avail.isLost) {
      _enterOrderLost(_reasonFrom(avail.status));
      return;
    }
    setState(() => _availability = avail.status);

    if (freshGate.canAccept) {
      // Balance already sufficient (e.g. topped up elsewhere) → skip pay.
      _startVerifying();
    } else {
      setState(() => _stage = _Stage.form);
    }
  }

  void _applyGate(PointsCheckResult g) {
    _requiredPoints = g.requiredPoints;
    _availablePoints = g.availablePoints;
    _fcfaPerPoint = g.fcfaPerPoint;
    _recomputeNeeded();
  }

  void _recomputeNeeded() {
    final shortfall = _requiredPoints - _availablePoints;
    final pts = shortfall > 0 ? shortfall : 0.0;
    _neededFcfa = (pts * _fcfaPerPoint).ceil();
  }

  Future<void> _resolveAddresses() async {
    final lang = Localizations.localeOf(context).languageCode;
    final r = await RequestAddressResolver.resolveForRequest(
      widget.request,
      languageCode: lang,
    );
    if (!mounted) return;
    setState(() {
      _pickupAddress = r.pickup;
      _dropoffAddress = r.dropoff;
      _resolvingAddresses = false;
    });
  }

  // ═══════════════════════════════════════════════════════════
  // AVAILABILITY WATCH
  // ═══════════════════════════════════════════════════════════
  Future<void> _checkAvailability() async {
    if (_checkingAvailability || _token == null || _driverId == null) return;
    _checkingAvailability = true;
    if (mounted) setState(() {});
    final res = await OrderAvailabilityService.check(
      orderId: widget.request.requestId,
      myDriverId: _driverId!,
      token: _token!,
    );
    _checkingAvailability = false;
    if (!mounted) return;
    if (res.isLost) {
      _enterOrderLost(_reasonFrom(res.status));
      return;
    }
    setState(() => _availability = res.status);
  }

  _LostReason _reasonFrom(OrderAvailability s) => switch (s) {
        OrderAvailability.cancelled => _LostReason.cancelled,
        OrderAvailability.notFound => _LostReason.notFound,
        _ => _LostReason.taken,
      };

  void _enterOrderLost(_LostReason reason) {
    if (!mounted || _stage == _Stage.orderLost) return;
    _awaitTimer?.cancel();
    setState(() {
      _stage = _Stage.orderLost;
      _lostReason = reason;
    });
  }

  // ═══════════════════════════════════════════════════════════
  // PAYMENT
  // ═══════════════════════════════════════════════════════════
  Future<void> _pay() async {
    if (_submitting || _walletId == null || _token == null) return;
    final l10n = AppLocalizations.of(context);
    final amount = double.tryParse(_amountController.text.trim());
    final phone = _phoneController.text.trim();

    if (amount == null || amount < _neededFcfa) {
      _snack(
        l10n.amountBelowNeeded(
          CurrencyFormatter.formatFCFA(_neededFcfa.toDouble()),
        ),
        error: true,
      );
      return;
    }
    if (phone.length < 9) {
      _snack(l10n.enterValidPhone, error: true);
      return;
    }

    setState(() {
      _submitting = true;
      _stage = _Stage.initiating;
    });

    final res = await WalletService.depositFunds(
      walletId: _walletId!,
      amount: amount,
      phoneNumber: phone,
      operator: _operator,
      token: _token!,
    );
    if (!mounted) return;
    _submitting = false;

    if (res['success'] == true) {
      _paid = true;
      _startVerifying();
    } else if (res['status'] == 'PENDING') {
      _paid = true; // USSD push sent — credit arrives after PIN.
      _startAwaiting();
    } else {
      setState(() {
        _stage = _Stage.paymentFailed;
        _failureMessage = l10n.backendMessage(res['message']?.toString());
      });
    }
  }

  // ── AWAITING PIN: 1 s ticker, balance poll every 5 s, 3 min window ──
  void _startAwaiting() {
    _awaitTimer?.cancel();
    _awaitTicks = 0;
    _secondsLeft = _paymentWindowSeconds;
    setState(() => _stage = _Stage.awaitingPayment);
    _awaitTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _secondsLeft--);
      _awaitTicks++;
      if (_awaitTicks % _pollEveryTicks == 0) _pollBalance();
      if (_secondsLeft <= 0) {
        t.cancel();
        setState(() => _stage = _Stage.notConfirmed);
      }
    });
  }

  Future<void> _pollBalance() async {
    if (_polling || _token == null || _driverId == null) return;
    _polling = true;
    if (mounted) setState(() {});
    final balance = await WalletService.getPointsBalance(
      ownerId: _driverId!,
      token: _token!,
    );
    _polling = false;
    if (!mounted) return;
    setState(() {});
    if (balance == null) return; // network hiccup → keep waiting
    setState(() => _availablePoints = balance);
    if (balance + 0.000001 >= _requiredPoints) {
      _awaitTimer?.cancel();
      _snack(AppLocalizations.of(context).paymentConfirmed);
      _startVerifying();
    }
  }

  // ═══════════════════════════════════════════════════════════
  // VERIFY → ACCEPT → DELIVERY
  // ═══════════════════════════════════════════════════════════
  void _startVerifying() {
    _awaitTimer?.cancel();
    setState(() {
      _stage = _Stage.verifying;
      _verifyStep = _VerifyStep.balance;
    });
    _runVerifyAndAccept();
  }

  Future<void> _runVerifyAndAccept() async {
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;

    // 1) Authoritative points gate (balance may still be crediting).
    final gate =
        await PointsGateService.checkBeforeAccept(request: widget.request);
    if (!mounted) return;
    if (!gate.canAccept) {
      if (gate.status == PointsCheckStatus.insufficientPoints) {
        setState(() {
          _applyGate(gate);
          _amountController.text = _neededFcfa > 0 ? '$_neededFcfa' : '';
        });
        _snack(l10n.balanceNotUpdatedHint);
        _startAwaiting(); // resume the polling window
        return;
      }
      setState(() {
        _stage = _Stage.verifyFailed;
        _failureMessage = gate.status == PointsCheckStatus.walletInactive
            ? l10n.walletInactiveMessage
            : l10n.pointsCheckFailedMessage;
      });
      return;
    }
    setState(() => _applyGate(gate));

    // 2) AVAILABILITY CHECK #2 (one retry on network failure).
    setState(() => _verifyStep = _VerifyStep.availability);
    var avail = await OrderAvailabilityService.check(
      orderId: widget.request.requestId,
      myDriverId: _driverId!,
      token: _token!,
    );
    if (!mounted) return;
    if (avail.status == OrderAvailability.checkFailed) {
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      avail = await OrderAvailabilityService.check(
        orderId: widget.request.requestId,
        myDriverId: _driverId!,
        token: _token!,
      );
      if (!mounted) return;
    }
    if (avail.isLost) {
      _enterOrderLost(_reasonFrom(avail.status));
      return;
    }
    if (avail.status == OrderAvailability.checkFailed) {
      setState(() {
        _stage = _Stage.verifyFailed;
        _failureMessage = l10n.verifyRequestFailedMessage;
      });
      return;
    }

    // 3) Accept (skip assign when the order is already ours).
    setState(() => _verifyStep = _VerifyStep.assigning);
    DriverRequest enriched = widget.request;

    if (avail.status == OrderAvailability.alreadyMine) {
      enriched = _enrichFromOrder(avail.order);
    } else {
      final companyId = await UserService.getCompanyId();
      final res = await OrderService.assignDriver(
        orderId: widget.request.requestId,
        driverId: _driverId!,
        token: _token!,
        companyId: companyId,
      );
      if (!mounted) return;
      if (res['success'] != true) {
        // Classify the refusal: lost order vs retryable failure.
        final post = await OrderAvailabilityService.check(
          orderId: widget.request.requestId,
          myDriverId: _driverId!,
          token: _token!,
        );
        if (!mounted) return;
        if (post.isLost) {
          _enterOrderLost(_reasonFrom(post.status));
        } else {
          setState(() {
            _stage = _Stage.verifyFailed;
            _failureMessage =
                l10n.backendMessage(res['message']?.toString());
          });
        }
        return;
      }
      final outer = res['data'] as Map<String, dynamic>?;
      enriched = _enrichFromOrder(outer?['data'] as Map<String, dynamic>?);
    }

    // Carry real addresses into the delivery screen (same as the modal).
    final resolved = await RequestAddressResolver.resolveForRequest(
      enriched,
      languageCode: lang,
    );
    if (!mounted) return;
    enriched = enriched.copyWith(
      pickupAddressName: resolved.pickup,
      dropoffAddressName: resolved.dropoff,
    );

    await ActiveDeliveryStore.save(driverId: _driverId!, request: enriched);

    _accepted = true;
    setState(() => _stage = _Stage.success);
    await Future.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => ActiveDeliveryScreen(request: enriched)),
    );
  }

  /// Same enrichment contract as MultiRequestAlertModal.
  DriverRequest _enrichFromOrder(Map<String, dynamic>? apiData) {
    if (apiData == null) return widget.request;
    double? pd(dynamic v) {
      if (v == null) return null;
      if (v is double) return v;
      if (v is int) return v.toDouble();
      if (v is String) return double.tryParse(v);
      return null;
    }

    int? pi(dynamic v) {
      if (v == null) return null;
      if (v is int) return v;
      if (v is double) return v.toInt();
      if (v is String) return int.tryParse(v);
      return null;
    }

    final pLat = pd(apiData['pickupLat']);
    final pLng = pd(apiData['pickupLng']);
    final dLat = pd(apiData['dropoffLat']);
    final dLng = pd(apiData['dropoffLng']);
    return widget.request.copyWith(
      pickupLocation: (pLat != null && pLng != null)
          ? LatLng(pLat, pLng)
          : widget.request.pickupLocation,
      dropoffLocation: (dLat != null && dLng != null)
          ? LatLng(dLat, dLng)
          : widget.request.dropoffLocation,
      distanceKm: pd(apiData['distanceKm']),
      etaMinutes: pi(apiData['durationMinutes']),
      clientPrice: apiData['price']?.toString() ?? widget.request.clientPrice,
    );
  }

  // ═══════════════════════════════════════════════════════════
  // HELPERS
  // ═══════════════════════════════════════════════════════════
  void _snack(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppColors.error : AppColors.fleetGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ));
  }

  void _backToHome() =>
      Navigator.of(context).popUntil((route) => route.isFirst);

  void _openWallet() => Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const WalletScreen()),
      );

  String get _priceDisplay {
    final l10n = AppLocalizations.of(context);
    final raw = widget.request.clientPrice.trim();
    if (raw.isEmpty || raw == 'N/A') return l10n.notAvailable;
    final parsed = double.tryParse(raw.replaceAll(RegExp(r'[^\d.]'), ''));
    return parsed != null ? CurrencyFormatter.formatFCFA(parsed) : raw;
  }

  String get _clientName {
    final l10n = AppLocalizations.of(context);
    final n = widget.request.clientName.trim();
    return (n.isEmpty || n == 'Unknown') ? l10n.unknownClient : n;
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

  String _fmtCountdown(int s) {
    final m = (s ~/ 60).toString();
    final sec = (s % 60).toString().padLeft(2, '0');
    return '$m:$sec';
  }

  int get _timelineIndex => switch (_stage) {
        _Stage.awaitingPayment => 1,
        _Stage.verifying => switch (_verifyStep) {
            _VerifyStep.balance => 2,
            _VerifyStep.availability => 3,
            _VerifyStep.assigning => 4,
          },
        _Stage.success => 6,
        _ => 0,
      };

  // ═══════════════════════════════════════════════════════════
  // BUILD
  // ═══════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopScope(
      canPop: _canPop,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.deepNavy,
          foregroundColor: Colors.white,
          automaticallyImplyLeading: false,
          leading: _canPop
              ? IconButton(
                  icon: const Icon(LucideIcons.arrow_left, color: Colors.white),
                  onPressed: () => Navigator.of(context).maybePop(),
                )
              : null,
          title: Text(
            l10n.topUpToAcceptTitle,
            style: AppTypography.labelLg.copyWith(color: Colors.white),
          ),
          centerTitle: true,
        ),
        body: SafeArea(child: _buildBody(l10n)),
      ),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_stage == _Stage.loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: AppColors.deepNavy),
            const SizedBox(height: 16),
            Text(l10n.processing, style: AppTypography.bodySm),
          ],
        ),
      );
    }
    if (_stage == _Stage.initFailed) {
      return _outcomeScaffold(
        icon: LucideIcons.wifi_off,
        color: AppColors.error,
        title: l10n.pointsCheckFailedTitle,
        message: _failureMessage ?? l10n.errorGeneric,
        actions: [
          CustomButton(text: l10n.retry, onPressed: _bootstrap),
          const SizedBox(height: 8),
          _homeTextButton(l10n),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _buildOrderSummary(l10n),
        const SizedBox(height: 12),
        _buildPointsCard(l10n),
        const SizedBox(height: 12),
        if (_stage == _Stage.form || _stage == _Stage.awaitingPayment)
          _buildAvailabilityBadge(l10n),
        const SizedBox(height: 16),
        _buildStageSection(l10n),
      ],
    );
  }

  // ── Order summary ──
  Widget _buildOrderSummary(AppLocalizations l10n) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant.withOpacity(0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.deepNavy,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  _initials,
                  style: AppTypography.labelLg.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _clientName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelLg.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                _priceDisplay,
                style: AppTypography.labelLg.copyWith(
                  color: AppColors.fleetGreen,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _addressLine(
            LucideIcons.map_pin,
            AppColors.navOrange,
            _pickupAddress ??
                (_resolvingAddresses ? l10n.loadingPickup : l10n.unknownLocation),
          ),
          const SizedBox(height: 4),
          _addressLine(
            LucideIcons.flag,
            AppColors.error,
            _dropoffAddress ??
                (_resolvingAddresses ? l10n.loadingDropoff : l10n.unknownLocation),
          ),
        ],
      ),
    );
  }

  Widget _addressLine(IconData icon, Color color, String text) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodySm.copyWith(fontSize: 12),
            ),
          ),
        ],
      );

  // ── Points needed card ──
  Widget _buildPointsCard(AppLocalizations l10n) {
    final missing = (_requiredPoints - _availablePoints).clamp(0.0, double.infinity);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.navOrange.withOpacity(0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.navOrange.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _miniStat(l10n.requiredPointsLabel,
                  '${PointsGateService.formatPoints(_requiredPoints)} PTS'),
              _miniStat(l10n.availablePointsLabel,
                  '${PointsGateService.formatPoints(_availablePoints)} PTS'),
              _miniStat(l10n.pointsMissingLabel,
                  '${PointsGateService.formatPoints(missing.toDouble())} PTS',
                  color: AppColors.error),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(l10n.amountNeededLabel, style: AppTypography.labelLg),
              Text(
                CurrencyFormatter.formatFCFA(_neededFcfa.toDouble()),
                style: AppTypography.headlineSm.copyWith(
                  color: AppColors.deepNavy,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniStat(String label, String value, {Color? color}) => Expanded(
        child: Column(
          children: [
            Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelSm.copyWith(letterSpacing: 0.05),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: AppTypography.labelLg.copyWith(
                  fontWeight: FontWeight.w800,
                  color: color ?? AppColors.onSurface,
                ),
              ),
            ),
          ],
        ),
      );

  // ── Live availability badge ──
  Widget _buildAvailabilityBadge(AppLocalizations l10n) {
    final Widget leading;
    final String text;
    final Color color;
    if (_checkingAvailability) {
      leading = const SizedBox(
        width: 12,
        height: 12,
        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.fleetGreen),
      );
      text = l10n.orderAvailabilityChecking;
      color = AppColors.onSurfaceVariant;
    } else if (_availability == OrderAvailability.available ||
        _availability == OrderAvailability.alreadyMine) {
      leading = Container(
        width: 10,
        height: 10,
        decoration: const BoxDecoration(
          color: AppColors.fleetGreen,
          shape: BoxShape.circle,
        ),
      );
      text = l10n.orderStillAvailable;
      color = AppColors.fleetGreen;
    } else {
      leading = const Icon(LucideIcons.wifi_off, size: 14, color: AppColors.navOrange);
      text = l10n.orderAvailabilityUnknown;
      color = AppColors.navOrange;
    }
    return Row(
      children: [
        leading,
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: AppTypography.labelMd.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  // ── Stage section ──
  Widget _buildStageSection(AppLocalizations l10n) {
    switch (_stage) {
      case _Stage.form:
        return _buildPaymentForm(l10n);
      case _Stage.initiating:
        return _progressCard(l10n.contactingPayment);
      case _Stage.awaitingPayment:
        return _buildAwaiting(l10n);
      case _Stage.verifying:
      case _Stage.success:
        return Column(
          children: [
            _buildTimeline(l10n),
            if (_stage == _Stage.success) ...[
              const SizedBox(height: 16),
              _progressCard(l10n.stepOpeningDelivery,
                  icon: LucideIcons.circle_check, color: AppColors.fleetGreen),
            ],
          ],
        );
      case _Stage.orderLost:
        return _buildOrderLost(l10n);
      case _Stage.paymentFailed:
        return _outcomeCard(
          icon: LucideIcons.circle_alert,
          color: AppColors.error,
          title: l10n.depositFailed,
          message: _failureMessage ?? l10n.errorGeneric,
          actions: [
            CustomButton(
              text: l10n.retry,
              onPressed: () => setState(() => _stage = _Stage.form),
            ),
            const SizedBox(height: 8),
            _homeTextButton(l10n),
          ],
        );
      case _Stage.notConfirmed:
        return _outcomeCard(
          icon: LucideIcons.clock,
          color: AppColors.navOrange,
          title: l10n.paymentNotConfirmedTitle,
          message: l10n.paymentNotConfirmedMessage,
          actions: [
            CustomButton(
              text: l10n.checkAgain,
              backgroundColor: AppColors.fleetGreen,
              onPressed: () {
                _startAwaiting();
                _pollBalance();
              },
            ),
            const SizedBox(height: 8),
            _walletOutlinedButton(l10n),
            const SizedBox(height: 8),
            _homeTextButton(l10n),
          ],
        );
      case _Stage.verifyFailed:
        return _outcomeCard(
          icon: LucideIcons.wifi_off,
          color: AppColors.error,
          title: l10n.verifyRequestFailedTitle,
          message: _failureMessage ?? l10n.verifyRequestFailedMessage,
          actions: [
            CustomButton(text: l10n.retry, onPressed: _startVerifying),
            const SizedBox(height: 8),
            _homeTextButton(l10n),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }

  // ── Payment form (amount PRE-FILLED with the exact need) ──
  Widget _buildPaymentForm(AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.topUpToAcceptSubtitle,
            style: AppTypography.bodySm.copyWith(height: 1.45)),
        const SizedBox(height: 16),
        TextField(
          controller: _amountController,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: l10n.amountInFcfa,
            helperText:
                '${l10n.amountNeededLabel}: ${CurrencyFormatter.formatFCFA(_neededFcfa.toDouble())}',
            prefixIcon: const Icon(LucideIcons.banknote),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            filled: true,
            fillColor: AppColors.surfaceContainerLow,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: l10n.phoneNumber,
            prefixIcon: const Icon(LucideIcons.phone),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            filled: true,
            fillColor: AppColors.surfaceContainerLow,
          ),
        ),
        const SizedBox(height: 14),
        Text(l10n.operatorLabel, style: AppTypography.labelLg),
        const SizedBox(height: 8),
        Row(
          children: [
            _operatorChip('MTNCM', 'MTN Mobile Money', AppColors.navOrange),
            const SizedBox(width: 12),
            _operatorChip('ORANGECM', 'Orange Money', Colors.orange),
          ],
        ),
        const SizedBox(height: 20),
        CustomButton(
          text: l10n.payAndAccept,
          height: 56,
          backgroundColor: AppColors.fleetGreen,
          onPressed: _pay,
        ),
        const SizedBox(height: 12),
        _hintBanner(l10n.pointsGateTopupHint),
      ],
    );
  }

  Widget _operatorChip(String value, String label, Color color) {
    final selected = _operator == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _operator = value),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? color.withOpacity(0.1) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? color : AppColors.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Center(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: AppTypography.labelLg.copyWith(
                color: selected ? color : AppColors.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _hintBanner(String text) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(LucideIcons.info, size: 15, color: AppColors.navOrange),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: AppTypography.bodyXs.copyWith(height: 1.4),
              ),
            ),
          ],
        ),
      );

  // ── Awaiting PIN ──
  Widget _buildAwaiting(AppLocalizations l10n) {
    return Column(
      children: [
        _hintBanner(l10n.enterPinHint),
        const SizedBox(height: 14),
        _buildTimeline(l10n),
        const SizedBox(height: 12),
        Text(
          l10n.paymentWindowLeft(_fmtCountdown(_secondsLeft)),
          style: AppTypography.labelMd.copyWith(color: AppColors.outline),
        ),
        const SizedBox(height: 14),
        CustomButton(
          text: l10n.ivePaidCheckNow,
          height: 52,
          backgroundColor: AppColors.deepNavy,
          isLoading: _polling,
          onPressed: _pollBalance,
        ),
        const SizedBox(height: 8),
        _homeTextButton(l10n),
      ],
    );
  }

  // ── 6-step timeline ──
  Widget _buildTimeline(AppLocalizations l10n) {
    final labels = [
      l10n.stepPaymentSent,
      l10n.stepWaitingPayment,
      l10n.stepVerifyingBalance,
      l10n.stepCheckingOrder,
      l10n.stepAccepting,
      l10n.stepOpeningDelivery,
    ];
    final current = _timelineIndex;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant.withOpacity(0.4)),
      ),
      child: Column(
        children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  if (i < current || _stage == _Stage.success)
                    const Icon(LucideIcons.circle_check,
                        size: 18, color: AppColors.fleetGreen)
                  else if (i == current)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.navOrange,
                      ),
                    )
                  else
                    const Icon(LucideIcons.circle,
                        size: 18, color: AppColors.outlineVariant),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      labels[i],
                      style: AppTypography.bodySm.copyWith(
                        fontWeight:
                            i == current ? FontWeight.w700 : FontWeight.w400,
                        color: i <= current
                            ? AppColors.onSurface
                            : AppColors.outline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _progressCard(String text,
      {IconData? icon, Color color = AppColors.deepNavy}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant.withOpacity(0.4)),
      ),
      child: Row(
        children: [
          icon != null
              ? Icon(icon, color: color, size: 22)
              : SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
                ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  // ── Order lost (taken / cancelled / gone) ──
  Widget _buildOrderLost(AppLocalizations l10n) {
    final title = switch (_lostReason) {
      _LostReason.taken => l10n.orderTakenDuringTopupTitle,
      _LostReason.cancelled => l10n.orderCancelledDuringTopupTitle,
      _LostReason.notFound => l10n.orderTakenDuringTopupTitle,
    };
    final message = switch (_lostReason) {
      _LostReason.taken => l10n.orderTakenDuringTopupMessage,
      _LostReason.cancelled => l10n.orderCancelledDuringTopupMessage,
      _LostReason.notFound => l10n.orderNotFoundMessage,
    };
    return _outcomeCard(
      icon: LucideIcons.circle_x,
      color: AppColors.error,
      title: title,
      message: message,
      note: _paid ? l10n.pointsSafeInWallet : l10n.notChargedNote,
      actions: [
        CustomButton(text: l10n.backToHome, onPressed: _backToHome),
        const SizedBox(height: 8),
        _walletOutlinedButton(l10n),
      ],
    );
  }

  Widget _outcomeScaffold({
    required IconData icon,
    required Color color,
    required String title,
    required String message,
    String? note,
    required List<Widget> actions,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: _outcomeCard(
          icon: icon,
          color: color,
          title: title,
          message: message,
          note: note,
          actions: actions,
        ),
      ),
    );
  }

  Widget _outcomeCard({
    required IconData icon,
    required Color color,
    required String title,
    required String message,
    String? note,
    required List<Widget> actions,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: color.withOpacity(0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: color),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTypography.headlineSm.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTypography.bodySm.copyWith(height: 1.5),
          ),
          if (note != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.fleetGreen.withOpacity(0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.shield_check,
                      size: 14, color: AppColors.fleetGreen),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      note,
                      style: AppTypography.labelMd.copyWith(
                        color: AppColors.fleetGreen,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          ...actions,
        ],
      ),
    );
  }

  Widget _walletOutlinedButton(AppLocalizations l10n) => SizedBox(
        width: double.infinity,
        height: 46,
        child: OutlinedButton.icon(
          onPressed: _openWallet,
          icon: const Icon(LucideIcons.wallet, size: 16),
          label: Text(l10n.openMyWallet),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.deepNavy,
            side: const BorderSide(color: AppColors.outlineVariant),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      );

  Widget _homeTextButton(AppLocalizations l10n) => TextButton(
        onPressed: _backToHome,
        child: Text(
          l10n.backToHome,
          style: AppTypography.labelLg.copyWith(color: AppColors.outline),
        ),
      );
}