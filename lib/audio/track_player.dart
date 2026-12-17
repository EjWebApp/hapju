import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import 'beat_engine.dart';
import 'wav.dart';

/// 재생할 트랙 하나. [start] 는 첫 샘플이 곡의 몇 초 지점인지.
typedef PlayPart = ({String id, Uint8List wav, double start, double gain});

/// 녹음 트랙들을 오디오 시계에 예약해 샘플 단위로 맞춰 함께 튼다.
class TrackPlayer {
  static final _soloud = SoLoud.instance;
  static int _serial = 0;

  var _ready = <({String id, AudioSource source, double start, double gain})>[];
  var _playing = <String, SoundHandle>{};
  var _sources = <AudioSource>[];
  double _from = 0;
  double _at = 0;
  double _end = 0;
  int _run = 0;

  bool get playing => _playing.isNotEmpty;

  /// 오디오 시각 [clock] 에 들려야 할 곡 위치(초)
  double positionAt(double clock) => _from + clock - _at;

  /// 마지막 트랙이 끝나는 곡 위치(초)
  double get end => _end;

  /// 곡의 [from] 초부터 틀 수 있게 준비한다. 그 사이 [stop] 했으면 false.
  Future<bool> prepare(List<PlayPart> parts, double from) async {
    final run = ++_run;
    if (!await BeatEngine.prepare() || run != _run) return false;
    final ready =
        <({String id, AudioSource source, double start, double gain})>[];
    var end = from;
    for (final p in parts) {
      try {
        var wav = p.wav, start = p.start;
        if (start < from) {
          final rest = skipStart(decodeWav(wav), from - start);
          if (rest.samples.isEmpty) continue;
          wav = encodeWav(rest);
          start = from;
        }
        final source = await _soloud.loadMem('track-${_serial++}.wav', wav);
        ready.add((id: p.id, source: source, start: start, gain: p.gain));
        end = max(end, start + (wav.length - 44) / 2 / _rateOf(wav));
      } catch (e) {
        debugPrint('트랙을 준비하지 못했습니다: $e');
      }
    }
    if (run != _run) {
      _dispose([for (final r in ready) r.source]);
      return false;
    }
    _dispose([for (final r in _ready) r.source]);
    _ready = ready;
    _from = from;
    _end = end;
    return true;
  }

  static int _rateOf(Uint8List wav) =>
      ByteData.sublistView(wav).getUint32(24, Endian.little);

  /// 준비한 위치가 오디오 시각 [at] 에 들리도록 예약한다. 듣던 것은 멈춘다.
  void play(double at) {
    final oldHandles = _playing.values.toList(), oldSources = _sources;
    _playing = {};
    _sources = [for (final r in _ready) r.source];
    _at = at;
    for (final r in _ready) {
      try {
        _playing[r.id] = _soloud.playScheduled(
          r.source,
          Duration(microseconds: ((at + r.start - _from) * 1e6).round()),
          volume: r.gain,
        );
      } catch (e) {
        debugPrint('트랙을 틀지 못했습니다: $e');
      }
    }
    _ready = [];
    for (final h in oldHandles) {
      _stopHandle(h);
    }
    _dispose(oldSources);
  }

  void setGain(String id, double gain) {
    final h = _playing[id];
    if (h == null) return;
    try {
      _soloud.setVolume(h, gain);
    } catch (_) {}
  }

  void stop() {
    _run++;
    for (final h in _playing.values) {
      _stopHandle(h);
    }
    _dispose([..._sources, for (final r in _ready) r.source]);
    _playing = {};
    _sources = [];
    _ready = [];
  }

  static void _stopHandle(SoundHandle h) {
    try {
      unawaited(_soloud.stop(h).catchError((_) {}));
    } catch (_) {}
  }

  static void _dispose(List<AudioSource> sources) {
    for (final s in sources) {
      try {
        unawaited(_soloud.disposeSource(s).catchError((_) {}));
      } catch (_) {}
    }
  }
}
