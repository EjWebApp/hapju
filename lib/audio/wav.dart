import 'dart:math';
import 'dart:typed_data';

/// 모노 16bit 소리
class Pcm {
  const Pcm(this.samples, this.rate);
  final Int16List samples;
  final int rate;

  double get seconds => samples.length / rate;
}

/// 모노 16bit WAV 파일로 만든다 (기존 웹과 같은 형식)
Uint8List encodeWav(Pcm pcm) {
  final n = pcm.samples.length;
  final out = Uint8List(44 + n * 2);
  final v = ByteData.sublistView(out);
  void tag(int at, String s) => out.setAll(at, s.codeUnits);
  tag(0, 'RIFF');
  v.setUint32(4, 36 + n * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  v.setUint32(16, 16, Endian.little);
  v.setUint16(20, 1, Endian.little);
  v.setUint16(22, 1, Endian.little);
  v.setUint32(24, pcm.rate, Endian.little);
  v.setUint32(28, pcm.rate * 2, Endian.little);
  v.setUint16(32, 2, Endian.little);
  v.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  v.setUint32(40, n * 2, Endian.little);
  // 안드로이드·iOS 는 모두 리틀 엔디언이라 그대로 복사해도 된다.
  Int16List.sublistView(out, 44).setAll(0, pcm.samples);
  return out;
}

/// 16bit PCM WAV 를 읽는다. 스테레오면 모노로 합친다.
Pcm decodeWav(Uint8List bytes) {
  final v = ByteData.sublistView(bytes);
  String tag(int at) => String.fromCharCodes(bytes, at, at + 4);
  if (bytes.length < 12 || tag(0) != 'RIFF' || tag(8) != 'WAVE') {
    throw const FormatException('WAV 파일이 아님');
  }
  var channels = 1, rate = 0, bits = 0;
  for (var at = 12; at + 8 <= bytes.length;) {
    final size = v.getUint32(at + 4, Endian.little), body = at + 8;
    if (tag(at) == 'fmt ') {
      channels = v.getUint16(body + 2, Endian.little);
      rate = v.getUint32(body + 4, Endian.little);
      bits = v.getUint16(body + 14, Endian.little);
    } else if (tag(at) == 'data') {
      if (bits != 16 || rate == 0 || channels == 0) break;
      final end = min(body + size, bytes.length);
      final frames = (end - body) ~/ (2 * channels);
      final out = Int16List(frames);
      for (var i = 0; i < frames; i++) {
        var sum = 0;
        for (var c = 0; c < channels; c++) {
          sum += v.getInt16(body + (i * channels + c) * 2, Endian.little);
        }
        out[i] = sum ~/ channels;
      }
      return Pcm(out, rate);
    }
    at = body + size + (size & 1);
  }
  throw const FormatException('지원하지 않는 WAV 형식');
}

/// 앞의 [skipSec] 초를 잘라 낸다.
Pcm skipStart(Pcm p, double skipSec) {
  final from = (skipSec * p.rate).round().clamp(0, p.samples.length);
  return from == 0 ? p : Pcm(Int16List.sublistView(p.samples, from), p.rate);
}

/// 작게 녹음된 소리를 키운다. 가장 큰 소리가 [peak] 에 닿게 하되
/// 잡음이 너무 커지지 않게 [maxGain] 배까지만. 충분히 크면 그대로 둔다.
Pcm louder(Pcm p, {double peak = 0.9, double maxGain = 8}) {
  var top = 0;
  for (final v in p.samples) {
    final a = v.abs();
    if (a > top) top = a;
  }
  if (top == 0) return p;
  final gain = min(maxGain, peak * 32767 / top);
  if (gain < 1.1) return p;
  final out = Int16List(p.samples.length);
  for (var i = 0; i < out.length; i++) {
    out[i] = (p.samples[i] * gain).round().clamp(-32768, 32767);
  }
  return Pcm(out, p.rate);
}

/// 합칠 트랙 하나. [start] 는 첫 샘플이 곡의 몇 초 지점인지.
/// 리버브 세기. 재생(SoLoud Freeverb 의 wet)과 공유 파일이 같은 값을 쓴다.
const reverbWet = 0.3;

/// 공유 파일에서 리버브 꼬리를 남길 길이(초)
const reverbTailSec = 2.0;

/// SoLoud 의 Freeverb 를 모노 입력 그대로 옮긴 것. 재생할 때와 같은 소리가 나도록
/// 기본값(방 크기 0.5, 감쇠 0.5, 폭 1)과 같은 지연 길이를 쓴다.
/// [x] 는 -1~1 소리. 꼬리만큼 늘어난 결과를 돌려준다.
Float32List freeverb(Float32List x,
    {double wet = reverbWet, int tailSamples = 0}) {
  const combs = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617];
  const allpasses = [556, 441, 341, 225];
  const spread = 23, fixedGain = 0.015, allpassFeedback = 0.5;
  const roomSize = 0.5, damp = 0.5;
  const feedback = roomSize * 0.28 + 0.7;
  const damp1 = damp * 0.4, damp2 = 1 - damp1;
  final wet1 = wet * 3, dry = 1 - wet;

  // 0..7: 왼쪽, 8..15: 오른쪽 (오른쪽은 조금 길다)
  final cBuf = [
    for (final n in combs) Float32List(n),
    for (final n in combs) Float32List(n + spread),
  ];
  final cIdx = List.filled(16, 0), cStore = List.filled(16, 0.0);
  final aBuf = [
    for (final n in allpasses) Float32List(n),
    for (final n in allpasses) Float32List(n + spread),
  ];
  final aIdx = List.filled(8, 0);

  final n = x.length + tailSamples;
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    final inp = i < x.length ? x[i] : 0.0;
    final input = (inp + inp) * fixedGain;
    var l = 0.0, r = 0.0;
    for (var c = 0; c < 16; c++) {
      final buf = cBuf[c], k = cIdx[c];
      final o = buf[k];
      cStore[c] = o * damp2 + cStore[c] * damp1;
      buf[k] = input + cStore[c] * feedback;
      cIdx[c] = k + 1 >= buf.length ? 0 : k + 1;
      if (c < 8) {
        l += o;
      } else {
        r += o;
      }
    }
    for (var a = 0; a < 8; a++) {
      final buf = aBuf[a], k = aIdx[a];
      final b = buf[k];
      final v = a < 4 ? l : r;
      buf[k] = v + b * allpassFeedback;
      aIdx[a] = k + 1 >= buf.length ? 0 : k + 1;
      if (a < 4) {
        l = -v + b;
      } else {
        r = -v + b;
      }
    }
    out[i] = 0.5 * ((l * wet1 + inp * dry) + (r * wet1 + inp * dry));
  }
  return out;
}

typedef MixPart = ({Uint8List wav, double start, double gain, bool reverb});

/// 트랙들을 곡 시간에 맞춰 한 줄로 더해 WAV 로 만든다. 리버브를 켠 트랙은 재생할 때와
/// 같은 리버브를 넣는다. 넘치면 전체를 줄인다. 합칠 게 없으면 null.
Uint8List? mixdown(List<MixPart> parts) {
  final use = <({Float32List data, int rate, double start, double gain})>[];
  for (final p in parts) {
    if (p.gain <= 0) continue;
    final pcm = decodeWav(p.wav);
    if (pcm.samples.isEmpty) continue;
    var data = Float32List(pcm.samples.length);
    for (var i = 0; i < data.length; i++) {
      data[i] = pcm.samples[i] / 32768;
    }
    if (p.reverb) {
      data = freeverb(data,
          tailSamples: (reverbTailSec * pcm.rate).round());
    }
    use.add((data: data, rate: pcm.rate, start: p.start, gain: p.gain));
  }
  if (use.isEmpty) return null;
  final rate = use.map((p) => p.rate).reduce(max);
  final start = use.map((p) => p.start).reduce(min);
  final length = use
      .map((p) =>
          ((p.start - start + p.data.length / p.rate) * rate).ceil() + 1)
      .reduce(max);
  final sum = Float32List(length);
  for (final p in use) {
    final s = p.data, at = ((p.start - start) * rate).round();
    final step = p.rate / rate;
    final n = (s.length / step).floor();
    for (var i = 0; i < n && at + i < length; i++) {
      // 샘플레이트가 다르면 사이 값을 이어서 맞춘다.
      final x = i * step, k = x.floor(), f = x - k;
      final a = s[k], b = k + 1 < s.length ? s[k + 1] : a;
      sum[at + i] += (a + (b - a) * f) * p.gain;
    }
  }
  var peak = 0.0;
  for (final x in sum) {
    peak = max(peak, x.abs());
  }
  final scale = peak > 0.98 ? 0.98 / peak : 1.0;
  final out = Int16List(length);
  for (var i = 0; i < length; i++) {
    out[i] = (sum[i] * scale * 32767).round();
  }
  return encodeWav(Pcm(out, rate));
}

/// 재생 중에 모은 (시각, 영상 위치)로 "영상 위치 - 시각"을 구한다.
/// 모자라거나 들쭉날쭉해서 (버퍼링, 광고) 믿을 수 없으면 null.
/// 위치는 늦게 전달되는 일이 많아 위쪽(75%) 값을 쓴다 (기존 웹과 같은 방식).
double? videoOffset(List<({double at, double pos})> video) {
  if (video.length < 5) return null;
  final d = [for (final p in video) p.pos - p.at]..sort();
  final low = d[(d.length * 0.25).floor()], high = d[(d.length * 0.75).floor()];
  return high - low < 0.15 ? high : null;
}

/// 녹음 첫 샘플이 곡의 몇 초 지점인지.
///
/// [from] 재생을 시작한 곡 위치 · [songAt] 그 위치가 나와야 했던 시각
/// · [recAt] 첫 샘플의 시각 · [latencySec] 소리가 나가고 들어오는 지연
/// · [measured] 영상으로 재어 본 값 ([videoOffset]). 없으면 예정대로 나왔다고 본다.
double songStartOf({
  required double from,
  required double songAt,
  required double recAt,
  required double latencySec,
  double? measured,
}) =>
    (measured ?? from - songAt) + recAt - latencySec;
