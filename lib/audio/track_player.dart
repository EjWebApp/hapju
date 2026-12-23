import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import 'beat_engine.dart';
import 'wav.dart';

/// 재생할 트랙 하나. [start] 는 첫 샘플이 곡의 몇 초 지점인지.
typedef PlayPart = ({
  String id,
  Uint8List wav,
  double start,
  double gain,
  bool reverb,
});

typedef _Ready = ({
  String id,
  AudioSource source,
  double start,
  double gain,
  bool reverb,
});

/// 녹음 트랙들을 오디오 시계에 예약해 샘플 단위로 맞춰 함께 튼다.
class TrackPlayer {
  static final _soloud = SoLoud.instance;
  static int _serial = 0;

  var _ready = <_Ready>[];
  var _playing = <String, ({AudioSource source, SoundHandle handle})>{};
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
    final ready = <_Ready>[];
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
        // 리버브는 트랙마다 늘 켜 두고 세기(wet)로 켜고 끈다. 재생 중에도 바로 바뀐다.
        try {
          source.filters.freeverbFilter.activate();
        } catch (e) {
          debugPrint('리버브를 준비하지 못했습니다: $e');
        }
        ready.add((
          id: p.id,
          source: source,
          start: start,
          gain: p.gain,
          reverb: p.reverb,
        ));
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
    final oldHandles = [for (final p in _playing.values) p.handle],
        oldSources = _sources;
    _playing = {};
    _sources = [for (final r in _ready) r.source];
    _at = at;
    for (final r in _ready) {
      try {
        final h = _soloud.playScheduled(
          r.source,
          Duration(microseconds: ((at + r.start - _from) * 1e6).round()),
          volume: r.gain,
        );
        _playing[r.id] = (source: r.source, handle: h);
        _setWet(r.source, h, r.reverb);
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
    final p = _playing[id];
    if (p == null) return;
    try {
      _soloud.setVolume(p.handle, gain);
    } catch (_) {}
  }

  /// 재생 중인 트랙의 리버브를 켜고 끈다.
  void setReverb(String id, bool on) {
    final p = _playing[id];
    if (p != null) _setWet(p.source, p.handle, on, fade: true);
  }

  static void _setWet(AudioSource source, SoundHandle h, bool on,
      {bool fade = false}) {
    try {
      final wet = source.filters.freeverbFilter.wet(soundHandle: h);
      final to = on ? reverbWet : 0.0;
      if (fade) {
        wet.fadeFilterParameter(
            to: to, time: const Duration(milliseconds: 40));
      } else {
        wet.value = to;
      }
    } catch (e) {
      debugPrint('리버브를 바꾸지 못했습니다: $e');
    }
  }

  void stop() {
    _run++;
    for (final p in _playing.values) {
      _stopHandle(p.handle);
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
