import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

class GameAudio {
  final AudioPlayer _musicPlayer = AudioPlayer();
  final List<AudioPlayer> _sfxPool = [];
  int _sfxIndex = 0;
  static const int _poolSize = 6;

  final Map<String, String> _filePaths = {};
  bool _ready = false;

  GameAudio() {
    for (int i = 0; i < _poolSize; i++) {
      _sfxPool.add(AudioPlayer());
    }
    _musicPlayer.setReleaseMode(ReleaseMode.loop);
    _musicPlayer.setVolume(0.5);
  }

  Future<void> init() async {
    final dir = await getTemporaryDirectory();
    final audioDir = Directory('${dir.path}/game_audio');
    if (!audioDir.existsSync()) {
      audioDir.createSync(recursive: true);
    }

    await Future.wait([
      _writeWav(audioDir, 'paddle_hit', _crystal(1200, 0.18)),
      _writeWav(audioDir, 'block_break', _crystal(2400, 0.14)),
      _writeWav(audioDir, 'wall_bounce', _crystal(800, 0.10)),
      _writeWav(audioDir, 'lose_life', _crystalSweep(1600, 400, 0.45)),
      _writeWav(audioDir, 'game_over', _crystalMelody([
        (1047, 0.25),
        (784, 0.25),
        (523, 0.5),
      ])),
      _writeWav(audioDir, 'win', _crystalMelody([
        (1047, 0.15),
        (1319, 0.15),
        (1568, 0.15),
        (2093, 0.4),
      ])),
      _writeWav(audioDir, 'music', _generateMoonlightSonata()),
    ]);

    _ready = true;
  }

  Future<void> _writeWav(Directory dir, String name, Uint8List data) async {
    final path = '${dir.path}/$name.wav';
    await File(path).writeAsBytes(data);
    _filePaths[name] = path;
  }

  void playPaddleHit() => _playSfx('paddle_hit');
  void playBlockBreak() => _playSfx('block_break');
  void playWallBounce() => _playSfx('wall_bounce');
  void playLoseLife() => _playSfx('lose_life');

  void playGameOver() {
    stopMusic();
    _playSfx('game_over');
  }

  void playWin() {
    stopMusic();
    _playSfx('win');
  }

  void startMusic() {
    if (!_ready) return;
    final path = _filePaths['music'];
    if (path != null) {
      _musicPlayer.play(DeviceFileSource(path));
    }
  }

  void stopMusic() {
    _musicPlayer.stop();
  }

  void _playSfx(String name) {
    if (!_ready) return;
    final path = _filePaths[name];
    if (path == null) return;
    final player = _sfxPool[_sfxIndex % _poolSize];
    _sfxIndex++;
    player.play(DeviceFileSource(path));
  }

  void dispose() {
    _musicPlayer.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
  }

  // ========================================================
  //  Piano synthesis
  // ========================================================

  static const int _sampleRate = 44100;

  /// Digital piano timbre: 6 harmonics with frequency-dependent decay.
  double _pianoSample(double freq, double t, double noteAge,
      {double volume = 1.0}) {
    // 5ms attack to avoid clicks
    double attack = noteAge < 0.005 ? noteAge / 0.005 : 1.0;
    // Multi-stage decay: fast hammer + slow string sustain
    double decay = 0.35 * exp(-noteAge * 14.0) + 0.65 * exp(-noteAge * 2.2);

    // Harmonics (higher partials decay faster, like a real piano string)
    double sample = sin(2 * pi * freq * t) * 1.00 * exp(-noteAge * 1.5) +
        sin(2 * pi * freq * 2.0 * t) * 0.50 * exp(-noteAge * 2.8) +
        sin(2 * pi * freq * 3.0 * t) * 0.28 * exp(-noteAge * 4.5) +
        sin(2 * pi * freq * 4.0 * t) * 0.14 * exp(-noteAge * 7.0) +
        sin(2 * pi * freq * 5.0 * t) * 0.07 * exp(-noteAge * 9.0) +
        sin(2 * pi * freq * 6.0 * t) * 0.03 * exp(-noteAge * 12.0);

    return sample / 2.02 * attack * decay * volume;
  }

  // ========================================================
  //  Moonlight Sonata — 1st Movement (Op.27 No.2)
  //  Adagio sostenuto, C# minor
  //  3-layer stereo: bass (L), arpeggios (center-R), melody (R)
  // ========================================================

  Uint8List _generateMoonlightSonata() {
    // ---- Equal temperament note frequencies (Hz) ----
    const double cs1 = 34.65;
    const double cs2 = 69.30;
    const double e2 = 82.41;
    const double fs2 = 92.50;
    const double gs2 = 103.83;
    const double a2 = 110.00;
    const double b2 = 123.47;
    const double cs3 = 138.59;
    const double e3 = 164.81;
    const double fs3 = 185.00;
    const double gs3 = 207.65;
    const double a3 = 220.00;
    const double b3 = 246.94;
    const double bs3 = 261.63; // B#3 = C4 enharmonic
    const double cs4 = 277.18;
    const double d4 = 293.66;
    const double ds4 = 311.13;
    const double e4 = 329.63;
    const double fs4 = 369.99;
    const double gs4 = 415.30;
    const double a4 = 440.00;
    const double b4 = 493.88;
    const double cs5 = 554.37;

    // ---- Tempo ----
    const double bpm = 56.0; // Adagio sostenuto
    const double beat = 60.0 / bpm;
    const double tripletDur = beat / 3.0;

    // ---- Measure definitions ----
    // bass: sustained bass notes for the measure
    // arp: 4 triplet groups (one per beat), each (bottom, middle, top)
    // mel: melody notes as (frequency, startBeat, durationInBeats)
    final measures = <({
      List<double> bass,
      List<(double, double, double)> arp,
      List<(double, double, double)> mel,
    })>[
      // ============ OPENING: C#m, pp (mm. 1-5) ============

      // m1: C#m — the iconic opening, pure triplet arpeggios
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [],
      ),
      // m2: C#m — continued
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [],
      ),
      // m3: C#m — sustained, building tension
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [],
      ),
      // m4: C#m — melody G#4 enters on beat 3
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(gs4, 2.0, 2.0)],
      ),
      // m5: C#m — melody G#4 sustained whole note
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(gs4, 0.0, 4.0)],
      ),

      // ============ FIRST PHRASE (mm. 6-10) ============

      // m6: bass moves to B — melody A4, ornamental motion
      (
        bass: [b2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(a4, 0.0, 2.0), (gs4, 2.0, 2.0)],
      ),
      // m7: A major (VI) — warm harmonic shift
      (
        bass: [a2, a3],
        arp: [(a3, cs4, e4), (a3, cs4, e4), (a3, cs4, e4), (a3, cs4, e4)],
        mel: [(a4, 0.0, 4.0)],
      ),
      // m8: F#m (iv) — melody descends
      (
        bass: [fs2, fs3],
        arp: [(a3, d4, fs4), (a3, d4, fs4), (a3, d4, fs4), (a3, d4, fs4)],
        mel: [(fs4, 0.0, 2.0), (e4, 2.0, 2.0)],
      ),
      // m9: G#7 (V7) — dominant tension, melody D#4
      (
        bass: [gs2, gs3],
        arp: [(gs3, bs3, e4), (gs3, bs3, e4), (gs3, bs3, e4), (gs3, bs3, e4)],
        mel: [(e4, 0.0, 2.0), (ds4, 2.0, 2.0)],
      ),
      // m10: C#m (i) — resolution, melody to C#4
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(cs4, 0.0, 2.0), (e4, 2.0, 2.0)],
      ),

      // ============ SECOND PHRASE (mm. 11-15) ============

      // m11: C#m/E (i6) — bass on E, melody rises
      (
        bass: [e2, e3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(gs4, 0.0, 4.0)],
      ),
      // m12: A (VI) — brighter, melody A4
      (
        bass: [a2, a3],
        arp: [(a3, cs4, e4), (a3, cs4, e4), (a3, cs4, e4), (a3, cs4, e4)],
        mel: [(a4, 0.0, 2.0), (gs4, 2.0, 2.0)],
      ),
      // m13: D (bII Neapolitan approach) — rich harmonic color
      (
        bass: [fs2, fs3],
        arp: [(a3, d4, fs4), (a3, d4, fs4), (a3, d4, fs4), (a3, d4, fs4)],
        mel: [(fs4, 0.0, 4.0)],
      ),
      // m14: G#7 (V7) — building to resolution
      (
        bass: [gs2, gs3],
        arp: [
          (gs3, bs3, ds4),
          (gs3, bs3, ds4),
          (gs3, bs3, ds4),
          (gs3, bs3, e4),
        ],
        mel: [(ds4, 0.0, 3.0), (e4, 3.0, 1.0)],
      ),
      // m15: C#m (i) — arrival, melody ascending
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(e4, 0.0, 1.0), (fs4, 1.0, 1.0), (gs4, 2.0, 2.0)],
      ),

      // ============ DEVELOPMENT / SECOND THEME (mm. 16-21) ============

      // m16: E major (III) — relative major, brightness
      (
        bass: [e2, e3],
        arp: [(gs3, b3, e4), (gs3, b3, e4), (gs3, b3, e4), (gs3, b3, e4)],
        mel: [(b4, 0.0, 4.0)],
      ),
      // m17: A major (VI) — soaring melody
      (
        bass: [a2, a3],
        arp: [(a3, cs4, e4), (a3, cs4, e4), (a3, cs4, e4), (a3, cs4, e4)],
        mel: [(cs5, 0.0, 2.0), (b4, 2.0, 2.0)],
      ),
      // m18: F#m (iv) — melody descends
      (
        bass: [fs2, fs3],
        arp: [(fs3, a3, cs4), (fs3, a3, cs4), (fs3, a3, d4), (fs3, a3, d4)],
        mel: [(a4, 0.0, 2.0), (gs4, 2.0, 2.0)],
      ),
      // m19: B (♭VII or V/V) — harmonic tension
      (
        bass: [b2, b3],
        arp: [(fs3, b3, ds4), (fs3, b3, ds4), (fs3, b3, ds4), (fs3, b3, ds4)],
        mel: [(ds4, 0.0, 2.0), (e4, 2.0, 2.0)],
      ),
      // m20: E major (III) — second theme continues
      (
        bass: [e2, e3],
        arp: [(gs3, b3, e4), (gs3, b3, e4), (gs3, b3, e4), (gs3, b3, e4)],
        mel: [(gs4, 0.0, 2.0), (b4, 2.0, 2.0)],
      ),
      // m21: G#7 (V7) — preparing return
      (
        bass: [gs2, gs3],
        arp: [(gs3, bs3, e4), (gs3, bs3, e4), (gs3, bs3, e4), (gs3, bs3, e4)],
        mel: [(gs4, 0.0, 2.0), (fs4, 2.0, 2.0)],
      ),

      // ============ RETURN AND CLOSE (mm. 22-28) ============

      // m22: C#m (i) — return of opening theme
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(e4, 0.0, 4.0)],
      ),
      // m23: C#m — melody rises again
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(gs4, 0.0, 2.0), (a4, 2.0, 2.0)],
      ),
      // m24: F#m (iv) — penultimate phrase
      (
        bass: [fs2, fs3],
        arp: [(fs3, a3, cs4), (fs3, a3, cs4), (fs3, a3, cs4), (fs3, a3, cs4)],
        mel: [(a4, 0.0, 2.0), (gs4, 2.0, 2.0)],
      ),
      // m25: G# (V) — dominant
      (
        bass: [gs2, gs3],
        arp: [
          (gs3, bs3, e4),
          (gs3, bs3, e4),
          (gs3, bs3, ds4),
          (gs3, bs3, ds4),
        ],
        mel: [(gs4, 0.0, 2.0), (fs4, 2.0, 2.0)],
      ),
      // m26: C#m (i) — resolution melody descends
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(e4, 0.0, 1.0), (ds4, 1.0, 1.0), (cs4, 2.0, 2.0)],
      ),
      // m27: C#m — quiet close, bass descends to low octave
      (
        bass: [cs2, cs3],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(cs4, 0.0, 4.0)],
      ),
      // m28: Final C#m — ppp, very low bass
      (
        bass: [cs1, cs2],
        arp: [(gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4), (gs3, cs4, e4)],
        mel: [(e4, 0.0, 4.0)],
      ),
    ];

    // ---- Synthesis ----
    final samplesPerMeasure = (_sampleRate * beat * 4).toInt();
    final totalFrames = samplesPerMeasure * measures.length;
    final stereo = Int16List(totalFrames * 2);

    for (int m = 0; m < measures.length; m++) {
      final measure = measures[m];
      final mOffset = m * samplesPerMeasure;

      for (int i = 0; i < samplesPerMeasure; i++) {
        final globalT = (mOffset + i) / _sampleRate;
        final localT = i / _sampleRate;

        // Layer 1: Bass (sustained, mostly left channel)
        double bassVal = 0;
        for (final freq in measure.bass) {
          bassVal += _pianoSample(freq, globalT, localT, volume: 0.45);
        }

        // Layer 2: Triplet arpeggios (center-right)
        final tripletIdx =
            (i / (_sampleRate * tripletDur)).floor().clamp(0, 11);
        final groupIdx = (tripletIdx ~/ 3).clamp(0, 3);
        final noteInGroup = tripletIdx % 3;
        final group = measure.arp[groupIdx];
        final arpFreq = switch (noteInGroup) {
          0 => group.$1,
          1 => group.$2,
          _ => group.$3,
        };
        final noteStartSample =
            (tripletIdx * _sampleRate * tripletDur).toInt();
        final arpAge = max(0.0, (i - noteStartSample) / _sampleRate);
        final arpVal = _pianoSample(arpFreq, globalT, arpAge, volume: 0.38);

        // Layer 3: Melody (sustained, mostly right channel)
        double melVal = 0;
        for (final (freq, startBeat, durBeats) in measure.mel) {
          final melStart = startBeat * beat;
          final melEnd = (startBeat + durBeats) * beat;
          if (localT >= melStart && localT < melEnd) {
            final melAge = localT - melStart;
            melVal += _pianoSample(freq, globalT, melAge, volume: 0.50);
          }
        }

        // Stereo mix (piano perspective: bass left, treble right)
        const vol = 0.42;
        final left = (bassVal * 0.75 + arpVal * 0.35 + melVal * 0.35) * vol;
        final right = (bassVal * 0.25 + arpVal * 0.65 + melVal * 0.65) * vol;

        stereo[(mOffset + i) * 2] =
            (left * 32767).toInt().clamp(-32767, 32767);
        stereo[(mOffset + i) * 2 + 1] =
            (right * 32767).toInt().clamp(-32767, 32767);
      }
    }

    return _wavFromStereoSamples(stereo, totalFrames);
  }

  // ========================================================
  //  Crystal SFX synthesis (for game sound effects)
  // ========================================================

  Uint8List _crystal(double freq, double durationSec, {double volume = 0.6}) {
    final numSamples = (_sampleRate * durationSec).toInt();
    final samples = Int16List(numSamples);
    final maxAmp = (32767 * volume).toInt();

    for (int i = 0; i < numSamples; i++) {
      final t = i / _sampleRate;
      final attackLen = (_sampleRate * 0.001).toInt();
      double attack = i < attackLen ? i / attackLen : 1.0;
      double decay = exp(-t * 15.0);

      double sample = sin(2 * pi * freq * t) * 1.0 +
          sin(2 * pi * freq * 2.0 * t) * 0.5 +
          sin(2 * pi * freq * 2.997 * t) * 0.25 +
          sin(2 * pi * freq * 5.01 * t) * 0.15 +
          sin(2 * pi * freq * 7.98 * t) * 0.08;

      samples[i] = (sample / 1.98 * maxAmp * attack * decay)
          .toInt()
          .clamp(-32767, 32767);
    }
    return _wavFromSamples(samples);
  }

  Uint8List _crystalSweep(
      double startFreq, double endFreq, double durationSec,
      {double volume = 0.6}) {
    final numSamples = (_sampleRate * durationSec).toInt();
    final samples = Int16List(numSamples);
    final maxAmp = (32767 * volume).toInt();

    double phase1 = 0, phase2 = 0, phase3 = 0;
    for (int i = 0; i < numSamples; i++) {
      final t = i / _sampleRate;
      final progress = i / numSamples;
      final freq = startFreq + (endFreq - startFreq) * progress;

      double decay = exp(-t * 5.0);
      final attackLen = (_sampleRate * 0.001).toInt();
      double attack = i < attackLen ? i / attackLen : 1.0;

      phase1 += 2 * pi * freq / _sampleRate;
      phase2 += 2 * pi * freq * 2.0 / _sampleRate;
      phase3 += 2 * pi * freq * 3.01 / _sampleRate;

      double sample =
          sin(phase1) * 1.0 + sin(phase2) * 0.4 + sin(phase3) * 0.2;

      samples[i] = (sample / 1.6 * maxAmp * attack * decay)
          .toInt()
          .clamp(-32767, 32767);
    }
    return _wavFromSamples(samples);
  }

  Uint8List _crystalMelody(List<(double, double)> notes,
      {double volume = 0.6}) {
    final allSamples = <int>[];
    for (final (freq, dur) in notes) {
      final numSamples = (_sampleRate * dur).toInt();
      final maxAmp = (32767 * volume).toInt();
      for (int i = 0; i < numSamples; i++) {
        final t = i / _sampleRate;
        final attackLen = (_sampleRate * 0.001).toInt();
        double attack = i < attackLen ? i / attackLen : 1.0;
        double decay = exp(-t * 10.0);
        double sample = sin(2 * pi * freq * t) * 1.0 +
            sin(2 * pi * freq * 2.0 * t) * 0.5 +
            sin(2 * pi * freq * 2.997 * t) * 0.25 +
            sin(2 * pi * freq * 5.01 * t) * 0.12;
        allSamples.add((sample / 1.87 * maxAmp * attack * decay)
            .toInt()
            .clamp(-32767, 32767));
      }
    }
    return _wavFromSamples(Int16List.fromList(allSamples));
  }

  // ========================================================
  //  WAV encoding
  // ========================================================

  Uint8List _wavFromSamples(Int16List samples) {
    return _buildWav(samples, 1, samples.length);
  }

  Uint8List _wavFromStereoSamples(
      Int16List interleavedSamples, int numFrames) {
    return _buildWav(interleavedSamples, 2, numFrames);
  }

  Uint8List _buildWav(Int16List samples, int numChannels, int numFrames) {
    const bitsPerSample = 16;
    const bytesPerSample = bitsPerSample ~/ 8;
    final dataSize = numFrames * numChannels * bytesPerSample;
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
    buffer.setUint32(16, 16, Endian.little);
    buffer.setUint16(20, 1, Endian.little); // PCM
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

    for (int i = 0; i < samples.length; i++) {
      buffer.setInt16(44 + i * 2, samples[i], Endian.little);
    }

    return buffer.buffer.asUint8List();
  }
}
