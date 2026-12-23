import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/models.dart';
import 'click_sounds.dart';

/// 지금이 몇 번째 박인지
class BeatPosition {
  const BeatPosition({
    required this.started,
    required this.counting,
    required this.index,
    required this.phase,
    required this.total,
  });

  /// [beats] 는 카운트 첫 박을 0 으로 센 박 수
  factory BeatPosition.at(double beats,
      {required int countIn, required int perBar}) {
    if (beats < 0) {
      return const BeatPosition(
          started: false, counting: true, index: 0, phase: 1, total: -1);
    }
    final total = beats.floor();
    final counting = total < countIn;
    return BeatPosition(
      started: true,
      counting: counting,
      index: (counting ? total : total - countIn) % perBar,
      phase: beats - total,
      total: total,
    );
  }

  final bool started;

  /// 카운트(예비 박)를 세는 중
  final bool counting;

  /// 마디 안에서 몇 번째 박인지 (0부터)
  final int index;

  /// 이 박이 지나간 정도 (0~1)
  final double phase;
  final int total;
}

/// 카운트와 메트로놈. 클릭은 오디오 시계에 미리 예약하므로 화면이 잠깐 버벅여도
/// 간격이 흔들리지 않고, 화면의 박자 막대도 같은 시계를 따라간다.
class BeatEngine extends ChangeNotifier {
  BeatEngine({this.audible = true});

  /// false 면 소리 없이 화면용 박자만 만든다 (로그인 화면)
  final bool audible;

  static final _soloud = SoLoud.instance;
  static final _sources = <String, AudioSource>{};
  static Future<bool>? _loading;

  static final _watch = Stopwatch()..start();

  /// 앱이 함께 쓰는 시계(초). 녹음과 박자를 같은 시간축에 놓는 데 쓴다.
  static double get seconds => _watch.elapsedMicroseconds / 1e6;

  // 오디오 시계 - 스톱워치. 오디오 시계는 버퍼 단위로 계단처럼 올라가므로
  // 최근 구간의 최댓값(막 올라간 순간)을 쓴다.
  double _offset = 0;
  double _windowMax = double.negativeInfinity;
  double _windowStart = 0;

  bool _audio = false;
  SoundHandle? _keepAlive;
  Timer? _pumpTimer;
  Timer? _songTimer;
  int _run = 0;

  bool _running = false;
  int _bpm = 100;
  int _perBar = 4;
  int _countIn = 4;
  bool _clickAfterCount = true;
  double _songOffset = 0;
  double _t0 = 0;
  int _next = 0;
  final _scheduled = <({int beat, double at, SoundHandle handle})>[];
  void Function(double lateSec)? _onSong;
  bool _songFired = false;

  ClickSound sound = ClickSound.woodblock;

  /// 0~1
  double volume = 1;

  bool get running => _running;
  int get perBar => _perBar;

  double get _interval => 60 / _bpm;
  double get _now => seconds + (_audio ? _offset : 0);

  /// 지금 오디오 시각(초). 트랙을 예약할 때 쓴다.
  double get clock => _now;

  /// [seconds] 에 더하면 오디오 시각이 되는 값
  double get clockOffset => _now - seconds;

  /// 카운트 첫 박 / 곡이 시작하는 오디오 시각
  double get firstBeatAt => _t0;
  double get songAt => _t0 + _countIn * _interval + _songOffset;

  /// 화면에 보여 줄 박. 소리는 장치를 거쳐 늦게 들리므로 그만큼 늦춰 보여 준다.
  BeatPosition get position =>
      BeatPosition.at((_now - heardDelay - _t0) / _interval,
          countIn: _countIn, perBar: _perBar);

  /// 소리를 예약한 시각보다 실제로 귀에 들리는 시각이 늦은 만큼(초)
  double get heardDelay =>
      audible && _audio ? max(0, _outputLatency + screenAdjustMs / 1000) : 0;

  /// 사용자가 더 맞추는 값(ms). 화면이 소리보다 빠르면 올린다.
  static int screenAdjustMs = 0;

  static const _channel = MethodChannel('hapju/audio');
  static double _outputLatency = 0.02;

  /// 마지막으로 잰 소리 출력 지연(초). 블루투스 이어폰이면 0.2초를 넘기도 한다.
  static double get outputLatency => _outputLatency;
  static bool _measuring = false;

  /// 이어폰을 바꿨을 수 있으므로 시작할 때마다 다시 잰다.
  /// 1초쯤 걸리므로 기다리지 않고, 그동안은 앞서 잰 값을 쓴다.
  static Future<void> _readLatency() async {
    if (_measuring) return;
    _measuring = true;
    try {
      final ms = await _channel.invokeMethod<int>('outputLatencyMs');
      if (ms != null) _outputLatency = ms / 1000;
    } catch (_) {
      // 안드로이드가 아니거나 알 수 없으면 앞의 값을 쓴다.
    } finally {
      _measuring = false;
    }
  }

  /// 카운트를 센 뒤 [onSong] 을 부른다.
  ///
  /// [leadSec] 은 첫 박까지 남은 시간. 오디오 준비가 끝난 뒤에 부르므로 합주에서는
  /// 서버 시각으로 계산해 돌려주면 된다. 음수면 이미 지난 만큼 건너뛰고 이어 간다.
  /// [onSong] 의 인자는 원래 시작했어야 할 때보다 늦은 시간(초).
  Future<void> start({
    required int bpm,
    required int perBar,
    required int countIn,
    required bool clickAfterCount,
    double songOffsetSec = 0,
    double Function()? leadSec,
    void Function(double lateSec)? onSong,
  }) async {
    final run = ++_run;
    _clear();
    if (audible) {
      await _wake();
      unawaited(_readLatency());
      if (run != _run) return;
      unawaited(WakelockPlus.enable().catchError((_) {}));
    }
    _bpm = bpm;
    _perBar = perBar;
    _countIn = countIn;
    _clickAfterCount = clickAfterCount;
    _songOffset = songOffsetSec;
    _onSong = onSong;
    _songFired = false;
    _t0 = _now + (leadSec?.call() ?? 0.15);
    _next = max(0, ((_now - _t0) / _interval).ceil());
    _running = true;
    _pump();
    _pumpTimer =
        Timer.periodic(const Duration(milliseconds: 20), (_) => _pump());
    _armSong();
    notifyListeners();
  }

  void stop() {
    _run++;
    final was = _running;
    _clear();
    final keep = _keepAlive;
    _keepAlive = null;
    if (keep != null) _stopHandle(keep);
    if (audible && was) unawaited(WakelockPlus.disable().catchError((_) {}));
    if (was) notifyListeners();
  }

  /// 재생 중에 템포를 바꾼다. 지금 박의 위치는 그대로 두고 간격만 바뀐다.
  void setBpm(int bpm) {
    if (bpm == _bpm) return;
    if (!_running) {
      _bpm = bpm;
      return;
    }
    final now = _now;
    final beats = (now - _t0) / _interval;
    _bpm = bpm;
    _t0 = now - beats * _interval;
    // 아직 울리지 않은 클릭을 거두고 새 간격으로 다시 예약한다.
    for (final c in _scheduled.where((c) => c.at > now + 0.005).toList()) {
      _stopHandle(c.handle);
      _next = min(_next, c.beat);
      _scheduled.remove(c);
    }
    _pump();
    if (!_songFired) _armSong();
  }

  void _clear() {
    _running = false;
    _pumpTimer?.cancel();
    _songTimer?.cancel();
    for (final c in _scheduled) {
      _stopHandle(c.handle);
    }
    _scheduled.clear();
    _onSong = null;
  }

  void _armSong() {
    _songTimer?.cancel();
    final at = songAt;
    final wait = at - _now;
    void fire() {
      _songFired = true;
      _onSong?.call(max(0, _now - at));
    }

    if (wait <= 0) {
      fire();
    } else {
      _songTimer = Timer(Duration(microseconds: (wait * 1e6).round()), fire);
    }
  }

  void _pump() {
    if (!_running) return;
    _sampleClock();
    final now = _now;
    // 화면이 가려지면 타이머가 느려질 수 있어 조금 넉넉히 예약한다.
    while (_t0 + _next * _interval < now + 0.3) {
      final beat = _next++;
      final at = _t0 + beat * _interval;
      if (at < now - 0.02) continue;
      if (beat >= _countIn && !_clickAfterCount) continue;
      if (!_audio || volume <= 0) continue;
      final index = (beat < _countIn ? beat : beat - _countIn) % _perBar;
      try {
        final handle = _soloud.playScheduled(
          _sources['${sound.name}-${index == 0}']!,
          Duration(microseconds: (at * 1e6).round()),
          volume: volume,
        );
        _scheduled.add((beat: beat, at: at, handle: handle));
      } catch (e) {
        debugPrint('클릭음을 내지 못했습니다: $e');
      }
    }
    _scheduled.removeWhere((c) => c.at < now - 0.5);
  }

  void _sampleClock() {
    if (!_audio) return;
    final s = seconds;
    final double value;
    try {
      value = _soloud.getEngineTime().inMicroseconds / 1e6 - s;
    } catch (_) {
      return;
    }
    _windowMax = max(_windowMax, value);
    if (value > _offset) _offset = value;
    if (s - _windowStart > 1) {
      _offset = _windowMax;
      _windowMax = value;
      _windowStart = s;
    }
  }

  /// 오디오 장치를 깨우고 시계가 실제로 움직일 때까지 잠깐 기다린다.
  Future<void> _wake() async {
    _audio = await prepare();
    if (!_audio) return;
    try {
      _keepAlive ??= _soloud.play(_sources['silence']!, looping: true);
      final before = _soloud.getEngineTime();
      final limit = seconds + 0.5;
      while (_soloud.getEngineTime() == before && seconds < limit) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      _offset = _soloud.getEngineTime().inMicroseconds / 1e6 - seconds;
      _windowMax = _offset;
      _windowStart = seconds;
      // 버퍼 몇 개가 지나는 동안 시계를 더 정확히 맞춘다.
      for (var i = 0; i < 15; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
        _sampleClock();
      }
    } catch (e) {
      debugPrint('오디오를 깨우지 못했습니다: $e');
      _audio = false;
    }
  }

  /// 소리를 낼 수 있게 준비한다 (박자 없이 트랙만 준비할 때).
  static Future<bool> prepare() async {
    final ok = await (_loading ??= _load());
    if (!ok) _loading = null; // 다음에 다시 시도
    return ok;
  }

  static Future<bool> _load() async {
    try {
      // 마이크가 켜지거나 블루투스 경로가 바뀌는 순간에는 오디오 장치가
      // 열리지 않을 수 있어 잠깐 쉬었다가 다시 시도한다.
      for (var i = 0; !_soloud.isInitialized; i++) {
        try {
          await _soloud.init(bufferSize: 512, channels: Channels.stereo);
        } catch (e) {
          if (i >= 3) rethrow;
          debugPrint('오디오 장치를 다시 엽니다: $e');
          await Future<void>.delayed(const Duration(milliseconds: 300));
          continue;
        }
        // 클릭과 녹음 트랙 여러 개가 함께 울려도 끊기지 않게 한다.
        _soloud.setMaxActiveVoiceCount(48);
      }
      for (final s in ClickSound.values) {
        for (final accent in [true, false]) {
          final key = '${s.name}-$accent';
          _sources[key] ??= await _soloud.loadMem(
              '$key.wav', ClickSounds.wav(s, accent: accent));
        }
      }
      _sources['silence'] ??=
          await _soloud.loadMem('silence.wav', ClickSounds.silence());
      return true;
    } catch (e) {
      debugPrint('오디오 준비 실패: $e');
      return false;
    }
  }

  static void _stopHandle(SoundHandle handle) {
    try {
      unawaited(_soloud.stop(handle).catchError((_) {}));
    } catch (_) {}
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
