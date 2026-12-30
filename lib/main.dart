// lib/main.dart
import 'package:driver_app/core/l10n/app_localizations.dart';
import 'package:driver_app/core/services/access_control_service.dart';
import 'package:driver_app/core/services/app_update_service.dart';
import 'package:driver_app/core/services/background_location_service.dart';
import 'package:driver_app/core/services/language_service.dart';
import 'package:driver_app/core/services/navigation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:geolocator/geolocator.dart';
import 'core/theme/app_colors.dart';
import 'screens/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  print('[main] Transitoo Driver App starting...');

  await _ensureLocationPermission();

  // Detect or restore the user's language preference
  await LanguageService.instance.initialize();
  print(
    '[main] Language initialized: ${LanguageService.instance.currentLanguageCode}',
  );

  // Pre-configure the background service plugin (does NOT start it)
  await BackgroundLocationService.instance.configure();

  // Self-update engine: loads package info, cleans stale APKs, and
  // registers the lifecycle observer (resume → re-check + prompt).
  await AppUpdateService.instance.init();

  // Access control: throttled block re-check on every app resume.
  AccessControlService.instance.start();

  runApp(const TransitooDriverApp());
}

Future<void> _ensureLocationPermission() async {
  try {
    var permission = await Geolocator.checkPermission();
    print('[main] Initial location permission: $permission');
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      print('[main] After request: $permission');
    }
    if (permission == LocationPermission.deniedForever) {
      print('[main] Permission permanently denied — open app settings');
      await Geolocator.openAppSettings();
    }
  } catch (e) {
    print('[main] Location permission error: $e');
  }
}

// ───────────────────────────────────────────────────────
// Now a StatefulWidget so it can listen to locale changes
// ───────────────────────────────────────────────────────
class TransitooDriverApp extends StatefulWidget {
  const TransitooDriverApp({super.key});

  @override
  State<TransitooDriverApp> createState() => _TransitooDriverAppState();
}

class _TransitooDriverAppState extends State<TransitooDriverApp> {
  @override
  void initState() {
    super.initState();
    LanguageService.instance.localeNotifier.addListener(_onLocaleChanged);
  }

  void _onLocaleChanged() {
    // Rebuild the entire MaterialApp with the new locale
    setState(() {});
  }

  @override
  void dispose() {
    LanguageService.instance.localeNotifier.removeListener(_onLocaleChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = LanguageService.instance.currentLocale;
    print('[TransitooDriverApp] Building with locale: ${locale.languageCode}');
    return MaterialApp(
      title: 'Transitoo Driver',
      debugShowCheckedModeBanner: false,
      navigatorKey: NavigationService.navigatorKey,

      // ── Localization ──
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('en'),
        Locale('fr'),
      ],

      // ── Theme ──
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.deepNavy,
          primary: AppColors.deepNavy,
          secondary: AppColors.fleetGreen,
          surface: AppColors.surface,
          onSurface: AppColors.onSurface,
          error: AppColors.error,
        ),
        fontFamily: 'Inter',
      ),
      home: const SplashScreen(),
    );
  }
}