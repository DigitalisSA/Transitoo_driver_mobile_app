// lib/core/services/driving_mode_service.dart
//
// VOICE NAVIGATION ENGINE — consumed by ActiveDeliveryScreen's driving mode.
// Non-blocking: every GPS tick is processed in microseconds; TTS is
// fire-and-forget (QUEUE_FLUSH replaces any utterance in progress).
//
// LOCALIZED: FR voice guidance is rebuilt from the maneuver fields
// (OSRM only returns English text). displayInstruction() exposes the
// same localized text for the on-screen maneuver card.
import 'dart:async';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:latlong2/latlong.dart';
import 'route_service.dart';

class DrivingModeService {
  DrivingModeService._();
  static final DrivingModeService instance = DrivingModeService._();

  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;
  bool _isActive = false;
  bool _processing = false; // drop overlapping GPS ticks — never queue work
  String _language = 'en';

  /// When true, step tracking continues but nothing is spoken.
  bool muted = false;

  List<RouteStep> _steps = [];
  int _currentStepIndex = 0;
  final Set<String> _announcedThresholds = {};
  DateTime? _lastAnnouncementAt;

  VoidCallback? onStepChanged;
  VoidCallback? onArrival; // final 'arrive' step reached — screen decides UX

  bool get isActive => _isActive;
  RouteStep? get currentStep =>
      _isActive && _currentStepIndex < _steps.length
          ? _steps[_currentStepIndex]
          : null;
  int get stepsRemaining =>
      _isActive ? (_steps.length - _currentStepIndex) : 0;

  // ═══════════════════════════════════════════════════════════
  // INIT / LANGUAGE
  // ═══════════════════════════════════════════════════════════
  Future<void> initialize() async {
    if (_initialized) return;
    try {
      await _tts.setSpeechRate(0.52);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      // ★ FIX: false → speak() returns immediately. true could block the
      // pipeline forever on devices where the completion callback never fires.
      await _tts.awaitSpeakCompletion(false);
      _initialized = true;
      print('[DrivingMode] TTS initialized');
    } catch (e) {
      print('[DrivingMode] TTS init error: $e');
    }
  }

  Future<void> setLanguage(String languageCode) async {
    _language = languageCode;
    if (!_initialized) await initialize();
    try {
      await _tts.setLanguage(languageCode == 'fr' ? 'fr-FR' : 'en-US');
    } catch (e) {
      print('[DrivingMode] Language set error: $e');
    }
  }

  /// Localized, display-ready instruction for the maneuver card.
  /// EN keeps OSRM's English text; FR is rebuilt from the maneuver
  /// fields so the screen and the voice always say the same thing.
  String displayInstruction(RouteStep step, String languageCode) {
    return languageCode == 'fr'
        ? _translateInstructionFr(step)
        : step.instruction;
  }

  // ═══════════════════════════════════════════════════════════
  // START / STOP
  // ═══════════════════════════════════════════════════════════
  Future<void> start({
    required List<RouteStep> steps,
    required String languageCode,
  }) async {
    if (!_initialized) await initialize();
    await setLanguage(languageCode);
    try {
      await _tts.stop();
    } catch (_) {}

    _steps = List.from(steps);
    _currentStepIndex = 0;
    _announcedThresholds.clear();
    _lastAnnouncementAt = null;
    _isActive = true;
    print('[DrivingMode] ▶ Started (${_steps.length} steps, muted=$muted)');

    if (_steps.isNotEmpty) {
      _speak(_steps.first.instruction, force: true);
    }
  }

  Future<void> stop() async {
    _isActive = false;
    _steps = [];
    _currentStepIndex = 0;
    _announcedThresholds.clear();
    try {
      await _tts.stop();
    } catch (_) {}
    print('[DrivingMode] ■ Stopped');
  }

  /// Silence the current utterance WITHOUT ending the session (mute button).
  void stopSpeaking() {
    _tts.stop();
  }

  // ═══════════════════════════════════════════════════════════
  // POSITION UPDATE — called from the screen's EXISTING GPS stream
  // ═══════════════════════════════════════════════════════════
  Future<void> updatePosition(LatLng position) async {
    if (!_isActive || _steps.isEmpty || _processing) return;
    _processing = true;
    try {
      final nextIdx = _findNextStepIndex(position);
      if (nextIdx != null && nextIdx != _currentStepIndex) {
        _currentStepIndex = nextIdx;
        _announcedThresholds.clear();
        onStepChanged?.call();
      }
      _checkAnnouncements(position);
      _checkManeuverReached(position);
    } finally {
      _processing = false;
    }
  }

  int? _findNextStepIndex(LatLng position) {
    double minDist = double.infinity;
    int? bestIdx;
    for (var i = _currentStepIndex; i < _steps.length; i++) {
      final d = const Distance()
          .as(LengthUnit.Meter, position, _steps[i].location);
      if (d < minDist && d < 500) {
        minDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  // ═══════════════════════════════════════════════════════════
  // ANNOUNCEMENTS
  // ═══════════════════════════════════════════════════════════
  void _checkAnnouncements(LatLng position) {
    if (_currentStepIndex >= _steps.length) return;
    final step = _steps[_currentStepIndex];
    if (step.maneuverType == 'arrive') return; // handled on reach

    final dist = const Distance()
        .as(LengthUnit.Meter, position, step.location);

    final List<double> thresholds;
    if (step.distanceMeters > 1000) {
      thresholds = [1000, 500, 200];
    } else if (step.distanceMeters > 200) {
      thresholds = [500, 200];
    } else {
      thresholds = [100, 50];
    }

    for (final t in thresholds) {
      final key = '${_currentStepIndex}_$t';
      if (_announcedThresholds.contains(key)) continue;
      if (dist <= t) {
        // ★ Mark this AND every larger threshold as done — a driver who
        // skipped ahead never hears stale "in 1 km" after passing 500 m.
        for (final other in thresholds) {
          if (other >= t) {
            _announcedThresholds.add('${_currentStepIndex}_$other');
          }
        }
        _speak(_buildAnnouncement(step, t));
        return;
      }
    }
  }

  void _checkManeuverReached(LatLng position) {
    if (_currentStepIndex >= _steps.length) return;
    final step = _steps[_currentStepIndex];
    final dist = const Distance()
        .as(LengthUnit.Meter, position, step.location);
    if (dist >= 25) return;

    if (step.maneuverType == 'arrive') {
      _isActive = false;
      _steps = [];
      _currentStepIndex = 0;
      _announcedThresholds.clear();
      onArrival?.call(); // screen exits driving mode + speaks arrival
      return;
    }

    if (_currentStepIndex + 1 < _steps.length) {
      _currentStepIndex++;
      _announcedThresholds.clear();
      onStepChanged?.call();
      final next = _steps[_currentStepIndex];
      final phrase = _language == 'fr'
          ? 'Ensuite, ${_lowerFirst(_translateInstructionFr(next))}'
          : 'Next, ${_lowerFirst(next.instruction)}';
      _speak(phrase, force: true); // ★ no Future.delayed — never stalls GPS
    }
  }

  String _buildAnnouncement(RouteStep step, double threshold) {
    if (_language == 'fr') {
      final ins = _lowerFirst(_translateInstructionFr(step));
      if (threshold >= 1000) return 'Dans 1 kilomètre, $ins';
      if (threshold >= 500) return 'Dans 500 mètres, $ins';
      if (threshold >= 200) return 'Dans 200 mètres, $ins';
      if (threshold >= 100) return 'Dans 100 mètres, $ins';
      return ins;
    }
    final ins = step.instruction.toLowerCase();
    if (threshold >= 1000) return 'In 1 kilometer, $ins';
    if (threshold >= 500) return 'In 500 meters, $ins';
    if (threshold >= 200) return 'In 200 meters, $ins';
    if (threshold >= 100) return 'In 100 meters, $ins';
    return step.instruction;
  }

  /// "Tournez à gauche" → "tournez à gauche" for mid-sentence flow.
  String _lowerFirst(String s) {
    if (s.isEmpty) return s;
    return s[0].toLowerCase() + s.substring(1);
  }

  String _translateInstructionFr(RouteStep step) {
    final road = step.roadName ?? '';
    final modifier = step.maneuverModifier ?? '';
    switch (step.maneuverType) {
      case 'depart':
        return road.isNotEmpty
            ? 'Dirigez-vous vers $road'
            : 'Départ du trajet';
      case 'arrive':
        return 'Vous êtes arrivé à destination';
      case 'turn':
      case 'end of road':
        if (modifier == 'uturn') {
          return road.isNotEmpty
              ? 'Faites demi-tour sur $road'
              : 'Faites demi-tour';
        }
        if (modifier == 'straight') {
          return road.isNotEmpty
              ? 'Continuez tout droit sur $road'
              : 'Continuez tout droit';
        }
        final dir = _modifierFr(modifier);
        if (road.isNotEmpty) return 'Tournez à $dir sur $road';
        return step.maneuverType == 'end of road'
            ? 'Tournez à $dir en fin de route'
            : 'Tournez à $dir';
      case 'continue':
        return road.isNotEmpty
            ? 'Continuez sur $road'
            : 'Continuez tout droit';
      case 'roundabout':
      case 'rotary':
        return 'Au rond-point, suivez les indications';
      case 'merge':
        if (modifier.isEmpty || modifier == 'straight') {
          return 'Insérez-vous';
        }
        return 'Insérez-vous à ${_modifierFr(modifier)}';
      case 'fork':
        if (modifier.isEmpty || modifier == 'straight') {
          return 'À l\'embranchement, suivez la route';
        }
        return 'À l\'embranchement, prenez à ${_modifierFr(modifier)}';
      case 'off ramp':
      case 'on ramp':
        if (modifier.isEmpty || modifier == 'straight') {
          return 'Prenez la bretelle';
        }
        return 'Prenez la bretelle à ${_modifierFr(modifier)}';
      case 'new name':
      case 'notification':
        return road.isNotEmpty ? 'Continuez sur $road' : 'Continuez';
      default:
        return road.isNotEmpty ? 'Continuez sur $road' : 'Continuez';
    }
  }

  String _modifierFr(String m) {
    switch (m) {
      case 'left':
        return 'gauche';
      case 'right':
        return 'droite';
      case 'sharp left':
        return 'fortement à gauche';
      case 'sharp right':
        return 'fortement à droite';
      case 'slight left':
        return 'légèrement à gauche';
      case 'slight right':
        return 'légèrement à droite';
      case 'uturn':
        return 'demi-tour';
      default:
        return 'tout droit';
    }
  }

  // ═══════════════════════════════════════════════════════════
  // TTS — fire-and-forget, throttled, never blocks the caller
  // ═══════════════════════════════════════════════════════════
  void _speak(String text, {bool force = false}) {
    if (!_isActive || muted || text.trim().isEmpty) return;
    final now = DateTime.now();
    if (!force &&
        _lastAnnouncementAt != null &&
        now.difference(_lastAnnouncementAt!) < const Duration(seconds: 3)) {
      return;
    }
    _lastAnnouncementAt = now;
    () async {
      try {
        await _tts.speak(text); // QUEUE_FLUSH → replaces, never overlaps
        print('[DrivingMode] 🔊 "$text"');
      } catch (e) {
        print('[DrivingMode] TTS speak error: $e');
      }
    }();
  }

  /// One-off utterance (arrival). Works even when the session is stopped.
  Future<void> speakImmediate(String text) async {
    if (muted) return;
    if (!_initialized) await initialize();
    try {
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  void dispose() {
    _tts.stop();
    _isActive = false;
    _steps = [];
  }
}