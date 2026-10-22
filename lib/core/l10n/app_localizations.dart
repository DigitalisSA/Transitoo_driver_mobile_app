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

  String _t(String key) =>
      _strings[key] ?? _translations['en']![key] ?? key;

  // ═══════════════════════════════════════════════════════
  // BACKEND MESSAGE HANDLER
  //
  // Messages returned by the API are displayed AS-IS.
  // The backend may localise them via Accept-Language.
  // If the backend returns null we fall back to a local string.
  // ═══════════════════════════════════════════════════════

  /// Returns [message] when the backend provided one, otherwise a
  /// generic localised fallback.
  String backendMessage(String? message) => message ?? errorGeneric;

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

  // ═══════════════════════════════════════════════════════
  // USER-FRIENDLY ERROR MESSAGES
  // ═══════════════════════════════════════════════════════

  String get errorNoConnection => _t('error_no_connection');
  String get errorServerTimeout => _t('error_server_timeout');
  String get errorServerUnavailable => _t('error_server_unavailable');
  String get errorInvalidCredentials => _t('error_invalid_credentials');
  String get errorTooManyAttempts => _t('error_too_many_attempts');
  String get errorAccountLocked => _t('error_account_locked');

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
  // OTP
  // ═══════════════════════════════════════════════════════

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
  // KYC UPLOAD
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

  // ═══════════════════════════════════════════════════════
  // PARAMETERISED METHODS
  // ═══════════════════════════════════════════════════════

  String comingSoon(String feature) =>
      _t('coming_soon').replaceAll('{feature}', feature);

  String memberSince(int year) =>
      _t('member_since').replaceAll('{year}', '$year');

  String firstNameLabel(String name) =>
      _t('first_name_label').replaceAll('{name}', name);

  String lastNameLabel(String name) =>
      _t('last_name_label').replaceAll('{name}', name);

  String attemptOf(int attempt, int max) =>
      _t('attempt_of')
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

      // Splash
      'splash_tagline': 'The transport that moves forward',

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
      
      'gps_disabled_availability': 'GPS is disabled — enable it to become available',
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
      'network_warning':'Some services are unreachable. Retrying remaining tasks...',
      'view_active_delivery': 'View Active Delivery',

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

      // KYC Upload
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
      'please_upload': 'Please upload: {docs}',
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

      // User-friendly errors
      'error_no_connection':
          "Aucune connexion Internet. Veuillez vérifier votre réseau et réessayer.",
      'error_server_timeout':
          "Le serveur met trop de temps à répondre. Veuillez réessayer.",
      'error_server_unavailable':
          "Nos serveurs sont temporairement indisponibles. Veuillez réessayer plus tard.",
      'error_invalid_credentials':
          "L'adresse e-mail ou le mot de passe est incorrect. Veuillez réessayer.",
      'error_too_many_attempts':
          "Vous avez essayé trop de fois. Veuillez attendre un moment et réessayer.",
      'error_account_locked':
          "Votre compte a été verrouillé. Veuillez contacter le support.",

      // Splash
      'splash_tagline': 'Le transport qui avance',
      'youre_available': 'Vous êtes visible',
'youre_offline': 'Vous n\'êtes pas visible',
'ready_for_pickup': 'Les clients peuvent vous voir et vous envoyer des courses',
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
          "Cette application a besoin du GPS pour fonctionner correctement. "
          "Veuillez activer les services de localisation pour continuer "
          "à recevoir des demandes de course.",
      'gps_is_disabled': 'GPS désactivé',

      // Post-login
      'setting_up_account': 'Configuration de votre compte',
      'preparing_account': 'Préparation de votre compte...',
      'register_device': "Enregistrer l'appareil",
      'register_device_desc': "Connexion de votre appareil au serveur",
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
          "ne pas fonctionner correctement. Veuillez vérifier votre connexion "
          "internet et réessayer plus tard.",
      'continue_to_app': "Continuer vers l'application",
      'attempt_of': 'Tentative {attempt} sur {max}',
      'completed': 'Terminé',
      'failed_after_attempts': 'Échec après {max} tentatives',
      'skipped': 'Ignoré',
      'network_warning':
          'Certains services sont inaccessibles. Nouvelle tentative...',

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
      'auth_required': 'Authentification requise. Veuillez vous reconnecter.',
      'kyc_check_failed':
          'Impossible de vérifier le statut KYC. Veuillez réessayer.',
      'failed_availability': 'Échec de la mise à jour de la disponibilité',
      'connection_error':
          'Impossible de mettre à jour la disponibilité. Vérifiez votre connexion.',
      'select_language': 'Choisir la langue',
      'language_changed': 'Langue changée en français',

      // KYC Upload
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
      'failed_to_load_requirements':
          'Impossible de charger les exigences',
      'please_upload': 'Veuillez téléverser : {docs}',
    },
  };
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      ['en', 'fr'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) async {
    return AppLocalizations(locale);
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}