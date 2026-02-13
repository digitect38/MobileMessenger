import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

class GameAudio {
  final AudioPlayer _musicPlayer = AudioPlayer();
  final AudioPlayer _sfxPlayer = AudioPlayer();

  // Pre-generated sound effects
  late final Uint8List _paddleHitWav;
  late final Uint8List _blockBreakWav;
  late final Uint8List _wallBounceWav;
  late final Uint8List _loseLifeWav;
  late final Uint8List _gameOverWav;
  late final Uint8List _winWav;
  late final Uint8List _musicWav;

  GameAudio() {
    _paddleHitWav = _generateWav(440, 0.08);
    _blockBreakWav = _generateWav(660, 0.06);
    _wallBounceWav = _generateWav(220, 0.04);
    _loseLifeWav = _generateSweep(500, 200, 0.3);
    _gameOverWav = _generateMelody([
      (400, 0.2),
      (320, 0.2),
      (240, 0.4),
    ]);
    _winWav = _generateMelody([
      (523, 0.15),
      (659, 0.15),
      (784, 0.15),
      (1047, 0.3),
    ]);
    _musicWav = _generateBackgroundMusic();

    _musicPlayer.setReleaseMode(ReleaseMode.loop);
    _musicPlayer.setVolume(0.3);
  }

  void playPaddleHit() {
    _playSfx(_paddleHitWav);
  }

  void playBlockBreak() {
    _playSfx(_blockBreakWav);
  }

  void playWallBounce() {
    _playSfx(_wallBounceWav);
  }

  void playLoseLife() {
    _playSfx(_loseLifeWav);
  }

  void playGameOver() {
    stopMusic();
    _playSfx(_gameOverWav);
  }

  void playWin() {
    stopMusic();
    _playSfx(_winWav);
  }

  void startMusic() {
    _musicPlayer.play(BytesSource(_musicWav));
  }

  void stopMusic() {
    _musicPlayer.stop();
  }

  void _playSfx(Uint8List wav) {
    _sfxPlayer.play(BytesSource(wav));
  }

  void dispose() {
    _musicPlayer.dispose();
    _sfxPlayer.dispose();
  }

  // --- WAV generation ---

  static const int _sampleRate = 44100;

  /// Generate a simple sine wave tone as a WAV.
  Uint8List _generateWav(double frequency, double durationSec,
      {double volume = 0.5}) {
    final numSamples = (_sampleRate * durationSec).toInt();
    final samples = Int16List(numSamples);
    final maxAmplitude = (32767 * volume).toInt();

    for (int i = 0; i < numSamples; i++) {
      final t = i / _sampleRate;
      // Apply fade-in/fade-out envelope to avoid clicks
      double envelope = 1.0;
      final fadeLen = (numSamples * 0.1).toInt();
      if (i < fadeLen) {
        envelope = i / fadeLen;
      } else if (i > numSamples - fadeLen) {
        envelope = (numSamples - i) / fadeLen;
      }
      samples[i] =
          (sin(2 * pi * frequency * t) * maxAmplitude * envelope).toInt();
    }

    return _wavFromSamples(samples);
  }

  /// Generate a frequency sweep (for lose life sound).
  Uint8List _generateSweep(
      double startFreq, double endFreq, double durationSec,
      {double volume = 0.5}) {
    final numSamples = (_sampleRate * durationSec).toInt();
    final samples = Int16List(numSamples);
    final maxAmplitude = (32767 * volume).toInt();

    double phase = 0;
    for (int i = 0; i < numSamples; i++) {
      final t = i / numSamples;
      final freq = startFreq + (endFreq - startFreq) * t;

      // Fade out envelope
      double envelope = 1.0 - (t * 0.5);
      final fadeLen = (numSamples * 0.05).toInt();
      if (i < fadeLen) {
        envelope *= i / fadeLen;
      } else if (i > numSamples - fadeLen) {
        envelope *= (numSamples - i) / fadeLen;
      }

      phase += 2 * pi * freq / _sampleRate;
      samples[i] = (sin(phase) * maxAmplitude * envelope).toInt();
    }

    return _wavFromSamples(samples);
  }

  /// Generate a melody from a list of (frequency, duration) pairs.
  Uint8List _generateMelody(List<(double, double)> notes,
      {double volume = 0.5}) {
    final allSamples = <int>[];

    for (final (freq, dur) in notes) {
      final numSamples = (_sampleRate * dur).toInt();
      final maxAmplitude = (32767 * volume).toInt();

      for (int i = 0; i < numSamples; i++) {
        final t = i / _sampleRate;
        double envelope = 1.0;
        final fadeLen = (numSamples * 0.1).toInt().clamp(1, numSamples);
        if (i < fadeLen) {
          envelope = i / fadeLen;
        } else if (i > numSamples - fadeLen) {
          envelope = (numSamples - i) / fadeLen;
        }
        allSamples
            .add((sin(2 * pi * freq * t) * maxAmplitude * envelope).toInt());
      }
    }

    final samples = Int16List.fromList(allSamples);
    return _wavFromSamples(samples);
  }

  /// Generate a simple loopable background music track.
  Uint8List _generateBackgroundMusic() {
    // C major arpeggio pattern: C4-E4-G4-C5, repeated with variation
    const double c4 = 261.63;
    const double e4 = 329.63;
    const double g4 = 392.00;
    const double c5 = 523.25;
    const double a4 = 440.00;
    const double f4 = 349.23;
    const double d4 = 293.66;
    const double b4 = 493.88;

    // Two-bar melody pattern
    final notes = <(double, double)>[
      // Bar 1: C major arpeggio
      (c4, 0.2), (e4, 0.2), (g4, 0.2), (c5, 0.2),
      // Bar 2: descend
      (g4, 0.2), (e4, 0.2), (c4, 0.2), (d4, 0.2),
      // Bar 3: F major feel
      (f4, 0.2), (a4, 0.2), (c5, 0.2), (a4, 0.2),
      // Bar 4: G dominant resolve
      (g4, 0.2), (b4, 0.2), (d4, 0.2), (g4, 0.2),
    ];

    return _generateMelody(notes, volume: 0.25);
  }

  /// Wraps 16-bit PCM samples in a WAV container.
  Uint8List _wavFromSamples(Int16List samples) {
    final numSamples = samples.length;
    const numChannels = 1;
    const bitsPerSample = 16;
    const bytesPerSample = bitsPerSample ~/ 8;
    final dataSize = numSamples * numChannels * bytesPerSample;
    final fileSize = 36 + dataSize;

    final buffer = ByteData(44 + dataSize);

    // RIFF header
    buffer.setUint8(0, 0x52); // R
    buffer.setUint8(1, 0x49); // I
    buffer.setUint8(2, 0x46); // F
    buffer.setUint8(3, 0x46); // F
    buffer.setUint32(4, fileSize, Endian.little);
    buffer.setUint8(8, 0x57); // W
    buffer.setUint8(9, 0x41); // A
    buffer.setUint8(10, 0x56); // V
    buffer.setUint8(11, 0x45); // E

    // fmt chunk
    buffer.setUint8(12, 0x66); // f
    buffer.setUint8(13, 0x6D); // m
    buffer.setUint8(14, 0x74); // t
    buffer.setUint8(15, 0x20); // (space)
    buffer.setUint32(16, 16, Endian.little); // chunk size
    buffer.setUint16(20, 1, Endian.little); // PCM format
    buffer.setUint16(22, numChannels, Endian.little);
    buffer.setUint32(24, _sampleRate, Endian.little);
    buffer.setUint32(
        28, _sampleRate * numChannels * bytesPerSample, Endian.little);
    buffer.setUint16(32, numChannels * bytesPerSample, Endian.little);
    buffer.setUint16(34, bitsPerSample, Endian.little);

    // data chunk
    buffer.setUint8(36, 0x64); // d
    buffer.setUint8(37, 0x61); // a
    buffer.setUint8(38, 0x74); // t
    buffer.setUint8(39, 0x61); // a
    buffer.setUint32(40, dataSize, Endian.little);

    // Write samples
    for (int i = 0; i < numSamples; i++) {
      buffer.setInt16(44 + i * 2, samples[i], Endian.little);
    }

    return buffer.buffer.asUint8List();
  }
}
