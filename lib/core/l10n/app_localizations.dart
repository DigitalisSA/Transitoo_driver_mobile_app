// lib/core/l10n/app_localizations.dart
import 'dart:async';
import 'package:flutter/material.dart';

class AppLocalizations {
  final Locale locale;
  AppLocalizations(this.locale);

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  late final Map<String, String> _strings =
      _translations[locale.languageCode] ?? _translations['en']!;

  String _t(String key) => _strings[key] ?? _translations['en']![key] ?? key;

  // ═══════════════════════════════════════════════════════
  // BACKEND MESSAGE HANDLER
  // Translates known backend/service messages into the driver's
  // language. Unknown messages are returned as-is (the backend may
  // already be localized). Technical dumps are never shown.
  // ═══════════════════════════════════════════════════════
  String backendMessage(String? message) {
    if (message == null || message.trim().isEmpty) return errorGeneric;
    final raw = message.trim();
    final normalized = raw
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[.]+$'), '');

    final mappedKey = _backendMessageKeys[normalized];
    if (mappedKey != null) return _t(mappedKey);

    // Prefix / fuzzy rules for messages that carry dynamic details.
    if (normalized.startsWith('failed to fetch orders')) {
      return failedToFetchOrders;
    }
    if (normalized.startsWith('failed to fetch order details')) {
      return failedToFetchOrderDetails;
    }
    if (normalized.startsWith('network error') ||
        normalized.contains('socketexception') ||
        normalized.contains('failed host lookup') ||
        normalized.contains('clientexception') ||
        normalized.contains('network is unreachable')) {
      return errorNoConnection;
    }
    if (normalized.contains('timed out') || normalized.contains('timeout')) {
      return errorServerTimeout;
    }
    if (normalized.startsWith('device registration error')) {
      return failedToRegisterDevice;
    }
    if (normalized.startsWith('online status error')) {
      return failedToUpdateStatus;
    }
    if (normalized.startsWith('availability status error')) {
      return failedAvailability;
    }
    if (normalized.startsWith('kyc check error') ||
        normalized.startsWith('kyc status error') ||
        normalized.startsWith('tiam kyc check error')) {
      return kycCheckFailed;
    }
    if (normalized.startsWith('upload error')) return documentsUploadFailed;
    if (normalized.startsWith('requirements fetch error')) {
      return failedToLoadRequirements;
    }
    if (normalized.startsWith('could not accept the request')) {
      return failedToAcceptRequest;
    }
    if (normalized.startsWith('server error')) return errorServerUnavailable;
    if (normalized.contains('exception') || raw.length > 300) {
      return errorGeneric;
    }
    return raw;
  }

  /// Normalized (lowercase, no trailing period) backend message → l10n key.
  static const Map<String, String> _backendMessageKeys = {
    'access denied. this application is restricted to drivers only':
        'error_driver_only',
    'login failed': 'login_failed',
    'invalid otp': 'invalid_otp',
    'request timed out': 'error_server_timeout',
    'the server took too long to respond. please try again':
        'error_server_timeout',
    'no internet connection': 'error_no_connection',
    'no internet connection. please check your network and try again':
        'error_no_connection',
    'invalid server response': 'error_server_unavailable',
    'unexpected error': 'error_generic',
    'missing auth data': 'missing_auth_data',
    'authentication required': 'auth_required',
    'wallet not found': 'no_points_wallet_title',
    'failed to check wallet': 'failed_to_check_wallet',
    'failed to create wallet': 'failed_to_create_wallet',
    'failed to fetch points config': 'failed_to_fetch_points_config',
    'deposit successful': 'deposit_successful',
    'deposit failed or pending': 'deposit_failed',
    'deposit failed': 'deposit_failed',
    'failed to register device': 'failed_to_register_device',
    'failed to update status': 'failed_to_update_status',
    'failed to update availability': 'failed_availability',
    'failed to load assignments': 'failed_to_load_assignments',
    'failed to load vehicle': 'failed_to_load_vehicle',
    'failed to accept request': 'failed_to_accept_request',
    'failed to fetch cancellation reasons': 'failed_to_fetch_cancel_reasons',
    'failed to cancel order': 'failed_to_cancel_order',
    'could not cancel the order': 'failed_to_cancel_order',
    'could not confirm the package pickup': 'could_not_confirm_pickup',
    'could not confirm the pickup': 'could_not_confirm_pickup',
    'could not mark the package as delivered': 'could_not_mark_delivered',
    'could not mark the package delivered': 'could_not_mark_delivered',
    'request already taken': 'request_already_taken',
    'no kyc profile found': 'no_kyc_profile',
    'failed to check kyc status': 'kyc_check_failed',
    'failed to fetch requirements': 'failed_to_load_requirements',
    'documents uploaded successfully': 'documents_submitted',
    'failed to upload documents': 'documents_upload_failed',
    'driver id not found. please log in again': 'missing_auth_data',
    'failed to fetch pending kyc profiles': 'failed_to_load_kyc',
    'kyc complete': 'kyc_verified',
    'kyc incomplete': 'kyc_incomplete',
    'no kyc documents response': 'kyc_check_failed',
  };

  // ═══════════════════════════════════════════════════════
  // COMMON
  // ═══════════════════════════════════════════════════════
  String get appName => _t('app_name');
  String get ok => _t('ok');
  String get cancel => _t('cancel');
  String get close => _t('close');
  String get signOut => _t('sign_out');
  String get errorGeneric => _t('error_generic');
  String get retry => _t('retry');
  String get required => _t('required');
  String get paid => _t('paid');
  String get youreBusy => _t('youre_busy');
  String get completeDeliveryFirst => _t('complete_delivery_first');
  String get driverDefault => _t('driver_default');
  String get unknownClient => _t('unknown_client');
  String get notAvailable => _t('not_available');
  String get today => _t('today');
  String get yesterday => _t('yesterday');
  String get somethingWentWrong => _t('something_went_wrong');
  String get refresh => _t('refresh');
  String get tryAgain => _t('try_again');

  /// Localized short month name (1–12).
  String monthShort(int month) {
    const en = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    const fr = [
      'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
      'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
    ];
    final list = locale.languageCode == 'fr' ? fr : en;
    return list[(month - 1).clamp(0, 11)];
  }

  // ═══════════════════════════════════════════════════════
  // BOTTOM NAV / MINIMIZED REQUEST CHIP
  // ═══════════════════════════════════════════════════════
  String get navHome => _t('nav_home');
  String get navWallet => _t('nav_wallet');
  String get navVehicle => _t('nav_vehicle');
  String get navProfile => _t('nav_profile');
  String rideRequestFrom(String name) =>
      _t('ride_request_from').replaceAll('{name}', name);
  String rideRequestsWaiting(int count) =>
      _t('ride_requests_waiting').replaceAll('{count}', '$count');
  String get tapToViewDetails => _t('tap_to_view_details');

  // ═══════════════════════════════════════════════════════
  // POINTS GATE / ALERT SOUND
  // ═══════════════════════════════════════════════════════
  String get insufficientPointsTitle => _t('insufficient_points_title');
  String insufficientPointsMessage(
    String required,
    String available,
    String amount,
  ) => _t('insufficient_points_message')
      .replaceAll('{required}', required)
      .replaceAll('{available}', available)
      .replaceAll('{amount}', amount);
  String get noPointsWalletTitle => _t('no_points_wallet_title');
  String get noPointsWalletMessage => _t('no_points_wallet_message');
  String get walletInactiveTitle => _t('wallet_inactive_title');
  String get walletInactiveMessage => _t('wallet_inactive_message');
  String get pointsCheckFailedTitle => _t('points_check_failed_title');
  String get pointsCheckFailedMessage => _t('points_check_failed_message');
  String get topUpWallet => _t('top_up_wallet');
  String get closeRequest => _t('close_request');
  String get requiredPointsLabel => _t('required_points_label');
  String get availablePointsLabel => _t('available_points_label');
  String pointsRateInfo(String rate) =>
      _t('points_rate_info').replaceAll('{rate}', rate);
  String get muteAlertSound => _t('mute_alert_sound');
  String get unmuteAlertSound => _t('unmute_alert_sound');
    // ═══════════════════════════════════════════════════════
  // TOP UP & ACCEPT (dynamic resume flow)
  // ═══════════════════════════════════════════════════════
  String get topUpToAcceptTitle => _t('top_up_to_accept_title');
  String get topUpToAcceptSubtitle => _t('top_up_to_accept_subtitle');
  String get amountNeededLabel => _t('amount_needed_label');
  String get pointsMissingLabel => _t('points_missing_label');
  String get orderStillAvailable => _t('order_still_available');
  String get orderAvailabilityChecking => _t('order_availability_checking');
  String get orderAvailabilityUnknown => _t('order_availability_unknown');
  String get payAndAccept => _t('pay_and_accept');
  String get contactingPayment => _t('contacting_payment');
  String get stepPaymentSent => _t('step_payment_sent');
  String get stepWaitingPayment => _t('step_waiting_payment');
  String get stepVerifyingBalance => _t('step_verifying_balance');
  String get stepCheckingOrder => _t('step_checking_order');
  String get stepAccepting => _t('step_accepting');
  String get stepOpeningDelivery => _t('step_opening_delivery');
  String get enterPinHint => _t('enter_pin_hint');
  String get ivePaidCheckNow => _t('ive_paid_check_now');
  String get paymentConfirmed => _t('payment_confirmed');
  String get orderTakenDuringTopupTitle => _t('order_taken_during_topup_title');
  String get orderTakenDuringTopupMessage => _t('order_taken_during_topup_message');
  String get orderCancelledDuringTopupTitle => _t('order_cancelled_during_topup_title');
  String get orderCancelledDuringTopupMessage => _t('order_cancelled_during_topup_message');
  String get orderNotFoundMessage => _t('order_not_found_message');
  String get pointsSafeInWallet => _t('points_safe_in_wallet');
  String get notChargedNote => _t('not_charged_note');
  String get paymentNotConfirmedTitle => _t('payment_not_confirmed_title');
  String get paymentNotConfirmedMessage => _t('payment_not_confirmed_message');
  String get checkAgain => _t('check_again');
  String get openMyWallet => _t('open_my_wallet');
  String get pointsGateTopupHint => _t('points_gate_topup_hint');
  String amountBelowNeeded(String amount) =>
      _t('amount_below_needed').replaceAll('{amount}', amount);
  String get verifyRequestFailedTitle => _t('verify_request_failed_title');
  String get verifyRequestFailedMessage => _t('verify_request_failed_message');
  String get balanceNotUpdatedHint => _t('balance_not_updated_hint');
  String paymentWindowLeft(String time) =>
      _t('payment_window_left').replaceAll('{time}', time);

  // ═══════════════════════════════════════════════════════
  // WALLET ONBOARDING / WALLET SCREEN / DEPOSIT
  // ═══════════════════════════════════════════════════════
  String get walletSetupTitle => _t('wallet_setup_title');
  String get walletSetupSubtitle => _t('wallet_setup_subtitle');
  String get setupWalletButton => _t('setup_wallet_button');
  String get settingUpWallet => _t('setting_up_wallet');
  String get walletSetupSuccess => _t('wallet_setup_success');
  String get walletSetupFailed => _t('wallet_setup_failed');
  String get walletInfoTitle => _t('wallet_info_title');
  String get walletInfoMessage => _t('wallet_info_message');
  String get gotIt => _t('got_it');
  String get walletTitle => _t('wallet_title');
  String get myWallet => _t('my_wallet');
  String get purchasePoints => _t('purchase_points');
  String get purchasePointsTitle => _t('purchase_points_title');
  String get purchasePointsSubtitle => _t('purchase_points_subtitle');
  String get amountInFcfa => _t('amount_in_fcfa');
  String get exchangeRate => _t('exchange_rate');
  String get purchaseSuccess => _t('purchase_success');
  String get noRecentTransactions => _t('no_recent_transactions');
  String get depositSuccessful => _t('deposit_successful');
  String depositSuccessMessage(String amount) =>
      _t('deposit_success_message').replaceAll('{amount}', amount);
  String get checkYourPhone => _t('check_your_phone');
  String paymentRequestSent(String phone) =>
      _t('payment_request_sent').replaceAll('{phone}', phone);
  String get ivePaid => _t('ive_paid');
  String get depositRateInfo => _t('deposit_rate_info');
  String get operatorLabel => _t('operator_label');
  String get processing => _t('processing');
  String get depositNow => _t('deposit_now');
  String get enterValidAmount => _t('enter_valid_amount');
  String get enterValidPhone => _t('enter_valid_phone');
  String get depositFailed => _t('deposit_failed');
  String get failedToCheckWallet => _t('failed_to_check_wallet');
  String get failedToCreateWallet => _t('failed_to_create_wallet');
  String get failedToFetchPointsConfig => _t('failed_to_fetch_points_config');

  // ═══════════════════════════════════════════════════════
  // USER-FRIENDLY ERROR MESSAGES
  // ═══════════════════════════════════════════════════════
  String get errorNoConnection => _t('error_no_connection');
  String get errorServerTimeout => _t('error_server_timeout');
  String get errorServerUnavailable => _t('error_server_unavailable');
  String get errorInvalidCredentials => _t('error_invalid_credentials');
  String get errorTooManyAttempts => _t('error_too_many_attempts');
  String get errorAccountLocked => _t('error_account_locked');
  String get errorDriverOnly => _t('error_driver_only');

  // ═══════════════════════════════════════════════════════
  // SPLASH
  // ═══════════════════════════════════════════════════════
  String get splashTagline => _t('splash_tagline');

  // ═══════════════════════════════════════════════════════
  // LOGIN
  // ═══════════════════════════════════════════════════════
  String get welcomeBack => _t('welcome_back');
  String get signInSubtitle => _t('sign_in_subtitle');
  String get emailOrPhone => _t('email_or_phone');
  String get enterCredentials => _t('enter_credentials');
  String get password => _t('password');
  String get enterPassword => _t('enter_password');
  String get rememberMe => _t('remember_me');
  String get forgotPassword => _t('forgot_password');
  String get signIn => _t('sign_in');
  String get secureFleetGateway => _t('secure_fleet_gateway');
  String get enterEmailError => _t('enter_email_error');
  String get enterPasswordError => _t('enter_password_error');
  String get passwordLengthError => _t('password_length_error');
  String get loginFailed => _t('login_failed');

  // ═══════════════════════════════════════════════════════
  // OTP / NO VEHICLE
  // ═══════════════════════════════════════════════════════
  String get noVehicleTitle => _t('no_vehicle_title');
  String get noVehicleMessage => _t('no_vehicle_message');
  String get noVehicleHint => _t('no_vehicle_hint');
  String get noVehicleChecking => _t('no_vehicle_checking');
  String get checkNow => _t('check_now');
  String get vehicleAssignedSuccess => _t('vehicle_assigned_success');
  String noVehicleLastChecked(String time) =>
      _t('no_vehicle_last_checked').replaceAll('{time}', time);
  String noVehicleAutoCheck(int seconds) =>
      _t('no_vehicle_auto_check').replaceAll('{seconds}', '$seconds');
  String get verifyAccount => _t('verify_account');
  String get verificationCode => _t('verification_code');
  String get otpSubtitle => _t('otp_subtitle');
  String get resendCode => _t('resend_code');
  String get verify => _t('verify');
  String get enterAllDigits => _t('enter_all_digits');
  String get loginSuccessful => _t('login_successful');
  String get otpResent => _t('otp_resent');
  String get invalidOtp => _t('invalid_otp');
  String get failedToResendOtp => _t('failed_to_resend_otp');
  String resendCodeIn(String time) =>
      _t('resend_code_in').replaceAll('{time}', time);

  // ═══════════════════════════════════════════════════════
  // DRIVING MODE
  // ═══════════════════════════════════════════════════════
  String get startNavigation => _t('start_navigation');
  String get exitNavigation => _t('exit_navigation');
  String get calculatingRoute => _t('calculating_route');
  String get youHaveArrived => _t('you_have_arrived');
  String get inXKilometers => _t('in_x_kilometers');
  String get inXMeters => _t('in_x_meters');
  String get turnLeft => _t('turn_left');
  String get turnRight => _t('turn_right');
  String get continueStraight => _t('continue_straight');
  String get voiceNavigationActive => _t('voice_navigation_active');
  String get stepsRemaining => _t('steps_remaining');
  String get waitingForGps => _t('waiting_for_gps');
  String get voiceGuidanceUnavailable => _t('voice_guidance_unavailable');
  String get headToPickup => _t('head_to_pickup');
  String get headToDropoff => _t('head_to_dropoff');

  // ═══════════════════════════════════════════════════════
  // HOME
  // ═══════════════════════════════════════════════════════
  String get goodMorning => _t('good_morning');
  String get goodAfternoon => _t('good_afternoon');
  String get goodEvening => _t('good_evening');
  String get youreAvailable => _t('youre_available');
  String get youreOffline => _t('youre_offline');
  String get readyForPickup => _t('ready_for_pickup');
  String get noRideRequests => _t('no_ride_requests');
  String get gpsDisabledAvailability => _t('gps_disabled_availability');
  String get totalTrips => _t('total_trips');
  String get avgRating => _t('avg_rating');
  String get recentActivity => _t('recent_activity');
  String get viewAll => _t('view_all');
  String get gpsRequired => _t('gps_required');
  String get gpsRequiredMessage => _t('gps_required_message');
  String get gpsIsDisabled => _t('gps_is_disabled');
  String get viewActiveDelivery => _t('view_active_delivery');
  String get noActiveDelivery => _t('no_active_delivery');
  String get couldNotOpenDelivery => _t('could_not_open_delivery');
  String get cannotGoOnline => _t('cannot_go_online');
  String get noRecentDeliveries => _t('no_recent_deliveries');

  // ═══════════════════════════════════════════════════════
  // POST-LOGIN LOADING
  // ═══════════════════════════════════════════════════════
  String get settingUpAccount => _t('setting_up_account');
  String get preparingAccount => _t('preparing_account');
  String get registerDevice => _t('register_device');
  String get registerDeviceDesc => _t('register_device_desc');
  String get verifyKyc => _t('verify_kyc');
  String get verifyKycDesc => _t('verify_kyc_desc');
  String get connectNotifications => _t('connect_notifications');
  String get connectNotificationsDesc => _t('connect_notifications_desc');
  String get notificationConnecting => _t('notification_connecting');
  String get allSet => _t('all_set');
  String get connectionIssues => _t('connection_issues');
  String get continueToApp => _t('continue_to_app');
  String get completed => _t('completed');
  String get skipped => _t('skipped');
  String get networkWarning => _t('network_warning');
  String get taskVehicleCheck => _t('task_vehicle_check');
  String get taskKycCheck => _t('task_kyc_check');
  String get taskWalletCheck => _t('task_wallet_check');
  String get taskNotifications => _t('task_notifications');

  // ═══════════════════════════════════════════════════════
  // PROFILE
  // ═══════════════════════════════════════════════════════
  String get account => _t('account');
  String get personalInformation => _t('personal_information');
  String get emailAddress => _t('email_address');
  String get phoneNumber => _t('phone_number');
  String get notSet => _t('not_set');
  String get kycVerification => _t('kyc_verification');
  String get kycNotSubmitted => _t('kyc_not_submitted');
  String get kycUnderReview => _t('kyc_under_review');
  String get kycVerified => _t('kyc_verified');
  String get kycDone => _t('kyc_done');
  String get kycAction => _t('kyc_action');
  String get kycPending => _t('kyc_pending');
  String get active => _t('active');
  String get inactive => _t('inactive');
  String get preferences => _t('preferences');
  String get language => _t('language');
  String get support => _t('support');
  String get helpCenter => _t('help_center');
  String get contactSupport => _t('contact_support');
  String get termsOfService => _t('terms_of_service');
  String get privacyPolicy => _t('privacy_policy');
  String get signOutConfirmTitle => _t('sign_out_confirm_title');
  String get signOutConfirmMessage => _t('sign_out_confirm_message');
  String get editProfile => _t('edit_profile');
  String get editProfileSubtitle => _t('edit_profile_subtitle');
  String get authRequired => _t('auth_required');
  String get kycCheckFailed => _t('kyc_check_failed');
  String get failedAvailability => _t('failed_availability');
  String get connectionError => _t('connection_error');
  String get selectLanguage => _t('select_language');
  String get languageChanged => _t('language_changed');

  // ═══════════════════════════════════════════════════════
  // KYC UPLOAD / KYC STATUS
  // ═══════════════════════════════════════════════════════
  String get uploadRequiredDocs => _t('upload_required_docs');
  String get tapToUpload => _t('tap_to_upload');
  String get selectImageSource => _t('select_image_source');
  String get camera => _t('camera');
  String get gallery => _t('gallery');
  String get submitDocuments => _t('submit_documents');
  String get documentsSubmitted => _t('documents_submitted');
  String get missingAuthData => _t('missing_auth_data');
  String get failedToLoadRequirements => _t('failed_to_load_requirements');
  String get documentsUploadFailed => _t('documents_upload_failed');
  String get kycIncomplete => _t('kyc_incomplete');
  String get myKycDocuments => _t('my_kyc_documents');
  String get noKycProfileFound => _t('no_kyc_profile_found');
  String get noKycProfile => _t('no_kyc_profile');
  String get failedToLoadKyc => _t('failed_to_load_kyc');
  String get unableToLoadPreview => _t('unable_to_load_preview');
  String get noDocumentsFound => _t('no_documents_found');
  String get kycStatusLabel => _t('kyc_status_label');
  String submittedDocuments(int count) =>
      _t('submitted_documents').replaceAll('{count}', '$count');
  String get unknownFile => _t('unknown_file');
  String get previewDocument => _t('preview_document');
  String get statusApproved => _t('status_approved');
  String get statusRejected => _t('status_rejected');
  String get statusPendingReview => _t('status_pending_review');
  String get statusPending => _t('status_pending');
  String get statusNotSubmitted => _t('status_not_submitted');

  /// Localized display for raw backend KYC / verification statuses.
  String kycStatusDisplay(String status) {
    switch (status.toUpperCase()) {
      case 'APPROVED':
        return statusApproved;
      case 'REJECTED':
        return statusRejected;
      case 'PENDING_REVIEW':
        return statusPendingReview;
      case 'PENDING':
        return statusPending;
      case 'NOT_SUBMITTED':
        return statusNotSubmitted;
      default:
        return status;
    }
  }

  // ═══════════════════════════════════════════════════════
  // VEHICLE SCREEN + VEHICLE WIDGETS
  // ═══════════════════════════════════════════════════════
  String get myVehicle => _t('my_vehicle');
  String get assignedVehicleDetails => _t('assigned_vehicle_details');
  String get vehicleIdentity => _t('vehicle_identity');
  String get vehicleSpecifications => _t('vehicle_specifications');
  String get vehicleDocuments => _t('vehicle_documents');
  String get vehiclePhotos => _t('vehicle_photos');
  String get offlineCachedData => _t('offline_cached_data');
  String get couldNotVerifyAssignment => _t('could_not_verify_assignment');
  String get failedToLoadVehicle => _t('failed_to_load_vehicle');
  String get failedToLoadAssignments => _t('failed_to_load_assignments');
  String get vehicleFallback => _t('vehicle_fallback');
  String get noImage => _t('no_image');
  String get couldNotLoadImage => _t('could_not_load_image');
  String get unknownStatus => _t('unknown_status');
  String get chassisNumber => _t('chassis_number');
  String get registrationLabel => _t('registration_label');
  String copiedLabel(String label) =>
      _t('copied_label').replaceAll('{label}', label);
  String get specColor => _t('spec_color');
  String get specFuel => _t('spec_fuel');
  String get specTransmission => _t('spec_transmission');
  String get specGeneration => _t('spec_generation');
  String get specCapacity => _t('spec_capacity');
  String get specDescription => _t('spec_description');
  String get statusLabel => _t('status_label');
  String get createdLabel => _t('created_label');
  String get lastUpdatedLabel => _t('last_updated_label');
  String get viewDocument => _t('view_document');
  String get unavailableDocument => _t('unavailable_document');
  String get documentFallback => _t('document_fallback');
  String get previewNotAvailable => _t('preview_not_available');
  String get copyUrl => _t('copy_url');
  String get urlCopied => _t('url_copied');
  String get vehicleEmptyMessage => _t('vehicle_empty_message');

  // ═══════════════════════════════════════════════════════
  // REQUEST ALERT / MULTI-REQUEST MODAL
  // ═══════════════════════════════════════════════════════
  String get newRequest => _t('new_request');
  String get newRideRequest => _t('new_ride_request');
  String get chooseRequestToAccept => _t('choose_request_to_accept');
  String get clientNeedsRide => _t('client_needs_ride');
  String get compareBeforeAccepting => _t('compare_before_accepting');
  String get client => _t('client');
  String get phone => _t('phone');
  String get price => _t('price');
  String get pickup => _t('pickup');
  String get delivery => _t('delivery');
  String get loadingAddress => _t('loading_address');
  String get loadingPickup => _t('loading_pickup');
  String get loadingDropoff => _t('loading_dropoff');
  String get nearbyLocation => _t('nearby_location');
  String get unknownLocation => _t('unknown_location');
  String get accepting => _t('accepting');
  String get acceptRequest => _t('accept_request');
  String get cancelRequest => _t('cancel_request');
  String get requestAlreadyTaken => _t('request_already_taken');
  String get clientCancelledRequest => _t('client_cancelled_request');
  String clientCancelledNamed(String name) =>
      _t('client_cancelled_named').replaceAll('{name}', name);
  String get declineRequest => _t('decline_request');
  String get selectCancellationReason => _t('select_cancellation_reason');
  String get noCancellationReasons => _t('no_cancellation_reasons');
  String get tryAgainOrContactSupport => _t('try_again_or_contact_support');
  String get additionalCommentOptional => _t('additional_comment_optional');
  String get addMoreDetailsCancellation => _t('add_more_details_cancellation');
  String get confirmCancellation => _t('confirm_cancellation');
  String get back => _t('back');
  String get failedToCancel => _t('failed_to_cancel');
  String get orderCancelledByClient => _t('order_cancelled_by_client');
  String get orderCancelledByClientMessage =>
      _t('order_cancelled_by_client_message');
  String get backToHome => _t('back_to_home');
  String get statusCancelledByClient => _t('status_cancelled_by_client');
  String secondsAgo(int n) => _t('seconds_ago').replaceAll('{n}', '$n');
  String minutesAgo(int n) => _t('minutes_ago').replaceAll('{n}', '$n');
  String hoursAgo(int n) => _t('hours_ago').replaceAll('{n}', '$n');

  // ═══════════════════════════════════════════════════════
  // ROUTE MAP (legacy widget)
  // ═══════════════════════════════════════════════════════
  String get routeMap => _t('route_map');
  String get distanceToPickup => _t('distance_to_pickup');
  String get pickupToDropoff => _t('pickup_to_dropoff');
  String get youLabel => _t('you_label');

  // ═══════════════════════════════════════════════════════
  // ACTIVE DELIVERY
  // ═══════════════════════════════════════════════════════
  String deliveryNumber(String id) =>
      _t('delivery_number').replaceAll('{id}', id);
  String get deliveryDetails => _t('delivery_details');
  String get callClient => _t('call_client');
  String get earningsLabel => _t('earnings_label');
  String get etaLabel => _t('eta_label');
  String get distanceLabel => _t('distance_label');
  String get confirmPackagePickup => _t('confirm_package_pickup');
  String get completeDelivery => _t('complete_delivery');
  String get deliveryCancelledLabel => _t('delivery_cancelled_label');
  String get reportIssue => _t('report_issue');
  String get reportIssueDelivery => _t('report_issue_delivery');
  String get deliveryInfo => _t('delivery_info');
  String get cancelDeliveryTitle => _t('cancel_delivery_title');
  String get selectCancelReasonDelivery => _t('select_cancel_reason_delivery');
  String get noCancellationReasonsSupport =>
      _t('no_cancellation_reasons_support');
  String get couldNotLoadCancelReasons => _t('could_not_load_cancel_reasons');
  String get statusAccepted => _t('status_accepted');
  String get statusHeadingToPickup => _t('status_heading_to_pickup');
  String get statusAtPickup => _t('status_at_pickup');
  String get statusPickedUp => _t('status_picked_up');
  String get statusHeadingToDropoff => _t('status_heading_to_dropoff');
  String get statusAtDropoff => _t('status_at_dropoff');
  String get statusDelivered => _t('status_delivered');
  String get stepAccepted => _t('step_accepted');
  String get stepToPickup => _t('step_to_pickup');
  String get stepPickedUp => _t('step_picked_up');
  String get stepToDropoff => _t('step_to_dropoff');
  String get stepDelivered => _t('step_delivered');
  String get arrivedAtPickupSnack => _t('arrived_at_pickup_snack');
  String get arrivedAtDropoffSnack => _t('arrived_at_dropoff_snack');
  String get deliveryCompletedSnack => _t('delivery_completed_snack');
  String get couldNotConfirmPickup => _t('could_not_confirm_pickup');
  String get couldNotMarkDelivered => _t('could_not_mark_delivered');
  String get deliveryCancelledSnack => _t('delivery_cancelled_snack');
  String get noClientPhone => _t('no_client_phone');
  String get couldNotOpenDialer => _t('could_not_open_dialer');
  String get destinationNotAvailable => _t('destination_not_available');
  String get deliveryWasCancelled => _t('delivery_was_cancelled');
  String get navigationUnavailable => _t('navigation_unavailable');
  String get arrivalHintHeadPickup => _t('arrival_hint_head_pickup');
  String get arrivalHintAtPickupConfirm => _t('arrival_hint_at_pickup_confirm');
  String arrivalHintCloserPickup(String dist) =>
      _t('arrival_hint_closer_pickup').replaceAll('{dist}', dist);
  String get arrivalHintGotPackage => _t('arrival_hint_got_package');
  String get arrivalHintHeadDropoff => _t('arrival_hint_head_dropoff');
  String get arrivalHintAtDropoffHand => _t('arrival_hint_at_dropoff_hand');
  String arrivalHintCloserDropoff(String dist) =>
      _t('arrival_hint_closer_dropoff').replaceAll('{dist}', dist);
  String get arrivalHintHandOver => _t('arrival_hint_hand_over');
  String get driverDefaultName => _t('driver_default_name');
  String get soonWord => _t('soon_word');

  // ═══════════════════════════════════════════════════════
  // CLIENT NOTIFICATIONS (TNOT templates)
  // ═══════════════════════════════════════════════════════
  String get notifPickupTitle => _t('notif_pickup_title');
  String get notifPickupMessage => _t('notif_pickup_message');
  String get notifDeliveredTitle => _t('notif_delivered_title');
  String get notifDeliveredMessage => _t('notif_delivered_message');
  String get notifArrivedTitle => _t('notif_arrived_title');
  String get notifArrivedMessage => _t('notif_arrived_message');
  String get notifCancelledTitle => _t('notif_cancelled_title');
  String notifCancelledMessage(String reason) =>
      _t('notif_cancelled_message').replaceAll('{reason}', reason);

  // ═══════════════════════════════════════════════════════
  // BACKGROUND LOCATION NOTIFICATION
  // ═══════════════════════════════════════════════════════
  String get locationSharingContent => _t('location_sharing_content');
  String get locationSharingActive => _t('location_sharing_active');
  String get locationChannelName => _t('location_channel_name');
  String get locationChannelDesc => _t('location_channel_desc');

  // ═══════════════════════════════════════════════════════
  // SERVICE / BACKEND EXTRA MESSAGES
  // ═══════════════════════════════════════════════════════
  String get failedToRegisterDevice => _t('failed_to_register_device');
  String get failedToUpdateStatus => _t('failed_to_update_status');
  String get failedToFetchOrders => _t('failed_to_fetch_orders');
  String get failedToAcceptRequest => _t('failed_to_accept_request');
  String get failedToFetchOrderDetails => _t('failed_to_fetch_order_details');
  String get failedToFetchCancelReasons => _t('failed_to_fetch_cancel_reasons');
  String get failedToCancelOrder => _t('failed_to_cancel_order');

    // ═══════════════════════════════════════════════════════
  // APP SELF-UPDATE
  // ═══════════════════════════════════════════════════════
  String get updateTitle => _t('update_title');
  String get updateMandatoryTitle => _t('update_mandatory_title');
  String updateSubtitle(String appName) =>
      _t('update_subtitle').replaceAll('{appName}', appName);
  String get updateMandatorySubtitle => _t('update_mandatory_subtitle');
  String get updateWhatsNew => _t('update_whats_new');
  String get updateCurrent => _t('update_current');
  String get updateLatest => _t('update_latest');
  String get updateLater => _t('update_later');
  String get updateDownload => _t('update_download');
  String get updateInstall => _t('update_install');
  String get updatePreparing => _t('update_preparing');
  String get updateAllowButton => _t('update_allow_button');
  String get updateAllowHint => _t('update_allow_hint');
  String get updateFailed => _t('update_failed');
  String get updatePause => _t('update_pause');
  String get updateResume => _t('update_resume');
  String get updateOffline => _t('update_offline');
  String get updateIncomplete => _t('update_incomplete');
  String updateServerError(String code) =>
      _t('update_server_error').replaceAll('{code}', code);
  String updateEtaLeft(String time) =>
      _t('update_eta_left').replaceAll('{time}', time);
  String updateSavedProgress(String done, String total) =>
      _t('update_saved_progress')
          .replaceAll('{done}', done)
          .replaceAll('{total}', total);
  String get updateInstallFailed => _t('update_install_failed');
  String get updateNotifDownloadingTitle => _t('update_notif_downloading_title');
  String get updateNotifReadyTitle => _t('update_notif_ready_title');
  String updateNotifReadyBody(String version) =>
      _t('update_notif_ready_body').replaceAll('{version}', version);
  String get updateNotifFailedTitle => _t('update_notif_failed_title');
  String get updateNotifFailedBody => _t('update_notif_failed_body');
  String get updateCheck => _t('update_check');
  String get updateUpToDate => _t('update_up_to_date');
    // ═══════════════════════════════════════════════════════
  // ACCOUNT / DEVICE BLOCKED
  // ═══════════════════════════════════════════════════════
  String get blockedTitle => _t('blocked_title');
  String get blockedMessage => _t('blocked_message');
  String get blockedReason => _t('blocked_reason');
  String get blockedNoReason => _t('blocked_no_reason');
  String get blockedCheckAgain => _t('blocked_check_again');
  String get blockedOffline => _t('blocked_offline');
  String get blockedSupport => _t('blocked_support');
  String get blockedSignOut => _t('blocked_sign_out');

  // ═══════════════════════════════════════════════════════
  // PARAMETERISED METHODS
  // ═══════════════════════════════════════════════════════
  String newRequests(int count) =>
      _t('new_requests').replaceAll('{count}', '$count');
  String comingSoon(String feature) =>
      _t('coming_soon').replaceAll('{feature}', feature);
  String memberSince(int year) =>
      _t('member_since').replaceAll('{year}', '$year');
  String firstNameLabel(String name) =>
      _t('first_name_label').replaceAll('{name}', name);
  String lastNameLabel(String name) =>
      _t('last_name_label').replaceAll('{name}', name);
  String attemptOf(int attempt, int max) => _t('attempt_of')
      .replaceAll('{attempt}', '$attempt')
      .replaceAll('{max}', '$max');
  String failedAfterAttempts(int max) =>
      _t('failed_after_attempts').replaceAll('{max}', '$max');
  String connectionIssuesMessage(int max) =>
      _t('connection_issues_message').replaceAll('{max}', '$max');
  String requiredDocuments(int count) =>
      _t('required_documents').replaceAll('{count}', '$count');
  String pleaseUpload(String docs) =>
      _t('please_upload').replaceAll('{docs}', docs);

  // ═══════════════════════════════════════════════════════
  // TRANSLATION DATABASE
  // ═══════════════════════════════════════════════════════
  static const Map<String, Map<String, String>> _translations = {
    // ─────────────────── ENGLISH ───────────────────
    'en': {
      // Common
      'app_name': 'Transitoo Driver',
      'ok': 'OK',
      'cancel': 'Cancel',
      'close': 'Close',
      'sign_out': 'Sign Out',
      'error_generic': 'Something went wrong. Please try again.',
      'coming_soon': '{feature} screen coming soon!',
      'retry': 'Retry',
      'required': 'Required',
      'paid': 'Paid',
      'driver_default': 'Driver',
      'unknown_client': 'Unknown',
      'not_available': 'N/A',
      'today': 'Today',
      'yesterday': 'Yesterday',
      'something_went_wrong': 'Something went wrong',
      'refresh': 'Refresh',
      'try_again': 'Try Again',
      // Nav / chip
      'nav_home': 'Home',
      'nav_wallet': 'Wallet',
      'nav_vehicle': 'Vehicle',
      'nav_profile': 'Profile',
      'ride_request_from': 'Ride request from {name}',
      'ride_requests_waiting': '{count} ride requests waiting',
      'tap_to_view_details': 'Tap to view details',
      // Wallet onboarding
      'wallet_setup_title': 'Let\'s Get You Paid!',
      'wallet_setup_subtitle':
          'Hey there! To make sure you get paid smoothly for every ride, we just need to set up your digital wallet. It takes only a second!',
      'setup_wallet_button': 'Set Up My Wallet',
      'setting_up_wallet': 'Setting up your wallet...',
      'wallet_setup_success': 'All set! Let\'s hit the road!',
      'wallet_setup_failed':
          'Oops! Couldn\'t set up your wallet. Please try again.',
      'wallet_info_title': 'Your Digital Wallet',
      'wallet_info_message':
          'As a Freelance Driver, your earnings are securely stored here.\n'
          '• 1 Point = 1 FCFA (Platform Rate)\n'
          '• Purchase points to boost your account.\n'
          '• All trip earnings are automatically credited.',
      'got_it': 'Got it!',
      'wallet_title': 'My Wallet',
      'my_wallet': 'My Wallet',
      'purchase_points': 'Purchase Points',
      'purchase_points_title': 'Buy Points',
      'purchase_points_subtitle':
          'Enter the amount in FCFA you wish to convert to points.',
      'amount_in_fcfa': 'Amount (FCFA)',
      'exchange_rate': 'Exchange Rate',
      'purchase_success': 'Points purchased successfully!',
      'no_recent_transactions': 'No recent transactions',
      'deposit_successful': 'Deposit Successful',
      'deposit_success_message':
          'You have successfully added {amount} FCFA to your wallet.',
      'check_your_phone': 'Check Your Phone',
      'payment_request_sent':
          'We have sent a payment request to {phone}. Please enter your Mobile Money PIN to complete the deposit.',
      'ive_paid': "I've Paid",
      'deposit_rate_info':
          '1 FCFA = 1 Point. Select amount and mobile money operator.',
      'operator_label': 'Operator',
      'processing': 'Processing...',
      'deposit_now': 'Deposit Now',
      'enter_valid_amount': 'Please enter a valid amount',
      'enter_valid_phone': 'Please enter a valid phone number',
      'deposit_failed': 'Deposit failed',
      'failed_to_check_wallet': 'Failed to check wallet',
      'failed_to_create_wallet': 'Failed to create wallet',
      'failed_to_fetch_points_config': 'Failed to fetch points config',
      // Points gate / alert sound
      'insufficient_points_title': 'Insufficient Points',
      'insufficient_points_message':
          'You need {required} points to accept this order ({amount}). '
          'Your current balance is {available} points. '
          'Top up your wallet to accept orders.',
      'no_points_wallet_title': 'Wallet Not Found',
      'no_points_wallet_message':
          'You need a wallet with points to accept orders. '
          'Please set up your wallet first.',
      'wallet_inactive_title': 'Wallet Inactive',
      'wallet_inactive_message':
          'Your wallet is not active. Please contact support '
          'before accepting orders.',
      'points_check_failed_title': 'Could Not Verify Points',
      'points_check_failed_message':
          'We could not check your points balance. '
          'Please check your connection and try again.',
      'top_up_wallet': 'Top Up Wallet',
      'close_request': 'Close Request',
      'required_points_label': 'Required',
      'available_points_label': 'Available',
      'points_rate_info': 'Rate: 1 point = {rate} FCFA',
      'mute_alert_sound': 'Mute alert sound',
      'unmute_alert_sound': 'Unmute alert sound',
            // Top up & accept (dynamic resume flow)
      'top_up_to_accept_title': 'Top Up & Accept',
      'top_up_to_accept_subtitle':
          'Add the exact points needed for this request. '
          'We will accept it automatically if it is still available.',
      'amount_needed_label': 'Amount needed',
      'points_missing_label': 'Missing',
      'order_still_available': 'Request still available',
      'order_availability_checking': 'Checking availability…',
      'order_availability_unknown':
          'Availability unknown — check your connection',
      'pay_and_accept': 'Pay & Accept Request',
      'contacting_payment': 'Sending payment request…',
      'step_payment_sent': 'Payment request sent',
      'step_waiting_payment': 'Waiting for your Mobile Money confirmation',
      'step_verifying_balance': 'Verifying your points balance',
      'step_checking_order': 'Checking the request is still available',
      'step_accepting': 'Accepting the request',
      'step_opening_delivery': 'Request accepted — opening delivery',
      'enter_pin_hint':
          'Enter your Mobile Money PIN on your phone to confirm the payment.',
      'ive_paid_check_now': "I've paid — check now",
      'payment_confirmed': 'Payment confirmed',
      'order_taken_during_topup_title': 'Request already taken',
      'order_taken_during_topup_message':
          'Another driver accepted this request while you were topping up. '
          'Your points are safe in your wallet for the next request.',
      'order_cancelled_during_topup_title': 'Request cancelled',
      'order_cancelled_during_topup_message':
          'The client cancelled this request. '
          'Any points you added remain in your wallet.',
      'order_not_found_message': 'This request no longer exists.',
      'points_safe_in_wallet': 'Your points are safe in your wallet.',
      'not_charged_note': 'You were not charged.',
      'payment_not_confirmed_title': 'Payment not confirmed yet',
      'payment_not_confirmed_message':
          'We could not confirm your payment yet. If you entered your PIN, '
          'tap "Check again". No money is ever lost — deposits are '
          'reconciled automatically.',
      'check_again': 'Check again',
      'open_my_wallet': 'Open my wallet',
      'points_gate_topup_hint':
          'This request stays visible to other drivers while you top up. '
          'It will be accepted automatically if still available.',
      'amount_below_needed': 'The amount must be at least {amount}',
      'verify_request_failed_title': 'Could not verify',
      'verify_request_failed_message':
          'Could not verify the request. Check your connection and retry.',
      'balance_not_updated_hint':
          'Balance not updated yet. If you completed the payment, '
          'wait a few seconds and check again.',
      'payment_window_left': 'Time left: {time}',
      // User-friendly errors
      'error_no_connection':
          'No internet connection. Please check your network and try again.',
      'error_server_timeout':
          'The server is taking too long to respond. Please try again.',
      'error_server_unavailable':
          'Our servers are temporarily unavailable. Please try again later.',
      'error_invalid_credentials':
          'The email or password you entered is incorrect. Please try again.',
      'error_too_many_attempts':
          "You've tried too many times. Please wait a moment and try again.",
      'error_account_locked':
          'Your account has been locked. Please contact support.',
      'error_driver_only':
          'Access denied. This application is restricted to drivers only.',
      // Splash
      'splash_tagline': 'The transport that moves forward',
      // Driving mode
      'start_navigation': 'Navigate',
      'exit_navigation': 'Exit Navigation',
      'calculating_route': 'Calculating route...',
      'you_have_arrived': 'You have arrived at your destination',
      'in_x_kilometers': 'In {km} kilometer',
      'in_x_meters': 'In {m} meters',
      'turn_left': 'Turn left',
      'turn_right': 'Turn right',
      'continue_straight': 'Continue straight',
      'voice_navigation_active': 'Voice navigation active',
      'steps_remaining': '{n} steps remaining',
      'waiting_for_gps': 'Waiting for GPS signal…',
      'voice_guidance_unavailable':
          'Voice guidance unavailable. Check your connection.',
      'head_to_pickup': 'Head to the pickup point',
      'head_to_dropoff': 'Head to the drop-off point',
      // Login
      'welcome_back': 'Welcome back',
      'sign_in_subtitle': 'Sign in to your driver account',
      'email_or_phone': 'Email or Phone Number',
      'enter_credentials': 'Enter your credentials',
      'password': 'Password',
      'enter_password': 'Enter your password',
      'remember_me': 'Remember me',
      'forgot_password': 'Forgot password?',
      'sign_in': 'Sign In',
      'secure_fleet_gateway': 'Secure Fleet Gateway',
      'enter_email_error': 'Please enter your email or phone number',
      'enter_password_error': 'Please enter your password',
      'password_length_error': 'Password must be at least 6 characters',
      'login_failed': 'Login failed',
      // OTP
      'verify_account': 'Verify Account',
      'verification_code': 'Verification Code',
      'otp_subtitle':
          'Enter the 6-digit code sent to your registered email address.',
      'resend_code': 'Resend code',
      'resend_code_in': 'Resend code in 00:{time}',
      'verify': 'Verify',
      'enter_all_digits': 'Please enter all 6 digits',
      'login_successful': 'Login successful!',
      'otp_resent': 'OTP resent!',
      'invalid_otp': 'Invalid OTP',
      'failed_to_resend_otp': 'Failed to resend OTP',
      'youre_available': "You're available",
      'youre_offline': "You're not available",
      'ready_for_pickup': 'Clients can see you and send requests',
      'no_ride_requests': "Clients can't see you",
      // Home
      'good_morning': 'Good morning',
      'good_afternoon': 'Good afternoon',
      'good_evening': 'Good evening',
      'gps_disabled_availability':
          'GPS is disabled — enable it to become available',
      'youre_busy': "You're Busy",
      'complete_delivery_first': "You're currently having a request",
      'total_trips': 'TOTAL TRIPS',
      'avg_rating': 'AVG RATING',
      'recent_activity': 'Recent Activity',
      'view_all': 'View All',
      'gps_required': 'GPS Required',
      'gps_required_message':
          'This app needs GPS to function properly. '
          'Please enable location services to continue '
          'receiving ride requests.',
      'gps_is_disabled': 'GPS is disabled',
      'no_active_delivery': 'No active delivery found',
      'could_not_open_delivery': 'Could not open active delivery',
      'cannot_go_online':
          'Unable to make you visible. Check your GPS and try again.',
      'no_recent_deliveries': 'No recent deliveries',
      // Post-login
      'setting_up_account': 'Setting up your account',
      'preparing_account': 'Preparing your account...',
      'register_device': 'Register Device',
      'register_device_desc': 'Connecting your device to the server',
      'verify_kyc': 'Verify KYC Status',
      'verify_kyc_desc': 'Checking your verification documents',
      'connect_notifications': 'Connect Notifications',
      'connect_notifications_desc': 'Enabling real-time request alerts',
      'notification_connecting': 'Connecting to notification service...',
      'all_set': 'All set! Redirecting...',
      'connection_issues': 'Connection Issues',
      'connection_issues_message':
          'Some services could not be reached after {max} attempts. '
          'The app will continue, but certain features may not work '
          'properly. Please check your internet connection and try again later.',
      'continue_to_app': 'Continue to App',
      'attempt_of': 'Attempt {attempt} of {max}',
      'completed': 'Completed',
      'failed_after_attempts': 'Failed after {max} attempts',
      'skipped': 'Skipped',
      'network_warning':
          'Some services are unreachable. Retrying remaining tasks...',
      'view_active_delivery': 'View Active Delivery',
      'task_vehicle_check': 'Vehicle check',
      'task_kyc_check': 'KYC check',
      'task_wallet_check': 'Earnings wallet',
      'task_notifications': 'Notification connection',
      // Profile
      'account': 'Account',
      'personal_information': 'Personal Information',
      'email_address': 'Email Address',
      'phone_number': 'Phone Number',
      'not_set': 'Not set',
      'kyc_verification': 'KYC Verification',
      'kyc_not_submitted': 'Not submitted — upload required',
      'kyc_under_review': 'Under review',
      'kyc_verified': 'Verified',
      'kyc_done': 'Done',
      'kyc_action': 'Action',
      'kyc_pending': 'Pending',
      'member_since': 'Member since {year}',
      'active': 'Active',
      'inactive': 'Inactive',
      'preferences': 'Preferences',
      'language': 'Language',
      'support': 'Support',
      'help_center': 'Help Center',
      'contact_support': 'Contact Support',
      'terms_of_service': 'Terms of Service',
      'privacy_policy': 'Privacy Policy',
      'sign_out_confirm_title': 'Sign Out',
      'sign_out_confirm_message':
          'Are you sure you want to sign out of your account?',
      'edit_profile': 'Edit Profile',
      'edit_profile_subtitle': 'Update your personal information',
      'first_name_label': 'First Name: {name}',
      'last_name_label': 'Last Name: {name}',
      'auth_required': 'Authentication required. Please log in again.',
      'kyc_check_failed': 'Failed to check KYC status. Please try again.',
      'failed_availability': 'Failed to update availability',
      'connection_error':
          'Could not update availability. Check your connection.',
      'select_language': 'Select Language',
      'language_changed': 'Language changed to English',
      // KYC upload / status
      'upload_required_docs':
          'Upload required documents to complete your profile',
      'required_documents': 'Required Documents ({count})',
      'tap_to_upload': 'Tap to upload',
      'select_image_source': 'Select Image Source',
      'camera': 'Camera',
      'gallery': 'Gallery',
      'submit_documents': 'Submit Documents',
      'documents_submitted': 'Documents submitted successfully!',
      'missing_auth_data': 'Missing authentication data. Please login again.',
      'failed_to_load_requirements': 'Failed to load requirements',
      'documents_upload_failed': 'Failed to upload documents',
      'kyc_incomplete': 'KYC incomplete',
      'my_kyc_documents': 'My KYC Documents',
      'no_kyc_profile_found': 'No KYC profile found for this driver',
      'no_kyc_profile': 'No KYC profile found',
      'failed_to_load_kyc': 'Failed to load KYC data',
      'unable_to_load_preview': 'Unable to load preview',
      'no_documents_found': 'No documents found',
      'kyc_status_label': 'KYC Status',
      'submitted_documents': 'Submitted Documents ({count})',
      'unknown_file': 'Unknown file',
      'preview_document': 'Preview Document',
      'status_approved': 'APPROVED',
      'status_rejected': 'REJECTED',
      'status_pending_review': 'PENDING REVIEW',
      'status_pending': 'PENDING',
      'status_not_submitted': 'NOT SUBMITTED',
      'no_vehicle_title': 'No vehicle assigned',
      'no_vehicle_message':
          'Your administrator hasn\'t assigned a vehicle to you yet. '
          'You can\'t go online until one is assigned. '
          'We\'ll keep checking automatically and continue as soon as one is assigned.',
      'no_vehicle_hint': 'No vehicle assigned — you can\'t go online',
      'no_vehicle_checking': 'Checking for assignment…',
      'no_vehicle_last_checked': 'Last checked: {time}',
      'no_vehicle_auto_check': 'Automatic check every {seconds}s',
      'check_now': 'Check now',
      'vehicle_assigned_success': 'Vehicle assigned! Going online…',
      'please_upload': 'Please upload: {docs}',
      // Vehicle screen / widgets
      'my_vehicle': 'My Vehicle',
      'assigned_vehicle_details': 'Your assigned vehicle details',
      'vehicle_identity': 'Identity',
      'vehicle_specifications': 'Specifications',
      'vehicle_documents': 'Documents',
      'vehicle_photos': 'Photos',
      'offline_cached_data': 'Offline mode — showing cached data',
      'could_not_verify_assignment': 'Could not verify vehicle assignment',
      'failed_to_load_vehicle': 'Failed to load vehicle',
      'failed_to_load_assignments': 'Failed to load assignments',
      'vehicle_fallback': 'Vehicle',
      'no_image': 'No Image',
      'could_not_load_image': 'Could not load image',
      'unknown_status': 'UNKNOWN',
      'chassis_number': 'Chassis Number',
      'registration_label': 'Registration',
      'copied_label': '{label} copied',
      'spec_color': 'Color',
      'spec_fuel': 'Fuel',
      'spec_transmission': 'Transmission',
      'spec_generation': 'Generation',
      'spec_capacity': 'Capacity',
      'spec_description': 'Description',
      'status_label': 'Status',
      'created_label': 'Created',
      'last_updated_label': 'Last Updated',
      'view_document': 'View',
      'unavailable_document': 'Unavailable',
      'document_fallback': 'Document',
      'preview_not_available': 'Preview not available',
      'copy_url': 'Copy URL',
      'url_copied': 'URL copied',
      'vehicle_empty_message':
          'Your administrator has not assigned a vehicle yet.',
      // Request alert / multi-request
      'new_request': 'NEW REQUEST',
      'new_requests': '{count} NEW REQUESTS',
      'new_ride_request': 'New ride request',
      'choose_request_to_accept': 'Choose a request to accept',
      'client_needs_ride': 'A client needs a ride in your area',
      'compare_before_accepting':
          'Compare price, distance and ETA before accepting',
      'client': 'Client',
      'phone': 'Phone',
      'price': 'Price',
      'pickup': 'Pickup',
      'delivery': 'Delivery',
      'loading_address': 'Loading address...',
      'loading_pickup': 'Loading pickup...',
      'loading_dropoff': 'Loading drop-off...',
      'nearby_location': 'Nearby location',
      'unknown_location': 'Unknown location',
      'accepting': 'Accepting...',
      'accept_request': 'Accept Request',
      'cancel_request': 'Refuse Request',
      'request_already_taken':
          'This request was already taken by another driver.',
      'client_cancelled_request': 'The client cancelled this request',
      'client_cancelled_named': 'Client cancelled: {name}',
      'order_cancelled_by_client': 'Order cancelled by client',
      'order_cancelled_by_client_message':
          'The client cancelled this order while it was assigned to you. '
          'You are being returned to the home screen.',
      'back_to_home': 'Back to Home',
      'status_cancelled_by_client': 'Cancelled by client',
      'decline_request': 'Decline Request',
      'select_cancellation_reason':
          'Select a reason for cancelling this request',
      'no_cancellation_reasons': 'No cancellation reasons available',
      'try_again_or_contact_support': 'Please try again or contact support',
      'additional_comment_optional': 'Additional comment (optional)',
      'add_more_details_cancellation': 'Add more details about cancellation',
      'confirm_cancellation': 'Confirm Cancellation',
      'back': 'Back',
      'failed_to_cancel': 'Failed to cancel',
      'seconds_ago': '{n}s ago',
      'minutes_ago': '{n}m ago',
      'hours_ago': '{n}h ago',
      // Route map
      'route_map': 'Route Map',
      'distance_to_pickup': 'Distance to pickup',
      'pickup_to_dropoff': 'Pickup to dropoff',
      'you_label': 'You',
      // Active delivery
      'delivery_number': 'Delivery #{id}',
      'delivery_details': 'Delivery Details',
      'call_client': 'Call Client',
      'earnings_label': 'Earnings',
      'eta_label': 'ETA',
      'distance_label': 'Distance',
      'confirm_package_pickup': 'Confirm Package Pickup',
      'complete_delivery': 'Complete Delivery',
      'delivery_cancelled_label': 'Delivery cancelled',
      'report_issue': 'Report an Issue',
      'report_issue_delivery': 'Report an issue with this delivery',
      'delivery_info': 'Delivery Info',
      'cancel_delivery_title': 'Cancel Delivery',
      'select_cancel_reason_delivery':
          'Select a reason for cancelling this delivery',
      'no_cancellation_reasons_support':
          'No cancellation reasons available. Please contact support.',
      'could_not_load_cancel_reasons':
          'Could not load cancellation reasons.',
      'status_accepted': 'Accepted',
      'status_heading_to_pickup': 'Heading to Pickup',
      'status_at_pickup': 'At Pickup',
      'status_picked_up': 'Package Picked Up',
      'status_heading_to_dropoff': 'Heading to Drop-off',
      'status_at_dropoff': 'At Drop-off',
      'status_delivered': 'Delivered',
      'step_accepted': 'Accepted',
      'step_to_pickup': 'To Pickup',
      'step_picked_up': 'Picked Up',
      'step_to_dropoff': 'To Drop-off',
      'step_delivered': 'Delivered',
      'arrived_at_pickup_snack': 'You have arrived at the pickup point',
      'arrived_at_dropoff_snack': 'You have arrived at the drop-off point',
      'delivery_completed_snack': 'Delivery completed',
      'could_not_confirm_pickup': 'Could not confirm the pickup.',
      'could_not_mark_delivered':
          'Could not mark the package delivered.',
      'delivery_cancelled_snack':
          'Delivery cancelled — the client has been notified',
      'no_client_phone': 'No client phone number for this delivery.',
      'could_not_open_dialer': 'Could not open the phone dialer.',
      'destination_not_available': 'Destination not available',
      'delivery_was_cancelled': 'This delivery was cancelled.',
      'navigation_unavailable':
          'Navigation is no longer available for this delivery.',
      'arrival_hint_head_pickup':
          'Head to the pickup point — arrival is detected automatically',
      'arrival_hint_at_pickup_confirm':
          'You are at the pickup point — confirm once you have the package',
      'arrival_hint_closer_pickup':
          'Get closer to the pickup point • {dist} away',
      'arrival_hint_got_package':
          'Got the package? Tap "Confirm Package Pickup"',
      'arrival_hint_head_dropoff':
          'Head to the drop-off point — arrival is detected automatically',
      'arrival_hint_at_dropoff_hand':
          'You are at the drop-off point — hand over the package',
      'arrival_hint_closer_dropoff':
          'Get closer to the drop-off point • {dist} away',
      'arrival_hint_hand_over':
          'Hand over the package, then tap "Complete Delivery"',
      'driver_default_name': 'Your Transitoo driver',
      'soon_word': 'soon',
      // Client notifications
      'notif_pickup_title': 'Your package has been picked up',
      'notif_pickup_message':
          'Your driver has collected your package and is on the way.',
      'notif_delivered_title': 'Your package has been delivered',
      'notif_delivered_message': 'Thank you for choosing Transitoo.',
      'notif_arrived_title':
          'Your driver has arrived at the drop-off point',
      'notif_arrived_message': 'Please receive your package.',
      'notif_cancelled_title': 'Your delivery has been cancelled',
      'notif_cancelled_message':
          'Your delivery was cancelled by the driver. Reason: {reason}',
      // Background location notification
      'location_sharing_content': 'Sharing your location...',
      'location_sharing_active': 'Location sharing active',
      'location_channel_name': 'Transitoo Location',
      'location_channel_desc':
          'Shows when Transitoo is sharing your location',
      // Service / backend extras
      'failed_to_register_device': 'Failed to register device',
      'failed_to_update_status': 'Failed to update status',
      'failed_to_fetch_orders': 'Failed to fetch orders',
      'failed_to_accept_request': 'Failed to accept request',
      'failed_to_fetch_order_details': 'Failed to fetch order details',
      'failed_to_fetch_cancel_reasons':
          'Failed to fetch cancellation reasons',
      'failed_to_cancel_order': 'Failed to cancel order',
            // App self-update
      'update_title': 'Update available',
      'update_mandatory_title': 'Update required',
      'update_subtitle': 'A new version of {appName} is ready to install.',
      'update_mandatory_subtitle':
          'This version is no longer supported. Install the latest version to continue using Transitoo.',
      'update_whats_new': "What's new",
      'update_current': 'Current',
      'update_latest': 'New',
      'update_later': 'Later',
      'update_download': 'Download update',
      'update_install': 'Install update',
      'update_preparing': 'Opening installer…',
      'update_allow_button': 'Open settings',
      'update_allow_hint':
          'Android needs your permission to install updates from Transitoo. Enable "Allow from this source", then return to the app — installation continues automatically.',
      'update_failed': 'Download failed. Check your connection and retry.',
      'update_pause': 'Pause',
      'update_resume': 'Resume download',
      'update_offline':
          'No internet connection. The download will resume automatically when you\'re back online.',
      'update_incomplete': 'The download was incomplete. Please try again.',
      'update_server_error':
          'The update server returned an error ({code}). Please try again.',
      'update_eta_left': '{time} left',
      'update_saved_progress': '{done} of {total} already downloaded',
      'update_install_failed': 'Could not open the installer. Please try again.',
      'update_notif_downloading_title': 'Downloading Transitoo update',
      'update_notif_ready_title': 'Update ready to install',
      'update_notif_ready_body':
          'Tap to open Transitoo Driver and install version {version}.',
      'update_notif_failed_title': 'Update download paused',
      'update_notif_failed_body': 'Tap to resume the download.',
      'update_check': 'Check for updates',
      'update_up_to_date': 'You are on the latest version',
            // Account / device blocked
      'blocked_title': 'Account suspended',
      'blocked_message':
          'Your account has been suspended by Transitoo. You cannot accept or manage deliveries from this account or device.',
      'blocked_reason': 'Reason',
      'blocked_no_reason': 'Contact support for more information.',
      'blocked_check_again': 'Check again',
      'blocked_offline': 'Could not reach the server. Check your connection.',
      'blocked_support': 'Contact support',
      'blocked_sign_out': 'Sign out',
    },

    // ─────────────────── FRENCH ───────────────────
    'fr': {
      // Common
      'app_name': 'Transitoo Chauffeur',
      'ok': 'OK',
      'cancel': 'Annuler',
      'close': 'Fermer',
      'sign_out': 'Déconnexion',
      'error_generic': 'Une erreur est survenue. Veuillez réessayer.',
      'coming_soon': "L'écran {feature} arrive bientôt !",
      'retry': 'Réessayer',
      'required': 'Obligatoire',
      'paid': 'Payé',
      'driver_default': 'Chauffeur',
      'unknown_client': 'Inconnu',
      'not_available': 'N/D',
      'today': "Aujourd'hui",
      'yesterday': 'Hier',
      'something_went_wrong': 'Une erreur est survenue',
      'refresh': 'Actualiser',
      'try_again': 'Réessayer',
      // Nav / chip
      'nav_home': 'Accueil',
      'nav_wallet': 'Portefeuille',
      'nav_vehicle': 'Véhicule',
      'nav_profile': 'Profil',
      'ride_request_from': 'Demande de course de {name}',
      'ride_requests_waiting': '{count} demandes de course en attente',
      'tap_to_view_details': 'Appuyez pour voir les détails',
      // User-friendly errors
      'error_no_connection':
          'Aucune connexion Internet. Veuillez vérifier votre réseau et réessayer.',
      'error_server_timeout':
          'Le serveur met trop de temps à répondre. Veuillez réessayer.',
      'error_server_unavailable':
          'Nos serveurs sont temporairement indisponibles. Veuillez réessayer plus tard.',
      'error_invalid_credentials':
          "L'adresse e-mail ou le mot de passe est incorrect. Veuillez réessayer.",
      'error_too_many_attempts':
          'Vous avez essayé trop de fois. Veuillez attendre un moment et réessayer.',
      'error_account_locked':
          'Votre compte a été verrouillé. Veuillez contacter le support.',
      'error_driver_only':
          'Accès refusé. Cette application est réservée aux chauffeurs.',
      // Splash
      'splash_tagline': 'Le transport qui avance',
      'youre_available': 'Vous êtes visible',
      'youre_offline': "Vous n'êtes pas visible",
      'ready_for_pickup':
          'Les clients peuvent vous voir et vous envoyer des courses',
      'no_ride_requests': 'Les clients ne peuvent pas vous voir',
      // Login
      'welcome_back': 'Bon retour',
      'sign_in_subtitle': 'Connectez-vous à votre compte chauffeur',
      'email_or_phone': 'E-mail ou numéro de téléphone',
      'enter_credentials': 'Saisissez vos identifiants',
      'password': 'Mot de passe',
      'enter_password': 'Saisissez votre mot de passe',
      'remember_me': 'Se souvenir de moi',
      'forgot_password': 'Mot de passe oublié ?',
      'sign_in': 'Se connecter',
      'secure_fleet_gateway': 'Passerelle flotte sécurisée',
      'enter_email_error':
          'Veuillez saisir votre e-mail ou numéro de téléphone',
      'enter_password_error': 'Veuillez saisir votre mot de passe',
      'password_length_error':
          'Le mot de passe doit comporter au moins 6 caractères',
      'login_failed': 'Échec de la connexion',
      // OTP
      'verify_account': 'Vérifier le compte',
      'verification_code': 'Code de vérification',
      'otp_subtitle':
          'Saisissez le code à 6 chiffres envoyé à votre adresse e-mail enregistrée.',
      'resend_code': 'Renvoyer le code',
      'resend_code_in': 'Renvoyer le code dans 00:{time}',
      'verify': 'Vérifier',
      'enter_all_digits': 'Veuillez saisir les 6 chiffres',
      'login_successful': 'Connexion réussie !',
      'otp_resent': 'Code OTP renvoyé !',
      'invalid_otp': 'OTP invalide',
      'failed_to_resend_otp': 'Échec du renvoi du code OTP',
      'view_active_delivery': 'Voir la livraison active',
      // Driving mode
      'start_navigation': 'Naviguer',
      'exit_navigation': 'Quitter la navigation',
      'calculating_route': 'Calcul de l\'itinéraire...',
      'you_have_arrived': 'Vous êtes arrivé à destination',
      'in_x_kilometers': 'Dans {km} kilomètre',
      'in_x_meters': 'Dans {m} mètres',
      'turn_left': 'Tournez à gauche',
      'turn_right': 'Tournez à droite',
      'continue_straight': 'Continuez tout droit',
      'voice_navigation_active': 'Navigation vocale active',
      'steps_remaining': '{n} étapes restantes',
      'waiting_for_gps': 'En attente du signal GPS…',
      'voice_guidance_unavailable':
          'Guidage vocal indisponible. Vérifiez votre connexion.',
      'head_to_pickup': 'Dirigez-vous vers le point de retrait',
      'head_to_dropoff': 'Dirigez-vous vers le point de livraison',
      // Wallet onboarding
      'wallet_setup_title': 'Prêt à être payé !',
      'wallet_setup_subtitle':
          'Salut ! Pour que tu sois payé sans problème à chaque course, on doit juste configurer ton portefeuille numérique. Ça prend une seconde !',
      'setup_wallet_button': 'Configurer mon portefeuille',
      'setting_up_wallet': 'Configuration du portefeuille en cours...',
      'wallet_setup_success': 'C\'est fait ! En route !',
      'wallet_setup_failed':
          'Oups ! Impossible de configurer le portefeuille. Réessaie.',
      'wallet_info_title': 'Votre Portefeuille Numérique',
      'wallet_info_message':
          'En tant que Chauffeur Freelance, vos gains sont stockés ici en toute sécurité.\n'
          '• 1 Point = 1 FCFA (Taux Plateforme)\n'
          '• Achetez des points pour recharger votre compte.\n'
          '• Tous vos gains de courses sont crédités automatiquement.',
      'got_it': 'Compris !',
      'wallet_title': 'Mon Portefeuille',
      'my_wallet': 'Mon Portefeuille',
      'purchase_points': 'Acheter des Points',
      'purchase_points_title': 'Acheter des Points',
      'purchase_points_subtitle':
          'Entrez le montant en FCFA que vous souhaitez convertir en points.',
      'amount_in_fcfa': 'Montant (FCFA)',
      'exchange_rate': 'Taux de change',
      'purchase_success': 'Points achetés avec succès !',
      'no_recent_transactions': 'Aucune transaction récente',
      'deposit_successful': 'Dépôt réussi',
      'deposit_success_message':
          'Vous avez ajouté {amount} FCFA à votre portefeuille avec succès.',
      'check_your_phone': 'Vérifiez votre téléphone',
      'payment_request_sent':
          'Nous avons envoyé une demande de paiement au {phone}. Veuillez saisir votre code PIN Mobile Money pour finaliser le dépôt.',
      'ive_paid': "J'ai payé",
      'deposit_rate_info':
          "1 FCFA = 1 Point. Sélectionnez le montant et l'opérateur Mobile Money.",
      'operator_label': 'Opérateur',
      'processing': 'Traitement...',
      'deposit_now': 'Déposer maintenant',
      'enter_valid_amount': 'Veuillez saisir un montant valide',
      'enter_valid_phone': 'Veuillez saisir un numéro de téléphone valide',
      'deposit_failed': 'Échec du dépôt',
      'failed_to_check_wallet': 'Impossible de vérifier le portefeuille',
      'failed_to_create_wallet': 'Impossible de créer le portefeuille',
      'failed_to_fetch_points_config':
          'Impossible de récupérer la configuration des points',
      // Points gate / alert sound
      'insufficient_points_title': 'Points insuffisants',
      'insufficient_points_message':
          'Vous avez besoin de {required} points pour accepter cette commande ({amount}). '
          'Votre solde actuel est de {available} points. '
          'Rechargez votre portefeuille pour accepter des commandes.',
      'no_points_wallet_title': 'Portefeuille introuvable',
      'no_points_wallet_message':
          'Vous devez avoir un portefeuille avec des points pour accepter des commandes. '
          "Veuillez d'abord configurer votre portefeuille.",
      'wallet_inactive_title': 'Portefeuille inactif',
      'wallet_inactive_message':
          "Votre portefeuille n'est pas actif. Veuillez contacter le support "
          "avant d'accepter des commandes.",
      'points_check_failed_title': 'Vérification impossible',
      'points_check_failed_message':
          'Impossible de vérifier votre solde de points. '
          'Veuillez vérifier votre connexion et réessayer.',
      'top_up_wallet': 'Recharger le portefeuille',
      'close_request': 'Fermer la demande',
      'required_points_label': 'Requis',
      'available_points_label': 'Disponible',
      'points_rate_info': 'Taux : 1 point = {rate} FCFA',
      'mute_alert_sound': 'Couper le son d\'alerte',
      'unmute_alert_sound': 'Activer le son d\'alerte',
            // Top up & accept (flux de reprise dynamique)
      'top_up_to_accept_title': 'Recharger et accepter',
      'top_up_to_accept_subtitle':
          'Ajoutez exactement les points requis pour cette demande. '
          'Nous l\'accepterons automatiquement si elle est toujours disponible.',
      'amount_needed_label': 'Montant requis',
      'points_missing_label': 'Manquants',
      'order_still_available': 'Demande toujours disponible',
      'order_availability_checking': 'Vérification de la disponibilité…',
      'order_availability_unknown':
          'Disponibilité inconnue — vérifiez votre connexion',
      'pay_and_accept': 'Payer et accepter la demande',
      'contacting_payment': 'Envoi de la demande de paiement…',
      'step_payment_sent': 'Demande de paiement envoyée',
      'step_waiting_payment': 'En attente de votre confirmation Mobile Money',
      'step_verifying_balance': 'Vérification de votre solde de points',
      'step_checking_order':
          'Vérification que la demande est toujours disponible',
      'step_accepting': 'Acceptation de la demande',
      'step_opening_delivery': 'Demande acceptée — ouverture de la livraison',
      'enter_pin_hint':
          'Saisissez votre code PIN Mobile Money sur votre téléphone '
          'pour confirmer le paiement.',
      'ive_paid_check_now': 'J\'ai payé — vérifier maintenant',
      'payment_confirmed': 'Paiement confirmé',
      'order_taken_during_topup_title': 'Demande déjà prise',
      'order_taken_during_topup_message':
          'Un autre chauffeur a accepté cette demande pendant votre '
          'rechargement. Vos points restent en sécurité dans votre '
          'portefeuille pour la prochaine demande.',
      'order_cancelled_during_topup_title': 'Demande annulée',
      'order_cancelled_during_topup_message':
          'Le client a annulé cette demande. '
          'Les points ajoutés restent dans votre portefeuille.',
      'order_not_found_message': 'Cette demande n\'existe plus.',
      'points_safe_in_wallet':
          'Vos points sont en sécurité dans votre portefeuille.',
      'not_charged_note': 'Vous n\'avez pas été débité.',
      'payment_not_confirmed_title': 'Paiement non confirmé',
      'payment_not_confirmed_message':
          'Nous n\'avons pas encore pu confirmer votre paiement. '
          'Si vous avez saisi votre PIN, appuyez sur « Vérifier à nouveau ». '
          'Aucun montant n\'est perdu — les dépôts sont régularisés '
          'automatiquement.',
      'check_again': 'Vérifier à nouveau',
      'open_my_wallet': 'Ouvrir mon portefeuille',
      'points_gate_topup_hint':
          'Cette demande reste visible pour les autres chauffeurs pendant '
          'le rechargement. Elle sera acceptée automatiquement si elle est '
          'encore disponible.',
      'amount_below_needed': 'Le montant doit être d\'au moins {amount}',
      'verify_request_failed_title': 'Vérification impossible',
      'verify_request_failed_message':
          'Impossible de vérifier la demande. '
          'Vérifiez votre connexion et réessayez.',
      'balance_not_updated_hint':
          'Solde pas encore mis à jour. Si le paiement est effectué, '
          'patientez quelques secondes puis vérifiez à nouveau.',
      'payment_window_left': 'Temps restant : {time}',
      // Home
      'good_morning': 'Bonjour',
      'good_afternoon': 'Bon après-midi',
      'good_evening': 'Bonsoir',
      'gps_disabled_availability':
          'GPS désactivé — activez-le pour devenir disponible',
      'youre_busy': 'Vous êtes occupé',
      'complete_delivery_first': 'Vous avez actuellement une demande en cours',
      'total_trips': 'COURSES TOTALES',
      'avg_rating': 'NOTE MOYENNE',
      'recent_activity': 'Activité récente',
      'view_all': 'Tout voir',
      'gps_required': 'GPS requis',
      'gps_required_message':
          'Cette application a besoin du GPS pour fonctionner correctement. '
          'Veuillez activer les services de localisation pour continuer '
          'à recevoir des demandes de course.',
      'gps_is_disabled': 'GPS désactivé',
      'no_active_delivery': 'Aucune livraison active trouvée',
      'could_not_open_delivery': "Impossible d'ouvrir la livraison active",
      'cannot_go_online':
          'Impossible de vous rendre visible. Vérifiez le GPS et réessayez.',
      'no_recent_deliveries': 'Aucune livraison récente',
      // Post-login
      'setting_up_account': 'Configuration de votre compte',
      'preparing_account': 'Préparation de votre compte...',
      'register_device': "Enregistrer l'appareil",
      'register_device_desc': 'Connexion de votre appareil au serveur',
      'verify_kyc': 'Vérifier le statut KYC',
      'verify_kyc_desc': 'Vérification de vos documents',
      'connect_notifications': 'Connecter les notifications',
      'connect_notifications_desc': 'Activation des alertes en temps réel',
      'notification_connecting': 'Connexion au service de notification...',
      'all_set': 'Tout est prêt ! Redirection...',
      'connection_issues': 'Problèmes de connexion',
      'connection_issues_message':
          "Certains services n'ont pas pu être joints après {max} tentatives. "
          "L'application continuera, mais certaines fonctionnalités pourraient "
          'ne pas fonctionner correctement. Veuillez vérifier votre connexion '
          'internet et réessayer plus tard.',
      'continue_to_app': "Continuer vers l'application",
      'attempt_of': 'Tentative {attempt} sur {max}',
      'completed': 'Terminé',
      'failed_after_attempts': 'Échec après {max} tentatives',
      'skipped': 'Ignoré',
      'network_warning':
          'Certains services sont inaccessibles. Nouvelle tentative...',
      'task_vehicle_check': 'Vérification du véhicule',
      'task_kyc_check': 'Vérification KYC',
      'task_wallet_check': 'Portefeuille de gains',
      'task_notifications': 'Connexion aux notifications',
      // Profile
      'account': 'Compte',
      'personal_information': 'Informations personnelles',
      'email_address': 'Adresse e-mail',
      'phone_number': 'Numéro de téléphone',
      'not_set': 'Non défini',
      'kyc_verification': 'Vérification KYC',
      'kyc_not_submitted': 'Non soumis — téléversement requis',
      'kyc_under_review': "En cours d'examen",
      'kyc_verified': 'Vérifié',
      'kyc_done': 'Terminé',
      'kyc_action': 'Action',
      'kyc_pending': 'En attente',
      'member_since': 'Membre depuis {year}',
      'active': 'Actif',
      'inactive': 'Inactif',
      'preferences': 'Préférences',
      'language': 'Langue',
      'support': 'Assistance',
      'help_center': "Centre d'aide",
      'contact_support': 'Contacter le support',
      'terms_of_service': "Conditions d'utilisation",
      'privacy_policy': 'Politique de confidentialité',
      'sign_out_confirm_title': 'Déconnexion',
      'sign_out_confirm_message':
          'Êtes-vous sûr de vouloir vous déconnecter de votre compte ?',
      'edit_profile': 'Modifier le profil',
      'edit_profile_subtitle': 'Mettre à jour vos informations personnelles',
      'first_name_label': 'Prénom : {name}',
      'last_name_label': 'Nom : {name}',
      'auth_required':
          'Authentification requise. Veuillez vous reconnecter.',
      'kyc_check_failed':
          'Impossible de vérifier le statut KYC. Veuillez réessayer.',
      'failed_availability':
          'Échec de la mise à jour de la disponibilité',
      'connection_error':
          'Impossible de mettre à jour la disponibilité. Vérifiez votre connexion.',
      'select_language': 'Choisir la langue',
      'language_changed': 'Langue changée en français',
      // KYC upload / status
      'upload_required_docs':
          'Téléversez les documents requis pour compléter votre profil',
      'required_documents': 'Documents requis ({count})',
      'tap_to_upload': 'Appuyez pour téléverser',
      'select_image_source': "Choisir la source de l'image",
      'camera': 'Caméra',
      'gallery': 'Galerie',
      'submit_documents': 'Soumettre les documents',
      'documents_submitted': 'Documents soumis avec succès !',
      'missing_auth_data':
          "Données d'authentification manquantes. Veuillez vous reconnecter.",
      'failed_to_load_requirements': 'Impossible de charger les exigences',
      'documents_upload_failed': 'Impossible de téléverser les documents',
      'kyc_incomplete': 'KYC incomplet',
      'my_kyc_documents': 'Mes documents KYC',
      'no_kyc_profile_found': 'Aucun profil KYC trouvé pour ce chauffeur',
      'no_kyc_profile': 'Aucun profil KYC trouvé',
      'failed_to_load_kyc': 'Impossible de charger les données KYC',
      'unable_to_load_preview': "Impossible de charger l'aperçu",
      'no_documents_found': 'Aucun document trouvé',
      'kyc_status_label': 'Statut KYC',
      'submitted_documents': 'Documents soumis ({count})',
      'unknown_file': 'Fichier inconnu',
      'preview_document': 'Aperçu du document',
      'status_approved': 'APPROUVÉ',
      'status_rejected': 'REJETÉ',
      'status_pending_review': 'EN VÉRIFICATION',
      'status_pending': 'EN ATTENTE',
      'status_not_submitted': 'NON SOUMIS',
      'no_vehicle_title': 'Aucun véhicule assigné',
      'no_vehicle_message':
          'Votre administrateur ne vous a pas encore assigné de véhicule. '
          "Vous ne pouvez pas être visible tant qu'aucun véhicule ne vous est assigné. "
          "Nous vérifions automatiquement et continuerons dès qu'un véhicule sera assigné.",
      'no_vehicle_hint':
          'Aucun véhicule assigné — vous ne pouvez pas être visible',
      'no_vehicle_checking': "Vérification de l'assignation…",
      'no_vehicle_last_checked': 'Dernière vérification : {time}',
      'no_vehicle_auto_check':
          'Vérification automatique toutes les {seconds}s',
      'check_now': 'Vérifier maintenant',
      'vehicle_assigned_success': 'Véhicule assigné ! Mise en ligne…',
      'please_upload': 'Veuillez téléverser : {docs}',
      // Vehicle screen / widgets
      'my_vehicle': 'Mon véhicule',
      'assigned_vehicle_details': 'Les détails de votre véhicule assigné',
      'vehicle_identity': 'Identité',
      'vehicle_specifications': 'Caractéristiques',
      'vehicle_documents': 'Documents',
      'vehicle_photos': 'Photos',
      'offline_cached_data':
          'Mode hors ligne — affichage des données en cache',
      'could_not_verify_assignment':
          "Impossible de vérifier l'assignation du véhicule",
      'failed_to_load_vehicle': 'Impossible de charger le véhicule',
      'failed_to_load_assignments': 'Impossible de charger les assignations',
      'vehicle_fallback': 'Véhicule',
      'no_image': 'Aucune image',
      'could_not_load_image': "Impossible de charger l'image",
      'unknown_status': 'INCONNU',
      'chassis_number': 'Numéro de châssis',
      'registration_label': 'Immatriculation',
      'copied_label': 'Copié : {label}',
      'spec_color': 'Couleur',
      'spec_fuel': 'Carburant',
      'spec_transmission': 'Transmission',
      'spec_generation': 'Génération',
      'spec_capacity': 'Capacité',
      'spec_description': 'Description',
      'status_label': 'Statut',
      'created_label': 'Créé le',
      'last_updated_label': 'Dernière mise à jour',
      'view_document': 'Voir',
      'unavailable_document': 'Indisponible',
      'document_fallback': 'Document',
      'preview_not_available': 'Aperçu non disponible',
      'copy_url': "Copier l'URL",
      'url_copied': 'URL copiée',
      'vehicle_empty_message':
          'Votre administrateur ne vous a pas encore assigné de véhicule.',
      // Request alert / multi-request
      'new_request': 'NOUVELLE DEMANDE',
      'new_requests': '{count} NOUVELLES DEMANDES',
      'new_ride_request': 'Nouvelle demande de course',
      'choose_request_to_accept': 'Choisissez une demande à accepter',
      'client_needs_ride': 'Un client a besoin d\'une course dans votre zone',
      'compare_before_accepting':
          "Comparez le prix, la distance et l'ETA avant d'accepter",
      'client': 'Client',
      'phone': 'Téléphone',
      'price': 'Prix',
      'pickup': 'Prise en charge',
      'delivery': 'Livraison',
      'loading_address': "Chargement de l'adresse...",
      'loading_pickup': 'Chargement du point de départ...',
      'loading_dropoff': 'Chargement de la destination...',
      'nearby_location': 'Emplacement à proximité',
      'unknown_location': 'Emplacement inconnu',
      'accepting': 'Acceptation...',
      'accept_request': 'Accepter la demande',
      'cancel_request': 'Refuser la demande',
      'request_already_taken':
          'Cette demande a déjà été prise par un autre chauffeur.',
      'client_cancelled_request': 'Le client a annulé cette demande',
      'client_cancelled_named': 'Client a annulé : {name}',
      'order_cancelled_by_client': 'Commande annulée par le client',
      'order_cancelled_by_client_message':
          "Le client a annulé cette commande alors qu'elle vous était "
          "assignée. Vous allez être redirigé vers l'écran d'accueil.",
      'back_to_home': "Retour à l'accueil",
      'status_cancelled_by_client': 'Annulée par le client',
      'decline_request': 'Refuser la demande',
      'select_cancellation_reason':
          'Sélectionnez une raison pour annuler cette demande',
      'no_cancellation_reasons': "Aucune raison d'annulation disponible",
      'try_again_or_contact_support':
          'Veuillez réessayer ou contacter le support',
      'additional_comment_optional':
          'Commentaire supplémentaire (facultatif)',
      'add_more_details_cancellation':
          "Ajoutez plus de détails sur l'annulation",
      'confirm_cancellation': "Confirmer l'annulation",
      'back': 'Retour',
      'failed_to_cancel': "Échec de l'annulation",
      'seconds_ago': 'il y a {n}s',
      'minutes_ago': 'il y a {n}min',
      'hours_ago': 'il y a {n}h',
      // Route map
      'route_map': "Carte de l'itinéraire",
      'distance_to_pickup': "Distance jusqu'au point de retrait",
      'pickup_to_dropoff': 'Du retrait à la livraison',
      'you_label': 'Vous',
      // Active delivery
      'delivery_number': 'Livraison n°{id}',
      'delivery_details': 'Détails de la livraison',
      'call_client': 'Appeler le client',
      'earnings_label': 'Gains',
      'eta_label': 'ETA',
      'distance_label': 'Distance',
      'confirm_package_pickup': 'Confirmer la récupération du colis',
      'complete_delivery': 'Terminer la livraison',
      'delivery_cancelled_label': 'Livraison annulée',
      'report_issue': 'Signaler un problème',
      'report_issue_delivery':
          'Signaler un problème avec cette livraison',
      'delivery_info': 'Infos sur la livraison',
      'cancel_delivery_title': 'Annuler la livraison',
      'select_cancel_reason_delivery':
          'Sélectionnez une raison pour annuler cette livraison',
      'no_cancellation_reasons_support':
          "Aucune raison d'annulation disponible. Veuillez contacter le support.",
      'could_not_load_cancel_reasons':
          "Impossible de charger les raisons d'annulation.",
      'status_accepted': 'Acceptée',
      'status_heading_to_pickup': 'En route vers le retrait',
      'status_at_pickup': 'Au point de retrait',
      'status_picked_up': 'Colis récupéré',
      'status_heading_to_dropoff': 'En route vers la livraison',
      'status_at_dropoff': 'Au point de livraison',
      'status_delivered': 'Livrée',
      'step_accepted': 'Acceptée',
      'step_to_pickup': 'Vers retrait',
      'step_picked_up': 'Récupéré',
      'step_to_dropoff': 'Vers livraison',
      'step_delivered': 'Livré',
      'arrived_at_pickup_snack': 'Vous êtes arrivé au point de retrait',
      'arrived_at_dropoff_snack': 'Vous êtes arrivé au point de livraison',
      'delivery_completed_snack': 'Livraison terminée',
      'could_not_confirm_pickup':
          'Impossible de confirmer la récupération.',
      'could_not_mark_delivered':
          'Impossible de marquer le colis comme livré.',
      'delivery_cancelled_snack':
          'Livraison annulée — le client a été notifié',
      'no_client_phone':
          'Aucun numéro de téléphone client pour cette livraison.',
      'could_not_open_dialer':
          "Impossible d'ouvrir le composeur téléphonique.",
      'destination_not_available': 'Destination non disponible',
      'delivery_was_cancelled': 'Cette livraison a été annulée.',
      'navigation_unavailable':
          "La navigation n'est plus disponible pour cette livraison.",
      'arrival_hint_head_pickup':
          "Dirigez-vous vers le point de retrait — l'arrivée est détectée automatiquement",
      'arrival_hint_at_pickup_confirm':
          'Vous êtes au point de retrait — confirmez dès que vous avez le colis',
      'arrival_hint_closer_pickup':
          'Rapprochez-vous du point de retrait • à {dist}',
      'arrival_hint_got_package':
          'Vous avez le colis ? Appuyez sur « Confirmer la récupération du colis »',
      'arrival_hint_head_dropoff':
          "Dirigez-vous vers le point de livraison — l'arrivée est détectée automatiquement",
      'arrival_hint_at_dropoff_hand':
          'Vous êtes au point de livraison — remettez le colis',
      'arrival_hint_closer_dropoff':
          'Rapprochez-vous du point de livraison • à {dist}',
      'arrival_hint_hand_over':
          'Remettez le colis, puis appuyez sur « Terminer la livraison »',
      'driver_default_name': 'Votre chauffeur Transitoo',
      'soon_word': 'bientôt',
      // Client notifications
      'notif_pickup_title': 'Votre colis a été récupéré',
      'notif_pickup_message':
          'Votre chauffeur a récupéré votre colis et est en route.',
      'notif_delivered_title': 'Votre colis a été livré',
      'notif_delivered_message': "Merci d'avoir choisi Transitoo.",
      'notif_arrived_title':
          'Votre chauffeur est arrivé au point de livraison',
      'notif_arrived_message': 'Veuillez réceptionner votre colis.',
      'notif_cancelled_title': 'Votre livraison a été annulée',
      'notif_cancelled_message':
          'Votre livraison a été annulée par le chauffeur. Raison : {reason}',
      // Background location notification
      'location_sharing_content': 'Partage de votre position...',
      'location_sharing_active': 'Partage de position actif',
      'location_channel_name': 'Transitoo Position',
      'location_channel_desc':
          'Indique quand Transitoo partage votre position',
      // Service / backend extras
      'failed_to_register_device': "Impossible d'enregistrer l'appareil",
      'failed_to_update_status': 'Impossible de mettre à jour le statut',
      'failed_to_fetch_orders': 'Impossible de récupérer les commandes',
      'failed_to_accept_request': "Impossible d'accepter la demande",
      'failed_to_fetch_order_details':
          'Impossible de récupérer les détails de la commande',
      'failed_to_fetch_cancel_reasons':
          "Impossible de récupérer les raisons d'annulation",
      'failed_to_cancel_order': "Impossible d'annuler la commande",
            // Mise à jour de l'application
      'update_title': 'Mise à jour disponible',
      'update_mandatory_title': 'Mise à jour obligatoire',
      'update_subtitle':
          'Une nouvelle version de {appName} est prête à être installée.',
      'update_mandatory_subtitle':
          'Cette version n\'est plus prise en charge. Installez la dernière version pour continuer à utiliser Transitoo.',
      'update_whats_new': 'Nouveautés',
      'update_current': 'Actuelle',
      'update_latest': 'Nouvelle',
      'update_later': 'Plus tard',
      'update_download': 'Télécharger la mise à jour',
      'update_install': 'Installer la mise à jour',
      'update_preparing': 'Ouverture de l\'installateur…',
      'update_allow_button': 'Ouvrir les paramètres',
      'update_allow_hint':
          'Android a besoin de votre autorisation pour installer les mises à jour Transitoo. Activez « Autoriser depuis cette source », puis revenez dans l\'application — l\'installation continue automatiquement.',
      'update_failed':
          'Échec du téléchargement. Vérifiez votre connexion et réessayez.',
      'update_pause': 'Pause',
      'update_resume': 'Reprendre le téléchargement',
      'update_offline':
          'Pas de connexion Internet. Le téléchargement reprendra automatiquement dès le retour du réseau.',
      'update_incomplete': 'Le téléchargement était incomplet. Veuillez réessayer.',
      'update_server_error':
          'Le serveur de mise à jour a renvoyé une erreur ({code}). Veuillez réessayer.',
      'update_eta_left': '{time} restantes',
      'update_saved_progress': '{done} sur {total} déjà téléchargés',
      'update_install_failed':
          'Impossible d\'ouvrir l\'installateur. Veuillez réessayer.',
      'update_notif_downloading_title':
          'Téléchargement de la mise à jour Transitoo',
      'update_notif_ready_title': 'Mise à jour prête à installer',
      'update_notif_ready_body':
          'Touchez pour ouvrir Transitoo Chauffeur et installer la version {version}.',
      'update_notif_failed_title': 'Téléchargement de la mise à jour en pause',
      'update_notif_failed_body': 'Touchez pour reprendre le téléchargement.',
      'update_check': 'Rechercher des mises à jour',
      'update_up_to_date': 'Vous avez la dernière version',
            // Compte / appareil bloqué
      'blocked_title': 'Compte suspendu',
      'blocked_message':
          'Votre compte a été suspendu par Transitoo. Vous ne pouvez plus accepter ni gérer de livraisons depuis ce compte ou cet appareil.',
      'blocked_reason': 'Motif',
      'blocked_no_reason': 'Contactez le support pour plus d\'informations.',
      'blocked_check_again': 'Vérifier à nouveau',
      'blocked_offline':
          'Impossible de joindre le serveur. Vérifiez votre connexion.',
      'blocked_support': 'Contacter le support',
      'blocked_sign_out': 'Se déconnecter',
    },
  };
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => ['en', 'fr'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) async {
    return AppLocalizations(locale);
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}