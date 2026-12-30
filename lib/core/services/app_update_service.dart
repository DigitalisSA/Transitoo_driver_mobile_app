// lib/core/services/app_update_service.dart
//
// SELF-UPDATE ENGINE — same mechanism as the client_app, rebuilt for the
// driver_app's architecture:
//   • Localization via AppLocalizations + LanguageService (no BuildContext
//     needed — same pattern as BackgroundLocationService).
//   • Navigation via NavigationService.navigatorKey.
//   • The driver app has no ConnectivityService / AppLifecycleService, so
//     this service owns BOTH internally:
//       – WidgetsBindingObserver → throttled re-check + prompt on resume,
//         foreground detection for result notifications.
//       – A 5 s DNS probe that runs ONLY while a download is active or
//         armed for auto-resume (no permanent background timer).
//
// Behaviour:
//   1. GET /api/app/version → manifest (APK on GitHub Releases).
//   2. Resumable download (HTTP Range on the .part file) — survives app
//      restarts, process death, pauses and network drops.
//   3. Live progress notification in the status bar (download-scoped
//      native foreground service — coexists with the location service).
//   4. Offline → clean pause + automatic resume when back online.
//      Stall → 25 s watchdog kills the dead socket, bounded retry backoff.
//      Bad size → corrupt file deleted, clear "incomplete" message.
//      Done but not installed → re-prompted on next check/resume.
//   5. Android package installer via MethodChannel (same applicationId +
//      keystore + higher versionCode = in-place update, data preserved).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_constants.dart';
import '../l10n/app_localizations.dart';
import 'language_service.dart';
import 'navigation_service.dart';
import '../../screens/app_update_screen.dart';

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  installing,
  error,
}

enum UpdateErrorKind { none, offline, network, server, incomplete }

class UpdateInfo {
  final int versionCode;
  final String versionName;
  final String apkUrl;
  final int? apkSize;
  final String releaseNotes;
  final int minSupportedVersionCode;
  final bool forceUpdate;

  const UpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    this.apkSize,
    required this.releaseNotes,
    required this.minSupportedVersionCode,
    required this.forceUpdate,
  });

  factory UpdateInfo.fromJson(Map<String, dynamic> j) => UpdateInfo(
        versionCode: (j['latestVersionCode'] as num?)?.toInt() ?? 0,
        versionName: j['latestVersionName']?.toString() ?? '',
        apkUrl: j['apkUrl']?.toString() ?? '',
        apkSize: (j['apkSize'] as num?)?.toInt(),
        releaseNotes: j['releaseNotes']?.toString() ?? '',
        minSupportedVersionCode:
            (j['minSupportedVersionCode'] as num?)?.toInt() ?? 1,
        forceUpdate: j['forceUpdate'] == true,
      );
}

class AppUpdateService extends ChangeNotifier with WidgetsBindingObserver {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const MethodChannel _native =
      MethodChannel('com.transitoo.driver/app_update');
  static const MethodChannel _download =
      MethodChannel('com.transitoo.driver/update_download');

  static const String _dismissedAtKey = 'dismissed_update_at';
  static const String _dismissedKey = 'dismissed_update_code';
  static const Duration _dismissCooldown = Duration(hours: 24);
  static const Duration _checkInterval = Duration(minutes: 5);

  // Persisted download meta (resume across process death).
  static const String _metaCodeKey = 'update_dl_code';
  static const String _metaReceivedKey = 'update_dl_received';
  static const String _metaTotalKey = 'update_dl_total';
  static const String _metaStateKey = 'update_dl_state';

  PackageInfo? _pkg;
  UpdateInfo? info;
  UpdateStatus status = UpdateStatus.idle;
  double progress = 0;
  int receivedBytes = 0;
  int totalBytes = 0;
  String? error;
  UpdateErrorKind errorKind = UpdateErrorKind.none;
  String? installError;

  double speedBps = 0;
  int? etaSeconds;

  String? _apkPath;
  int _partialBytes = 0;
  DateTime? _lastCheck;
  bool _sheetOpen = false;
  bool _forceShown = false;
  bool _initialized = false;
  bool _isForeground = true;

  // Attempt lifecycle.
  bool _cancelRequested = false;
  bool _autoResumeArmed = false;
  int _retryAttempt = 0;
  Timer? _retryTimer;
  Timer? _watchdog;
  HttpClient? _activeClient;

  // Internal connectivity monitor (driver app has no ConnectivityService).
  Timer? _netTimer;
  bool _online = true;

  // Throttles.
  int _lastUiNotify = 0;
  int _lastNativeNotify = 0;
  int _lastMetaWrite = 0;
  int _speedWindowBytes = 0;
  int _speedWindowStart = 0;

  int get currentCode => int.tryParse(_pkg?.buildNumber ?? '0') ?? 0;
  String get currentVersion => _pkg?.version ?? '';

  bool get isMandatory =>
      info != null &&
      (info!.forceUpdate || currentCode < info!.minSupportedVersionCode);

  bool get hasUpdate =>
      info != null &&
      info!.versionCode > currentCode &&
      info!.apkUrl.isNotEmpty;

  bool get isDownloading => status == UpdateStatus.downloading;

  // ── Localization without a BuildContext (BackgroundLocationService pattern) ──
  AppLocalizations get _l10n {
    final ctx = NavigationService.currentContext;
    if (ctx != null) {
      try {
        return AppLocalizations.of(ctx);
      } catch (_) {}
    }
    return AppLocalizations(LanguageService.instance.currentLocale);
  }

  static String formatBytes(num bytes) {
    if (bytes >= 1048576) return '${(bytes / 1048576).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${bytes.toInt()} B';
  }

  String? get etaText {
    final s = etaSeconds;
    if (s == null || s <= 0) return null;
    if (s < 60) return '$s s';
    return '${s ~/ 60} min';
  }

  // ═══════════════════════════════════════════════════════════
  // INIT + LIFECYCLE
  // ═══════════════════════════════════════════════════════════
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _pkg = await PackageInfo.fromPlatform();
    WidgetsBinding.instance.addObserver(this);

    // Clean stale artifacts from previous (already installed) versions.
    // .part files for NEWER versions are KEPT — they are the resume payload.
    try {
      final dir = await _updatesDir();
      if (await dir.exists()) {
        await for (final f in dir.list()) {
          if (f is! File) continue;
          final name = f.uri.pathSegments.last;
          final match =
              RegExp(r'transitoo-(\d+)\.apk(\.part)?$').firstMatch(name);
          if (match == null) continue;
          final code = int.tryParse(match.group(1) ?? '') ?? 0;
          if (code <= currentCode) await f.delete();
        }
      }
      final prefs = await SharedPreferences.getInstance();
      final metaCode = prefs.getInt(_metaCodeKey) ?? 0;
      if (metaCode <= currentCode) {
        await prefs.remove(_metaCodeKey);
        await prefs.remove(_metaReceivedKey);
        await prefs.remove(_metaTotalKey);
        await prefs.remove(_metaStateKey);
      }
    } catch (_) {}

    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      // Coming back → re-check (forced) and re-surface any active flow:
      // live download progress, ready-to-install, or a resumable failure.
      checkNow(force: true).then((info) {
        if (info != null) maybePrompt();
      });
    }
  }

  Future<Directory> _updatesDir() async {
    final base = await getTemporaryDirectory();
    final dir = Directory('${base.path}/updates');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<String> _apkFilePath(int code) async =>
      '${(await _updatesDir()).path}/transitoo-$code.apk';

  // ═══════════════════════════════════════════════════════════
  // INTERNAL CONNECTIVITY MONITOR — runs only while armed
  // ═══════════════════════════════════════════════════════════
  void _syncNetMonitor() {
    final want = status == UpdateStatus.downloading ||
        (status == UpdateStatus.error &&
            _autoResumeArmed &&
            (errorKind == UpdateErrorKind.offline ||
                errorKind == UpdateErrorKind.network));
    if (want && _netTimer == null) {
      _netTimer =
          Timer.periodic(const Duration(seconds: 5), (_) => _probeNetwork());
      _probeNetwork();
    } else if (!want) {
      _netTimer?.cancel();
      _netTimer = null;
    }
  }

  Future<void> _probeNetwork() async {
    bool ok;
    try {
      final r = await InternetAddress.lookup('google.com')
          .timeout(const Duration(seconds: 3));
      ok = r.isNotEmpty && r.first.rawAddress.isNotEmpty;
    } catch (_) {
      ok = false;
    }
    final was = _online;
    _online = ok;
    if (ok &&
        !was &&
        status == UpdateStatus.error &&
        _autoResumeArmed &&
        info != null &&
        (errorKind == UpdateErrorKind.offline ||
            errorKind == UpdateErrorKind.network)) {
      _retryTimer?.cancel();
      _retryAttempt = 0;
      _runDownloadAttempt();
    }
  }

  // ═══════════════════════════════════════════════════════════
  // CHECK (throttled; force bypasses)
  // ═══════════════════════════════════════════════════════════
  Future<UpdateInfo?> checkNow({bool force = false}) async {
    if (!Platform.isAndroid) return null;
    await init();

    if (status == UpdateStatus.downloading ||
        status == UpdateStatus.installing) {
      return hasUpdate ? info : null;
    }

    if (!force &&
        _lastCheck != null &&
        DateTime.now().difference(_lastCheck!) < _checkInterval) {
      return hasUpdate ? info : null;
    }
    _lastCheck = DateTime.now();
    status = UpdateStatus.checking;
    notifyListeners();

    try {
      final uri = Uri.parse(ApiConstants.appVersionEndpoint).replace(
        queryParameters: {'platform': 'android', 'current': '$currentCode'},
      );
      final res = await http
          .get(uri, headers: {'accept': 'application/json'})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        status = (info != null && hasUpdate)
            ? UpdateStatus.available
            : UpdateStatus.idle;
        notifyListeners();
        return hasUpdate ? info : null;
      }

      final decoded = jsonDecode(res.body);
      final data = decoded is Map ? decoded['data'] : null;
      if (data is! Map<String, dynamic>) {
        info = null;
        status = UpdateStatus.upToDate;
        notifyListeners();
        return null;
      }

      final parsed = UpdateInfo.fromJson(data);
      if (parsed.versionCode > currentCode && parsed.apkUrl.isNotEmpty) {
        info = parsed;
        await _reconcileFiles(parsed);
        notifyListeners();
        return parsed;
      }

      info = null;
      error = null;
      errorKind = UpdateErrorKind.none;
      receivedBytes = 0;
      totalBytes = 0;
      progress = 0;
      status = UpdateStatus.upToDate;
      notifyListeners();
      return null;
    } catch (e) {
      print('[AppUpdate] Check failed: $e');
      // Offline check must not wipe a known update / partial download.
      if (info != null && hasUpdate) {
        status = error != null
            ? UpdateStatus.error
            : (_apkPath != null
                ? UpdateStatus.readyToInstall
                : UpdateStatus.available);
        notifyListeners();
        return info;
      }
      status = UpdateStatus.idle;
      notifyListeners();
      return null;
    }
  }

  /// Aligns local files with the latest manifest:
  /// complete APK → readyToInstall · partial .part → resume state.
  Future<void> _reconcileFiles(UpdateInfo latest) async {
    try {
      final dir = await _updatesDir();
      await for (final f in dir.list()) {
        if (f is! File) continue;
        final name = f.uri.pathSegments.last;
        final match =
            RegExp(r'transitoo-(\d+)\.apk(\.part)?$').firstMatch(name);
        if (match == null) continue;
        final code = int.tryParse(match.group(1) ?? '') ?? 0;
        if (code != latest.versionCode) await f.delete();
      }

      final finalPath = await _apkFilePath(latest.versionCode);
      final finalFile = File(finalPath);
      if (await finalFile.exists()) {
        final expected = latest.apkSize ?? 0;
        final len = await finalFile.length();
        if (expected <= 0 || len == expected) {
          _apkPath = finalPath;
          _partialBytes = 0;
          receivedBytes = len;
          totalBytes = expected > 0 ? expected : len;
          progress = 1;
          error = null;
          errorKind = UpdateErrorKind.none;
          status = UpdateStatus.readyToInstall;
          return;
        }
        await finalFile.delete(); // corrupt complete file
      }

      _apkPath = null;
      final part = File('$finalPath.part');
      _partialBytes = await part.exists() ? await part.length() : 0;

      if (_partialBytes > 0) {
        final prefs = await SharedPreferences.getInstance();
        final metaCode = prefs.getInt(_metaCodeKey) ?? 0;
        final metaTotal = metaCode == latest.versionCode
            ? (prefs.getInt(_metaTotalKey) ?? 0)
            : 0;
        receivedBytes = _partialBytes;
        totalBytes = latest.apkSize ?? (metaTotal > 0 ? metaTotal : 0);
        progress = totalBytes > 0
            ? (_partialBytes / totalBytes).clamp(0.0, 1.0)
            : 0;
        status =
            error != null ? UpdateStatus.error : UpdateStatus.available;
      } else {
        receivedBytes = 0;
        totalBytes = latest.apkSize ?? 0;
        progress = 0;
        error = null;
        errorKind = UpdateErrorKind.none;
        status = UpdateStatus.available;
      }
    } catch (e) {
      print('[AppUpdate] Reconcile failed: $e');
      status = UpdateStatus.available;
    }
  }

  // ═══════════════════════════════════════════════════════════
  // PROMPT
  // ═══════════════════════════════════════════════════════════
  Future<void> maybePrompt({bool ignoreDismiss = false}) async {
    if (!hasUpdate) return;
    final nav = NavigationService.navigatorKey.currentState;
    if (nav == null) return;

    if (isMandatory) {
      if (_forceShown) return;
      _forceShown = true;
      nav.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const ForceUpdateScreen()),
        (route) => false,
      );
      return;
    }

    if (_sheetOpen) return;

    // An in-flight / resumable / ready / failed download always re-opens.
    final activeFlow = status == UpdateStatus.downloading ||
        status == UpdateStatus.readyToInstall ||
        status == UpdateStatus.error ||
        receivedBytes > 0;

    if (!ignoreDismiss && !activeFlow) {
      final prefs = await SharedPreferences.getInstance();
      final dismissedCode = prefs.getInt(_dismissedKey) ?? 0;
      final dismissedAt = prefs.getInt(_dismissedAtKey) ?? 0;
      final snoozed = dismissedCode == info!.versionCode &&
          DateTime.now().millisecondsSinceEpoch - dismissedAt <
              _dismissCooldown.inMilliseconds;
      if (snoozed) return;
    }

    final ctx = NavigationService.currentContext;
    if (ctx == null) return;
    _sheetOpen = true;
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const UpdateSheet(),
    ).whenComplete(() => _sheetOpen = false);
  }

  Future<void> dismiss() async {
    if (info == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_dismissedKey, info!.versionCode);
    await prefs.setInt(
        _dismissedAtKey, DateTime.now().millisecondsSinceEpoch);
  }

  /// Manual "Check for updates" — always fetches fresh, always prompts.
  Future<bool> checkAndPromptNow() async {
    await checkNow(force: true);
    if (hasUpdate) {
      await maybePrompt(ignoreDismiss: true);
      return true;
    }
    return false;
  }

  // ═══════════════════════════════════════════════════════════
  // DOWNLOAD (resumable, watchdogged, auto-retrying)
  // ═══════════════════════════════════════════════════════════
  Future<void> startDownload() async {
    if (info == null ||
        status == UpdateStatus.downloading ||
        status == UpdateStatus.installing) {
      return;
    }
    _cancelRequested = false;
    _autoResumeArmed = true;
    _retryAttempt = 0;
    _retryTimer?.cancel();
    error = null;
    errorKind = UpdateErrorKind.none;
    installError = null;
    await _runDownloadAttempt();
  }

  Future<void> _runDownloadAttempt() async {
    if (info == null || _cancelRequested) return;
    final manifest = info!;
    status = UpdateStatus.downloading;
    error = null;
    notifyListeners();
    _syncNetMonitor();

    final finalPath = await _apkFilePath(manifest.versionCode);
    final part = File('$finalPath.part');
    IOSink? sink;
    HttpClient? client;
    int existing = 0;
    bool serverIgnoredRange = false;

    try {
      existing = await part.exists() ? await part.length() : 0;
      receivedBytes = existing;
      if (totalBytes <= 0) totalBytes = manifest.apkSize ?? 0;
      progress =
          totalBytes > 0 ? (existing / totalBytes).clamp(0.0, 1.0) : 0;

      client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15);
      _activeClient = client;

      final request = await client.getUrl(Uri.parse(manifest.apkUrl));
      request.followRedirects = true; // GitHub → objects.githubusercontent.com
      request.maxRedirects = 5;
      if (existing > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$existing-');
      }
      final response =
          await request.close().timeout(const Duration(seconds: 20));

      if (response.statusCode == 200 && existing > 0) {
        serverIgnoredRange = true; // server ignored Range → restart
        existing = 0;
        receivedBytes = 0;
        await part.delete();
      } else if (response.statusCode != 200 && response.statusCode != 206) {
        throw _HttpStatusException(response.statusCode);
      }

      if (response.contentLength > 0) {
        totalBytes = existing + response.contentLength;
      } else if (manifest.apkSize != null && manifest.apkSize! > 0) {
        totalBytes = manifest.apkSize!;
      }

      sink = part.openWrite(
        mode: (existing > 0 && !serverIgnoredRange)
            ? FileMode.append
            : FileMode.write,
      );

      _nativeStart();
      _persistMeta('downloading');
      _speedWindowBytes = 0;
      _speedWindowStart = DateTime.now().millisecondsSinceEpoch;
      speedBps = 0;
      etaSeconds = null;
      notifyListeners();

      // Stall watchdog: no bytes for 25 s → kill the dead socket.
      void kickWatchdog() {
        _watchdog?.cancel();
        _watchdog = Timer(const Duration(seconds: 25), () {
          try {
            client?.close(force: true);
          } catch (_) {}
        });
      }

      kickWatchdog();
      await for (final chunk in response) {
        if (_cancelRequested) break;
        kickWatchdog();
        sink.add(chunk);
        receivedBytes += chunk.length;
        _speedWindowBytes += chunk.length;

        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - _lastUiNotify > 120) {
          _lastUiNotify = now;
          progress = totalBytes > 0
              ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
              : 0;
          final windowMs = now - _speedWindowStart;
          if (windowMs >= 500) {
            final instant = _speedWindowBytes * 1000.0 / windowMs;
            speedBps =
                speedBps == 0 ? instant : (speedBps * 0.6 + instant * 0.4);
            etaSeconds = (speedBps > 0 && totalBytes > receivedBytes)
                ? ((totalBytes - receivedBytes) / speedBps).round()
                : null;
            _speedWindowBytes = 0;
            _speedWindowStart = now;
          }
          notifyListeners();
        }
        if (now - _lastNativeNotify > 600) {
          _lastNativeNotify = now;
          _nativeUpdate();
        }
        if (now - _lastMetaWrite > 2000) {
          _lastMetaWrite = now;
          _persistMeta('downloading');
        }
      }

      _watchdog?.cancel();
      _watchdog = null;
      await sink.flush();
      await sink.close();
      sink = null;
      client.close();
      _activeClient = null;

      if (_cancelRequested) {
        await _finalizePause();
        return;
      }

      // Integrity: exact expected size, otherwise corrupt download.
      final len = await part.length();
      if (totalBytes > 0 && len != totalBytes) {
        await part.delete();
        throw const _IncompleteException();
      }

      await part.rename(finalPath);
      _apkPath = finalPath;
      _partialBytes = 0;
      receivedBytes = len;
      progress = 1;
      speedBps = 0;
      etaSeconds = null;
      error = null;
      errorKind = UpdateErrorKind.none;
      status = UpdateStatus.readyToInstall;
      _autoResumeArmed = false;
      _persistMeta('ready');
      _nativeFinish(success: true);
      _syncNetMonitor();
      notifyListeners();
    } catch (e) {
      _watchdog?.cancel();
      _watchdog = null;
      try {
        await sink?.close();
      } catch (_) {}
      try {
        client?.close(force: true);
      } catch (_) {}
      _activeClient = null;

      if (_cancelRequested) {
        await _finalizePause();
        return;
      }

      UpdateErrorKind kind;
      String message;
      if (e is _HttpStatusException) {
        kind = UpdateErrorKind.server;
        message = _l10n.updateServerError('${e.code}');
      } else if (e is _IncompleteException) {
        kind = UpdateErrorKind.incomplete;
        message = _l10n.updateIncomplete;
      } else if (e is SocketException ||
          e is HttpException ||
          e is HandshakeException ||
          e is TimeoutException) {
        kind = _online ? UpdateErrorKind.network : UpdateErrorKind.offline;
        message = _online ? _l10n.updateFailed : _l10n.updateOffline;
      } else {
        kind = UpdateErrorKind.network;
        message = _l10n.updateFailed;
      }

      // Keep the .part for resume (unless declared corrupt).
      try {
        _partialBytes = await part.exists() ? await part.length() : 0;
      } catch (_) {
        _partialBytes = 0;
      }
      receivedBytes = _partialBytes;
      progress = totalBytes > 0
          ? (_partialBytes / totalBytes).clamp(0.0, 1.0)
          : 0;
      speedBps = 0;
      etaSeconds = null;
      error = message;
      errorKind = kind;
      status = UpdateStatus.error;
      _persistMeta('error');
      _nativeFinish(success: false);
      _syncNetMonitor();
      notifyListeners();
      print('[AppUpdate] Download failed ($kind): $e');

      // Transient network problems → bounded auto-retry with backoff.
      // Offline → the internal monitor resumes us when back online.
      if (_autoResumeArmed &&
          (kind == UpdateErrorKind.network ||
              kind == UpdateErrorKind.offline) &&
          _online &&
          _retryAttempt < 5) {
        const backoffs = [3, 8, 15, 30, 60];
        final delay = backoffs[_retryAttempt.clamp(0, 4)];
        _retryAttempt++;
        _retryTimer?.cancel();
        _retryTimer = Timer(Duration(seconds: delay), () {
          if (!_cancelRequested &&
              status == UpdateStatus.error &&
              info != null) {
            _runDownloadAttempt();
          }
        });
      }
    }
  }

  /// User-initiated pause. Keeps the .part so "Resume" continues exactly
  /// where the bar stopped. Disarms auto-retry / auto-resume.
  Future<void> pauseDownload() async {
    _cancelRequested = true;
    _autoResumeArmed = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    if (status == UpdateStatus.downloading) {
      try {
        _activeClient?.close(force: true);
      } catch (_) {}
      // The download loop finalizes via _finalizePause().
    } else {
      await _finalizePause();
    }
  }

  void cancelDownload() => pauseDownload();

  Future<void> _finalizePause() async {
    _watchdog?.cancel();
    _watchdog = null;
    _retryTimer?.cancel();
    if (info != null) {
      try {
        final part = File('${await _apkFilePath(info!.versionCode)}.part');
        _partialBytes = await part.exists() ? await part.length() : 0;
      } catch (_) {}
    }
    receivedBytes = _partialBytes;
    progress =
        totalBytes > 0 ? (_partialBytes / totalBytes).clamp(0.0, 1.0) : 0;
    speedBps = 0;
    etaSeconds = null;
    error = null;
    errorKind = UpdateErrorKind.none;
    status = UpdateStatus.available;
    _cancelRequested = false;
    _persistMeta('paused');
    _nativeCancel();
    _syncNetMonitor();
    notifyListeners();
  }

  Future<void> _persistMeta(String state) async {
    try {
      if (info == null) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_metaCodeKey, info!.versionCode);
      await prefs.setInt(_metaReceivedKey, receivedBytes);
      await prefs.setInt(_metaTotalKey, totalBytes);
      await prefs.setString(_metaStateKey, state);
    } catch (_) {}
  }

  // ═══════════════════════════════════════════════════════════
  // STATUS-BAR NOTIFICATION BRIDGE (native, download-scoped)
  // ═══════════════════════════════════════════════════════════
  Map<String, dynamic> _notifPayload() {
    final pct = totalBytes > 0 ? (progress * 100).round().clamp(0, 100) : -1;
    final body = totalBytes > 0
        ? '$pct%  ·  ${formatBytes(receivedBytes)} / ${formatBytes(totalBytes)}'
        : formatBytes(receivedBytes);
    return {
      'title': _l10n.updateNotifDownloadingTitle,
      'body': body,
      'progress': pct, // -1 → indeterminate
    };
  }

  Future<void> _nativeStart() async {
    if (!Platform.isAndroid) return;
    try {
      await _download.invokeMethod('startDownload', _notifPayload());
    } catch (e) {
      print('[AppUpdate] native start failed: $e');
    }
  }

  Future<void> _nativeUpdate() async {
    if (!Platform.isAndroid) return;
    try {
      await _download.invokeMethod('updateDownload', _notifPayload());
    } catch (_) {}
  }

  Future<void> _nativeFinish({required bool success}) async {
    if (!Platform.isAndroid) return;
    // Result notification only when the user is NOT looking at the sheet.
    final showResult = !_isForeground;
    try {
      await _download.invokeMethod('finishDownload', {
        'showResult': showResult,
        'success': success,
        'title': success
            ? _l10n.updateNotifReadyTitle
            : _l10n.updateNotifFailedTitle,
        'body': success
            ? _l10n.updateNotifReadyBody(info?.versionName ?? '')
            : _l10n.updateNotifFailedBody,
      });
    } catch (_) {}
  }

  Future<void> _nativeCancel() async {
    if (!Platform.isAndroid) return;
    try {
      await _download.invokeMethod('cancelDownload');
    } catch (_) {}
  }

  // ═══════════════════════════════════════════════════════════
  // INSTALL
  // ═══════════════════════════════════════════════════════════
  Future<bool> ensureInstallPermission() async {
    try {
      final can =
          await _native.invokeMethod<bool>('canRequestInstalls') ?? true;
      if (!can) await _native.invokeMethod('openInstallSettings');
      return can;
    } catch (_) {
      return true; // pre-Android 8 fallback
    }
  }

  Future<void> install() async {
    installError = null;

    // The OS can clear the cache dir under storage pressure — re-locate
    // the APK; if truly gone, fall back to a fresh download.
    if (_apkPath == null && info != null) {
      final f = File(await _apkFilePath(info!.versionCode));
      if (await f.exists()) _apkPath = f.path;
    }
    if (_apkPath == null || !await File(_apkPath!).exists()) {
      _apkPath = null;
      receivedBytes = 0;
      _partialBytes = 0;
      progress = 0;
      error = _l10n.updateIncomplete;
      errorKind = UpdateErrorKind.incomplete;
      status = UpdateStatus.error;
      notifyListeners();
      return;
    }

    status = UpdateStatus.installing;
    notifyListeners();
    try {
      await _native.invokeMethod('installApk', {'path': _apkPath});
      // System installer takes over. If the user cancels it, they can retry.
      status = UpdateStatus.readyToInstall;
      notifyListeners();
    } catch (e) {
      installError = _l10n.updateInstallFailed;
      status = UpdateStatus.readyToInstall;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    _watchdog?.cancel();
    _netTimer?.cancel();
    _nativeCancel();
    super.dispose();
  }
}

class _HttpStatusException implements Exception {
  final int code;
  const _HttpStatusException(this.code);
  @override
  String toString() => 'HTTP $code';
}

class _IncompleteException implements Exception {
  const _IncompleteException();
  @override
  String toString() => 'Incomplete download';
}