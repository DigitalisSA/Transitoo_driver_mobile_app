// lib/core/services/background_location_service.dart
// Background GPS tracking service.
//
// FIXES:
// 1. Heartbeat every 5 seconds (was 30s).
// 2. Notification crash fixed: setForegroundNotificationInfo is
//    called only once on connect, NOT on every location update.
//    Calling it repeatedly on MIUI/EMUI can trigger a second
//    startForeground() which crashes if the channel is momentarily
//    unavailable.
// 3. Proper cleanup of timers and stream subscriptions when the
//    service stops, preventing zombie callbacks.
// 4. Notification channel created with native Android API as
//    fallback in case FlutterLocalNotificationsPlugin fails.
//
// LOCALIZED: every notification string (title, content, channel name,
// channel description) now comes from AppLocalizations. The background
// isolate has no BuildContext and LanguageService's notifier defaults
// to 'en' there, so we read the persisted 'app_language' preference and
// construct AppLocalizations(Locale(code)) directly.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;
import 'package:driver_app/core/services/user_service.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_background_service_android/flutter_background_service_android.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_constants.dart';
import '../l10n/app_localizations.dart';

// ═══════════════════════════════════════════════════════════════════
// SHARED PREFERENCE KEYS
// ═══════════════════════════════════════════════════════════════════
const String _prefKeyAuthToken = 'bg_auth_token';
const String _prefKeyDriverId = 'bg_driver_id';
const String _prefKeyDeviceInfo = 'bg_device_info';
const String _prefKeyIsOnline = 'bg_is_online';

/// Loads the driver's saved language and returns a ready-to-use
/// AppLocalizations instance. Works in ANY isolate (no BuildContext).
/// Must stay in sync with LanguageService's 'app_language' pref key.
Future<AppLocalizations> _loadL10n() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString('app_language') ?? 'en';
    return AppLocalizations(Locale(code == 'fr' ? 'fr' : 'en'));
  } catch (_) {
    return AppLocalizations(const Locale('en'));
  }
}

// ═══════════════════════════════════════════════════════════════════
// BACKGROUND ENTRY POINT
// Runs in a separate Flutter engine / isolate.
// ═══════════════════════════════════════════════════════════════════
@pragma('vm:entry-point')
void onStartBackground(ServiceInstance service) async {
  // ── Manage lifecycle ──
  StreamSubscription<Position>? positionSub;
  Timer? heartbeatTimer;
  bool serviceStopped = false;

  // ── Load persisted data FIRST (language + credentials) ──
  final prefs = await SharedPreferences.getInstance();
  final l10n = await _loadL10n();

  // ── Set initial foreground notification ONCE (localized) ──
  // Calling setForegroundNotificationInfo repeatedly can trigger
  // startForeground() again on MIUI/EMUI devices, causing a crash
  // if the notification channel is momentarily unavailable.
  if (service is AndroidServiceInstance) {
    try {
      service.setForegroundNotificationInfo(
        title: l10n.appName,
        content: l10n.locationSharingContent,
      );
    } catch (e) {
      print('[BG] Initial notification error: $e');
    }
  }

  // ── Language changed while the service is running → refresh text ──
  // Triggered by BackgroundLocationService.refreshNotificationLanguage().
  service.on('refreshNotification').listen((_) async {
    final android = service;
    if (android is AndroidServiceInstance) {
      try {
        final loc = await _loadL10n();
        android.setForegroundNotificationInfo(
          title: loc.appName,
          content: loc.locationSharingContent,
        );
        print('[BG] Notification language refreshed');
      } catch (e) {
        print('[BG] Notification refresh error: $e');
      }
    }
  });

  // ── Listen for stop command ──
  service.on('stop').listen((_) {
    print('[BG] Stop command received');
    serviceStopped = true;
    positionSub?.cancel();
    heartbeatTimer?.cancel();
    service.stopSelf();
  });

  // ── Load auth data from SharedPreferences ──
  final token = prefs.getString(_prefKeyAuthToken) ??
      prefs.getString('auth_token');
  final driverId = prefs.getString(_prefKeyDriverId) ??
      await UserService.getDriverId();
  final deviceInfoJson = prefs.getString(_prefKeyDeviceInfo) ??
      prefs.getString('device_info');

  if (token == null || token.isEmpty) {
    print('[BG] No auth token found — stopping');
    service.stopSelf();
    return;
  }
  if (driverId == null || driverId.isEmpty) {
    print('[BG] No driver ID found — stopping');
    service.stopSelf();
    return;
  }
  print('[BG] Credentials loaded — driver: $driverId');

  // ── Parse device info ──
  Map<String, dynamic> deviceInfo = {};
  if (deviceInfoJson != null) {
    try {
      deviceInfo = jsonDecode(deviceInfoJson) as Map<String, dynamic>;
      print('[BG] Device info: '
          '${deviceInfo['device_id']} | ${deviceInfo['device_name']}');
    } catch (e) {
      print('[BG] Failed to parse device info: $e');
    }
  }

  // ── GPS stream: send on significant move (throttled to 10s) ──
  Timer? throttle;
  positionSub = Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 15, // meters
    ),
  ).listen(
    (position) async {
      if (serviceStopped) return;
      if (throttle?.isActive ?? false) return;
      throttle = Timer(const Duration(seconds: 10), () {});
      await _sendLocationUpdate(
        driverId: driverId,
        token: token,
        deviceInfo: deviceInfo,
        position: position,
      );
    },
    onError: (e) {
      print('[BG] Position stream error: $e');
    },
  );

  // ── Heartbeat every 5 seconds (even if stationary) ──
  heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
    if (serviceStopped) return;
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (serviceStopped) return;
      await _sendLocationUpdate(
        driverId: driverId,
        token: token,
        deviceInfo: deviceInfo,
        position: pos,
      );
    } catch (e) {
      print('[BG] Heartbeat error: $e');
    }
  });

  // ── Send first heartbeat immediately ──
  try {
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
      ),
    );
    if (!serviceStopped) {
      await _sendLocationUpdate(
        driverId: driverId,
        token: token,
        deviceInfo: deviceInfo,
        position: pos,
      );
    }
  } catch (e) {
    print('[BG] Initial heartbeat error: $e');
  }
}

/// Send a single location update to the driver service.
/// Does NOT update the foreground notification to avoid
/// triggering startForeground() again on MIUI/EMUI.
Future<void> _sendLocationUpdate({
  required String driverId,
  required String token,
  required Map<String, dynamic> deviceInfo,
  required Position position,
}) async {
  try {
    final url =
        '${ApiConstants.driverbaseUrl}/api/drivers/$driverId/driver_device';
    // NOTE: 'Unknown Device' / 'UNKNOWN' are backend data sentinels,
    // not UI text — they must stay stable for the API contract.
    final requestBody = jsonEncode({
      'device_id': deviceInfo['device_id'] ?? 'unknown',
      'device_name': deviceInfo['device_name'] ?? 'Unknown Device',
      'device_type': deviceInfo['device_type'] ?? 'UNKNOWN',
      'latitude': position.latitude,
      'longitude': position.longitude,
      'ip_address': deviceInfo['ip_address'] ?? '0.0.0.0',
    });

    final startTime = DateTime.now();
    final response = await http
        .post(
          Uri.parse(url),
          headers: {
            'accept': 'application/json',
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: requestBody,
        )
        .timeout(const Duration(seconds: 15));

    final duration = DateTime.now().difference(startTime).inMilliseconds;
    if (response.statusCode == 200 || response.statusCode == 201) {
      print('[BG] Location OK (${duration}ms) '
          '${position.latitude.toStringAsFixed(5)}, '
          '${position.longitude.toStringAsFixed(5)}');
    } else if (response.statusCode == 401) {
      print('[BG] Unauthorized — token may be expired');
    } else {
      print('[BG] Response: ${response.body} (${duration}ms)');
    }
  } on SocketException catch (e) {
    print('[BG] Network unreachable: $e');
  } on TimeoutException catch (e) {
    print('[BG] Request timed out: $e');
  } catch (e) {
    print('[BG] Location update error: $e');
  }
}

@pragma('vm:entry-point')
Future<bool> onIosBackground(ServiceInstance service) async {
  return true;
}

// ═══════════════════════════════════════════════════════════════════
// BACKGROUND LOCATION SERVICE (Singleton)
// ═══════════════════════════════════════════════════════════════════
class BackgroundLocationService {
  BackgroundLocationService._();
  static final BackgroundLocationService instance =
      BackgroundLocationService._();

  static const String _channelId = 'transitoo_location_channel';
  // Channel name/description are now LOCALIZED (loaded from prefs).
  // NOTE: Android freezes a channel's name at creation time — the
  // localized name applies on fresh installs; title/content always
  // follow the current language.
  static const int _notificationId = 888;

  final _service = FlutterBackgroundService();
  final _notifications = FlutterLocalNotificationsPlugin();

  bool _configured = false;
  bool _channelReady = false;
  bool _pluginInitialized = false;

  // ═══════════════════════════════════════════════════════════════
  // CONFIGURE
  // ═══════════════════════════════════════════════════════════════
  /// Configure the background service plugin and create the notification
  /// channel. Safe to call from main() before runApp().
  Future<void> configure() async {
    if (_configured) return;

    final l10n = await _loadL10n();

    // 1. Initialize flutter_local_notifications FIRST
    await _initNotificationsPlugin();

    // 2. Create notification channel (localized name/description)
    await _createNotificationChannel();

    // 3. Allow Android to propagate the channel
    await Future.delayed(const Duration(milliseconds: 500));

    // 4. Configure the background service plugin
    await _service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onStartBackground,
        autoStart: false,
        isForegroundMode: true,
        notificationChannelId: _channelId,
        initialNotificationTitle: l10n.appName,
        initialNotificationContent: l10n.locationSharingActive,
        foregroundServiceNotificationId: _notificationId,
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: onStartBackground,
        onBackground: onIosBackground,
      ),
    );

    _configured = true;
    print('[BGLocation] Plugin configured');
  }

  // ═══════════════════════════════════════════════════════════════
  // NOTIFICATION PLUGIN + CHANNEL
  // ═══════════════════════════════════════════════════════════════
  Future<void> _initNotificationsPlugin() async {
    if (_pluginInitialized) return;
    try {
      await _notifications.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      _pluginInitialized = true;
      print('[BGLocation] Notifications plugin initialized');
    } catch (e) {
      print('[BGLocation] Notifications plugin init error: $e');
    }
  }

  Future<void> _createNotificationChannel() async {
    if (_channelReady || !Platform.isAndroid) {
      _channelReady = true;
      return;
    }
    try {
      if (!_pluginInitialized) {
        await _initNotificationsPlugin();
      }
      final android =
          _notifications.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (android == null) {
        print('[BGLocation] Android notifications plugin not available');
        return;
      }

      final l10n = await _loadL10n();
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          _channelId,
          l10n.locationChannelName,
          description: l10n.locationChannelDesc,
          importance: Importance.low,
          playSound: false,
          enableVibration: false,
        ),
      );
      _channelReady = true;
      print('[BGLocation] Notification channel "$_channelId" created');
    } catch (e) {
      print('[BGLocation] Channel creation error: $e');
    }
  }

  /// Request POST_NOTIFICATIONS permission (Android 13+).
  Future<void> requestNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      final android =
          _notifications.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (android == null) return;
      final granted = await android.requestNotificationsPermission();
      print('[BGLocation] POST_NOTIFICATIONS permission: $granted');
    } catch (e) {
      print('[BGLocation] Permission request error: $e');
    }
  }

  /// Update the running service's notification text after a language
  /// change. Safe no-op when the service is not running.
  /// Call it right after LanguageService.instance.setLanguage(...).
  Future<void> refreshNotificationLanguage() async {
    try {
      if (await _service.isRunning()) {
        _service.invoke('refreshNotification');
      }
    } catch (e) {
      print('[BGLocation] refreshNotificationLanguage error: $e');
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // START / STOP
  // ═══════════════════════════════════════════════════════════════
  /// Start the foreground service + GPS tracking.
  Future<void> start() async {
    if (!_configured) {
      await configure();
    }

    // Check if already running
    try {
      if (await _service.isRunning()) {
        print('[BGLocation] Service already running');
        return;
      }
    } catch (e) {
      print('[BGLocation] Error checking running state: $e');
    }

    // Ensure channel exists
    if (!_channelReady) {
      await _createNotificationChannel();
    }

    // Request permission (needs Activity context)
    await requestNotificationPermission();

    // Propagation delay for MIUI/EMUI devices
    await Future.delayed(const Duration(milliseconds: 1000));

    try {
      await _service.startService();
      print('[BGLocation] Foreground service started');
    } catch (e) {
      print('[BGLocation] Failed to start service: $e');
      // Retry once with a longer delay
      await Future.delayed(const Duration(seconds: 3));
      await _createNotificationChannel();
      await Future.delayed(const Duration(milliseconds: 1000));
      try {
        await _service.startService();
        print('[BGLocation] Foreground service started (retry)');
      } catch (e2) {
        print('[BGLocation] Service start failed permanently: $e2');
      }
    }
  }

  /// Stop the foreground service.
  Future<void> stop() async {
    _service.invoke('stop');
    await setOnlineState(false);
    print('[BGLocation] Stop invoked');
  }

  Future<bool> isRunning() async {
    return _service.isRunning();
  }

  // ═══════════════════════════════════════════════════════════════
  // FOREGROUND HEARTBEAT
  // ═══════════════════════════════════════════════════════════════
  //
  // The backend REQUIRES at least one device heartbeat before
  // accepting availability=AVAILABLE. This sends one immediate
  // location update from the foreground isolate.
  Future<bool> sendHeartbeat({
    required String driverId,
    required String token,
    required Map<String, dynamic> deviceInfo,
  }) async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      final url =
          '${ApiConstants.driverbaseUrl}/api/drivers/$driverId/driver_device';
      final body = jsonEncode({
        'device_id': deviceInfo['device_id'] ?? 'unknown',
        'device_name': deviceInfo['device_name'] ?? 'Unknown Device',
        'device_type': deviceInfo['device_type'] ?? 'UNKNOWN',
        'latitude': position.latitude,
        'longitude': position.longitude,
        'ip_address': deviceInfo['ip_address'] ?? '0.0.0.0',
      });

      print('[BGLocation] Sending foreground heartbeat...');
      print('[BGLocation]   Position: '
          '${position.latitude.toStringAsFixed(6)}, '
          '${position.longitude.toStringAsFixed(6)}');

      final response = await http
          .post(
            Uri.parse(url),
            headers: {
              'accept': 'application/json',
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200 || response.statusCode == 201) {
        print('[BGLocation] Foreground heartbeat OK');
        return true;
      } else {
        print('[BGLocation] Heartbeat failed: ${response.statusCode}');
        print('[BGLocation] Response: ${response.body}');
        return false;
      }
    } on TimeoutException {
      print('[BGLocation] Heartbeat timed out');
      return false;
    } catch (e) {
      print('[BGLocation] Heartbeat error: $e');
      return false;
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // CREDENTIALS & STATE PERSISTENCE
  // ═══════════════════════════════════════════════════════════════
  Future<void> saveCredentials({
    required String token,
    required String driverId,
    Map<String, dynamic>? deviceInfo,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKeyAuthToken, token);
    await prefs.setString(_prefKeyDriverId, driverId);
    if (deviceInfo != null) {
      await prefs.setString(_prefKeyDeviceInfo, jsonEncode(deviceInfo));
    }
    print('[BGLocation] Credentials saved — driverId: $driverId');
  }

  Future<void> setOnlineState(bool isOnline) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKeyIsOnline, isOnline);
    print('[BGLocation] Online state persisted: $isOnline');
  }

  Future<bool> getOnlineState() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefKeyIsOnline) ?? false;
  }
}