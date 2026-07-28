// lib/core/services/language_service.dart
// Detects the phone language on first launch, persists the choice,
// and exposes a ValueNotifier so the app can rebuild on language change.

import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LanguageService {
  LanguageService._();
  static final LanguageService instance = LanguageService._();

  static const String _prefKey = 'app_language';
  static const List<String> supportedLanguages = ['en', 'fr'];

  /// Reactive locale — the root widget listens to this.
  final ValueNotifier<Locale> localeNotifier =
      ValueNotifier(const Locale('en'));

  Locale get currentLocale => localeNotifier.value;
  String get currentLanguageCode => localeNotifier.value.languageCode;

  /// Human-readable name shown in the profile switcher.
  String get currentLanguageName =>
      currentLanguageCode == 'fr' ? 'Français' : 'English';

  // ─────────────────────────────────────────────────────
  // INITIALIZE — call once in main() before runApp()
  // ─────────────────────────────────────────────────────

  Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKey);

      if (saved != null && supportedLanguages.contains(saved)) {
        // 1. User previously chose a language — restore it
        localeNotifier.value = Locale(saved);
        print('[LanguageService] Restored saved language: $saved');
      } else {
        // 2. First launch — detect from the device
        final deviceLocale = PlatformDispatcher.instance.locale;
        final detected = _mapToSupported(deviceLocale.languageCode);
        localeNotifier.value = Locale(detected);
        await prefs.setString(_prefKey, detected);
        print(
          '[LanguageService] Auto-detected: $detected '
          '(device locale: ${deviceLocale.toLanguageTag()})',
        );
      }
    } catch (e) {
      print('[LanguageService] Init error, defaulting to English: $e');
      localeNotifier.value = const Locale('en');
    }
  }

  // ─────────────────────────────────────────────────────
  // SWITCH LANGUAGE — called from profile screen
  // ─────────────────────────────────────────────────────

  Future<void> setLanguage(String languageCode) async {
    if (!supportedLanguages.contains(languageCode)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, languageCode);
      localeNotifier.value = Locale(languageCode);
      print('[LanguageService] Language changed to: $languageCode');
    } catch (e) {
      print('[LanguageService] setLanguage error: $e');
    }
  }

  // ─────────────────────────────────────────────────────
  // HELPERS
  // ─────────────────────────────────────────────────────

  String _mapToSupported(String code) =>
      supportedLanguages.contains(code) ? code : 'en';

  /// Display name for any language code (used in switcher list tiles).
  static String displayName(String code) {
    switch (code) {
      case 'fr':
        return 'Français';
      case 'en':
      default:
        return 'English';
    }
  }

  /// Subtitle / native greeting shown under each option.
  static String nativeGreeting(String code) {
    switch (code) {
      case 'fr':
        return 'Bonjour';
      case 'en':
      default:
        return 'Hello';
    }
  }
}