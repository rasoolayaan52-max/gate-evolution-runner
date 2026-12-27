import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/services.dart';

/// Programmatic in-memory sound synthesizer using 16-bit PCM buffers
/// sent over a zero-dependency native Android AudioTrack MethodChannel,
/// paired with crisp haptic feedback and a Mute toggle.
class SoundService {
  static const MethodChannel _channel =
      MethodChannel('com.example.gate_evolution_runner/sfx');
  static const int _sampleRate = 22050;

  bool muted = false;

  late final Uint8List _swipePcm = _buildSwipe();
  late final Uint8List _hazardPcm = _buildHazard();
  late final Uint8List _winPcm = _buildWin();
  late final Uint8List _losePcm = _buildLose();
  late final List<Uint8List> _levelUpPcm =
      List.generate(6, (stage) => _buildLevelUp(stage));
  late final List<Uint8List> _clashPcm =
      List.generate(3, (i) => _buildClash(i));

  void setMuted(bool value) {
    muted = value;
  }

  void playSwipe() {
    HapticFeedback.selectionClick();
    _emit(_swipePcm);
  }

  void playLevelUp(int stage) {
    HapticFeedback.lightImpact();
    final idx = stage.clamp(0, _levelUpPcm.length - 1);
    _emit(_levelUpPcm[idx]);
  }

  void playHazard() {
    HapticFeedback.mediumImpact();
    _emit(_hazardPcm);
  }

  void playClash(int index) {
    HapticFeedback.lightImpact();
    _emit(_clashPcm[index % _clashPcm.length]);
  }

  void playWin() {
    HapticFeedback.heavyImpact();
    _emit(_winPcm);
  }

  void playLose() {
    HapticFeedback.mediumImpact();
    _emit(_losePcm);
  }

  void _emit(Uint8List pcm) {
    if (muted) return;
    _channel.invokeMethod<void>('playPcm', {
      'bytes': pcm,
      'sampleRate': _sampleRate,
    }).catchError((_) {});
  }

  Uint8List _toPcm16(List<double> samples) {
    final bd = ByteData(samples.length * 2);
    for (var i = 0; i < samples.length; i++) {
      final v = (samples[i].clamp(-1.0, 1.0) * 32767.0).round();
      bd.setInt16(i * 2, v, Endian.little);
    }
    return bd.buffer.asUint8List();
  }

  Uint8List _buildSwipe() {
    const dur = 0.085;
    final n = (_sampleRate * dur).round();
    final out = List<double>.filled(n, 0);
    var phase = 0.0;
    for (var i = 0; i < n; i++) {
      final t = i / n;
      final freq = 260 + 280 * t;
      phase += 2 * math.pi * freq / _sampleRate;
      final env = math.sin(t * math.pi) * 0.24;
      out[i] = math.sin(phase) * env;
    }
    return _toPcm16(out);
  }

  Uint8List _buildLevelUp(int stage) {
    final base = 440.0 + stage * 38.0;
    final freqs = [base, base * 1.25, base * 1.5];
    const stepDur = 0.065;
    final total = (_sampleRate * (stepDur * 3 + 0.14)).round();
    final out = List<double>.filled(total, 0);

    for (var k = 0; k < freqs.length; k++) {
      final start = (k * stepDur * _sampleRate).round();
      final len = (0.20 * _sampleRate).round();
      for (var j = 0; j < len && start + j < total; j++) {
        final t = j / _sampleRate;
        final env = math.exp(-t * 14.0) * 0.28;
        final wave = math.sin(2 * math.pi * freqs[k] * t) +
            0.22 * math.sin(4 * math.pi * freqs[k] * t);
        out[start + j] += wave * env;
      }
    }
    return _toPcm16(out);
  }

  Uint8List _buildHazard() {
    const dur = 0.22;
    final n = (_sampleRate * dur).round();
    final out = List<double>.filled(n, 0);
    var phase = 0.0;
    for (var i = 0; i < n; i++) {
      final t = i / n;
      final freq = 195 - 75 * t;
      phase += 2 * math.pi * freq / _sampleRate;
      // Softened square buzz
      final raw = math.sin(phase) + 0.4 * math.sin(phase * 3);
      final env = (1.0 - t) * 0.26;
      out[i] = raw * env;
    }
    return _toPcm16(out);
  }

  Uint8List _buildClash(int seed) {
    const dur = 0.10;
    final n = (_sampleRate * dur).round();
    final rng = math.Random(101 + seed * 37);
    final out = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final t = i / n;
      final noise = (rng.nextDouble() * 2 - 1) * math.exp(-t * 10);
      final thump = math.sin(2 * math.pi * (140 - 75 * t) * (i / _sampleRate)) *
          math.exp(-t * 9);
      out[i] = (noise * 0.28 + thump * 0.42);
    }
    return _toPcm16(out);
  }

  Uint8List _buildWin() {
    const notes = [523.25, 659.25, 783.99, 1046.5];
    const step = 0.095;
    final total = (_sampleRate * (step * 4 + 0.34)).round();
    final out = List<double>.filled(total, 0);
    for (var k = 0; k < notes.length; k++) {
      final start = (k * step * _sampleRate).round();
      final dur = k == notes.length - 1 ? 0.42 : 0.18;
      final len = (dur * _sampleRate).round();
      for (var j = 0; j < len && start + j < total; j++) {
        final t = j / _sampleRate;
        final env = math.exp(-t * (k == notes.length - 1 ? 5.5 : 11.0)) * 0.28;
        out[start + j] +=
            (math.sin(2 * math.pi * notes[k] * t) +
                0.2 * math.sin(4 * math.pi * notes[k] * t)) *
            env;
      }
    }
    return _toPcm16(out);
  }

  Uint8List _buildLose() {
    const notes = [349.23, 311.13, 261.63];
    const step = 0.14;
    final total = (_sampleRate * (step * 3 + 0.28)).round();
    final out = List<double>.filled(total, 0);
    for (var k = 0; k < notes.length; k++) {
      final start = (k * step * _sampleRate).round();
      final len = (0.28 * _sampleRate).round();
      for (var j = 0; j < len && start + j < total; j++) {
        final t = j / _sampleRate;
        final env = math.exp(-t * 8.0) * 0.26;
        out[start + j] += math.sin(2 * math.pi * notes[k] * t) * env;
      }
    }
    return _toPcm16(out);
  }
}
