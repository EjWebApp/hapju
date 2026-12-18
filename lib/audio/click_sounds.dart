import 'dart:math';
import 'dart:typed_data';

import '../models/models.dart';

/// 클릭음을 계산으로 만든다 (소리 파일 없음). 44.1kHz 16bit 모노 WAV.
class ClickSounds {
  ClickSounds._();

  static const rate = 44100;

  /// 첫 박은 나머지 박과 같은 소리이고 크기만 3.5배(약 11dB) 크다.
  static const accentPeak = 0.98;
  static const normalPeak = 0.28;

  /// 소리를 얼마나 꽉 채울지. 클수록 최대 크기는 같아도 더 크게 들린다.
  static const _drive = 3.0;

  static Uint8List wav(ClickSound sound, {required bool accent}) {
    switch (sound) {
      case ClickSound.woodblock:
        return _render(0.12, _wood(1000), accent);
      case ClickSound.beep:
        return _render(0.1, _beep(1047), accent);
      case ClickSound.hihat:
        return _render(0.1, _hat(40), accent);
    }
  }

  /// 소리 없는 1초. 오디오 장치를 미리 깨워 두는 데 쓴다.
  static Uint8List silence() => _encode(Float64List(rate));

  static double Function(double) _wood(double f) => (t) =>
      (sin(2 * pi * f * t) + 0.5 * sin(2 * pi * f * 2.42 * t) * exp(-60 * t)) *
      exp(-35 * t);

  static double Function(double) _beep(double f) => (t) {
        // 배음 세 개만 더한 부드러운 사각파
        final w = 2 * pi * f * t;
        return (sin(w) + sin(3 * w) / 3 + sin(5 * w) / 5) * exp(-30 * t);
      };

  static double Function(double) _hat(double decay) {
    final random = Random(7);
    var previous = 0.0;
    return (t) {
      final noise = random.nextDouble() * 2 - 1;
      final high = noise - previous; // 낮은 소리를 걸러 낸다
      previous = noise;
      return high * exp(-decay * t);
    };
  }

  static Uint8List _render(
      double seconds, double Function(double t) wave, bool accent) {
    final n = (seconds * rate).round();
    final samples = Float64List(n);
    var peak = 0.0;
    for (var i = 0; i < n; i++) {
      final t = i / rate;
      final attack = min(1.0, t / 0.001);
      final release = min(1.0, (seconds - t) / 0.005);
      samples[i] = wave(t) * attack * release;
      peak = max(peak, samples[i].abs());
    }
    // 큰 부분은 눌러 작은 부분과 가깝게 만들어 전체가 크게 들리게 한다.
    // 첫 박과 나머지 박은 같은 모양을 쓰고 크기만 다르다.
    final level = accent ? accentPeak : normalPeak;
    final norm = _tanh(_drive);
    for (var i = 0; i < n; i++) {
      samples[i] = _tanh(_drive * samples[i] / peak) / norm * level;
    }
    return _encode(samples);
  }

  static double _tanh(double x) {
    final e = exp(2 * x);
    return (e - 1) / (e + 1);
  }

  static Uint8List _encode(Float64List samples) {
    final bytes = ByteData(44 + samples.length * 2);
    void tag(int at, String s) {
      for (var i = 0; i < 4; i++) {
        bytes.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    tag(0, 'RIFF');
    bytes.setUint32(4, 36 + samples.length * 2, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    bytes.setUint32(16, 16, Endian.little);
    bytes.setUint16(20, 1, Endian.little);
    bytes.setUint16(22, 1, Endian.little);
    bytes.setUint32(24, rate, Endian.little);
    bytes.setUint32(28, rate * 2, Endian.little);
    bytes.setUint16(32, 2, Endian.little);
    bytes.setUint16(34, 16, Endian.little);
    tag(36, 'data');
    bytes.setUint32(40, samples.length * 2, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      bytes.setInt16(44 + i * 2, (samples[i] * 32767).round(), Endian.little);
    }
    return bytes.buffer.asUint8List();
  }
}
