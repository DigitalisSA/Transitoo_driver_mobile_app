// lib/core/services/order_alert_sound_service.dart
//
// ORDER REQUEST ALERT SOUND — the driver's "incoming call" ring.
//
// ★ VOLUME BUG FIX
//   Previously: usageType = AndroidUsageType.alarm → STREAM_ALARM.
//   Android volume KEYS never control the alarm stream (only Settings does),
//   so the driver could not lower the ring. Now: AndroidUsageType.media →
//   STREAM_MUSIC. Hardware volume buttons attenuate the chime normally, and
//   setVolume() is only a per-player gain RELATIVE to the user's stream level
//   — escalation can never override the hardware volume.
//   Also added: explicit mute API (mutedNotifier / setMuted / toggleMute).
//   Muting forces gain 0 AND pauses the escalation timer.
//
// SOUND DESIGN (unchanged):
//   • Ascending G5 → C6 → E6 bell chime, looped every 2 s + vibration pulse.
//   • Escalating per-player gain 55% → 100% over ~12 s (paused while muted).
//   • Auto-stop after 60 s; instant stop when the request queue empties.
//   • Vibration every 2 s remains even when muted / media volume is 0,
//     so silent-mode drivers are still alerted.
//   • Fallback: vibration + system alert sound if audio init fails.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'request_queue_manager.dart';

class OrderAlertSoundService {
  OrderAlertSoundService._();
  static final OrderAlertSoundService _instance = OrderAlertSoundService._();
  static OrderAlertSoundService get instance => _instance;

  // ── Tuning knobs ──
  static const Duration _kMaxRingDuration = Duration(seconds: 60);
  static const Duration _kHapticInterval = Duration(seconds: 2);
  static const Duration _kEscalationInterval = Duration(seconds: 4);
  static const double _kStartVolume = 0.55;
  static const double _kVolumeStep = 0.15;
  static const String _kChimeFileName = 'transitoo_order_chime_v1.wav';

  AudioPlayer? _player;
  bool _playerReady = false;
  bool _initialized = false;
  bool _ringing = false;
  bool _fallbackMode = false;
  double _currentVolume = _kStartVolume;
  Timer? _hapticTimer;
  Timer? _escalationTimer;
  Timer? _maxRingTimer;

  bool get isRinging => _ringing;

  // ★ NEW: user-controlled mute. The modal header listens to this.
  final ValueNotifier<bool> mutedNotifier = ValueNotifier<bool>(false);
  bool get isMuted => mutedNotifier.value;

  // ═══════════════════════════════════════════════════════════
  // MUTE API
  // ═══════════════════════════════════════════════════════════
  Future<void> setMuted(bool value) async {
    mutedNotifier.value = value;
    await _applyVolume();
    print('[OrderAlertSound] Muted: $value');
  }

  Future<void> toggleMute() => setMuted(!isMuted);

  Future<void> _applyVolume() async {
    try {
      await _player?.setVolume(isMuted ? 0.0 : _currentVolume);
    } catch (_) {}
  }

  // ═══════════════════════════════════════════════════════════
  // INITIALIZE — call once (NotificationService.initialize).
  // ═══════════════════════════════════════════════════════════
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    // Safety net: queue empty (accept / decline / client cancel /
    // ★ points-gate close) → stop the ring immediately.
    RequestQueueManager.instance.queueNotifier.addListener(_onQueueChanged);

    try {
      final filePath = await _ensureChimeFile();
      final player = AudioPlayer();
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setAudioContext(
        AudioContext(
          android: AudioContextAndroid(
            isSpeakerphoneOn: true,
            stayAwake: false,
            contentType: AndroidContentType.sonification,
            // ★ FIX: media usage → STREAM_MUSIC → hardware volume keys work.
            // (alarm usage routed to STREAM_ALARM which the keys never touch)
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {
              AVAudioSessionOptions.mixWithOthers,
              AVAudioSessionOptions.duckOthers,
            },
          ),
        ),
      );
      await player.setSource(DeviceFileSource(filePath));
      await player.setVolume(isMuted ? 0.0 : _kStartVolume);
      _player = player;
      _playerReady = true;
      print('[OrderAlertSound] Initialized — chime ready at $filePath');
    } catch (e) {
      _playerReady = false;
      _fallbackMode = true;
      print('[OrderAlertSound] Audio init failed ($e) — '
          'falling back to vibration + system alert sound');
    }
  }

  // ═══════════════════════════════════════════════════════════
  // START — idempotent.
  // ═══════════════════════════════════════════════════════════
  Future<void> startAlert() async {
    if (_ringing) return;
    _ringing = true;
    if (!_initialized) await initialize();
    if (!_ringing) return;

    _currentVolume = _kStartVolume;
    print('[OrderAlertSound] 🔔 Ringing — new order request (muted=$isMuted)');

    try {
      if (_playerReady && _player != null) {
        await _applyVolume(); // ★ respects mute
        await _player!.seek(Duration.zero);
        await _player!.resume();
      } else {
        _fallbackMode = true;
      }
    } catch (e) {
      print('[OrderAlertSound] Playback failed ($e) — fallback mode');
      _fallbackMode = true;
    }

    if (!_ringing) return;

    HapticFeedback.heavyImpact();

    _hapticTimer = Timer.periodic(_kHapticInterval, (_) {
      if (!_ringing) return;
      HapticFeedback.heavyImpact();
      if (_fallbackMode) {
        SystemSound.play(SystemSoundType.alert);
      }
    });

    // Gentle → unmissable, but ONLY the per-player gain. The hardware
    // media volume set by the driver always caps the real output.
    _escalationTimer = Timer.periodic(_kEscalationInterval, (_) async {
      if (!_ringing) return;
      if (isMuted) return; // ★ never fight the user's mute
      if (_currentVolume >= 1.0) return;
      _currentVolume =
          (_currentVolume + _kVolumeStep).clamp(0.0, 1.0).toDouble();
      await _applyVolume();
    });

    _maxRingTimer = Timer(_kMaxRingDuration, () {
      print('[OrderAlertSound] Max ring duration reached — stopping');
      stopAlert();
    });
  }

  // ═══════════════════════════════════════════════════════════
  // STOP — idempotent.
  // ═══════════════════════════════════════════════════════════
  Future<void> stopAlert() async {
    if (!_ringing) return;
    _ringing = false;
    _cancelTimers();
    try {
      await _player?.stop();
    } catch (_) {}
    print('[OrderAlertSound] 🔕 Stopped');
  }

  void _onQueueChanged() {
    if (RequestQueueManager.instance.isEmpty && _ringing) {
      stopAlert();
    }
  }

  void _cancelTimers() {
    _hapticTimer?.cancel();
    _hapticTimer = null;
    _escalationTimer?.cancel();
    _escalationTimer = null;
    _maxRingTimer?.cancel();
    _maxRingTimer = null;
  }

  Future<void> dispose() async {
    RequestQueueManager.instance.queueNotifier.removeListener(_onQueueChanged);
    await stopAlert();
    try {
      await _player?.dispose();
    } catch (_) {}
    _player = null;
    _playerReady = false;
    _initialized = false;
  }

  // ═══════════════════════════════════════════════════════════
  // CHIME SYNTHESIS — unchanged (pure Dart WAV, cached).
  // ═══════════════════════════════════════════════════════════
  Future<String> _ensureChimeFile() async {
    final dir = Directory.systemTemp;
    final file = File('${dir.path}/$_kChimeFileName');
    if (await file.exists() && await file.length() > 44) {
      return file.path;
    }
    final bytes = _synthesizeChimeWav();
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Uint8List _synthesizeChimeWav() {
    const int sampleRate = 44100;
    const double totalSeconds = 2.0;
    final int totalSamples = (sampleRate * totalSeconds).round();
    final samples = Float64List(totalSamples);

    const notes = <_ChimeNote>[
      _ChimeNote(frequency: 783.99, start: 0.00, duration: 0.60), // G5
      _ChimeNote(frequency: 1046.50, start: 0.15, duration: 0.60), // C6
      _ChimeNote(frequency: 1318.51, start: 0.30, duration: 0.85), // E6
    ];

    for (final note in notes) {
      final startSample = (note.start * sampleRate).round();
      final noteSamples = (note.duration * sampleRate).round();
      for (var i = 0; i < noteSamples && startSample + i < totalSamples; i++) {
        final t = i / sampleRate;
        final attack = math.min(1.0, t / 0.008);
        final decay = math.exp(-t / 0.22);
        final envelope = attack * decay;
        final w = 2 * math.pi * note.frequency * t;
        final tone =
            math.sin(w) + 0.35 * math.sin(2 * w) + 0.12 * math.sin(3 * w);
        samples[startSample + i] += 0.30 * envelope * tone;
      }
    }

    final dataLength = totalSamples * 2;
    final bytes = ByteData(44 + dataLength);
    void writeAscii(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        bytes.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    bytes.setUint32(4, 36 + dataLength, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    bytes.setUint32(16, 16, Endian.little);
    bytes.setUint16(20, 1, Endian.little);
    bytes.setUint16(22, 1, Endian.little);
    bytes.setUint32(24, sampleRate, Endian.little);
    bytes.setUint32(28, sampleRate * 2, Endian.little);
    bytes.setUint16(32, 2, Endian.little);
    bytes.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    bytes.setUint32(40, dataLength, Endian.little);

    var offset = 44;
    for (var i = 0; i < totalSamples; i++) {
      var v = samples[i];
      if (v > 0.95) {
        v = 0.95;
      } else if (v < -0.95) {
        v = -0.95;
      }
      bytes.setInt16(offset, (v * 32767).round(), Endian.little);
      offset += 2;
    }
    return bytes.buffer.asUint8List();
  }
}

class _ChimeNote {
  final double frequency;
  final double start;
  final double duration;
  const _ChimeNote({
    required this.frequency,
    required this.start,
    required this.duration,
  });
}