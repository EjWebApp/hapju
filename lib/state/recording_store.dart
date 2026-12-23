import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../audio/beat_engine.dart';
import '../audio/mic_recorder.dart';
import '../audio/wav.dart';
import '../backend/backend.dart';
import '../models/recording.dart';

/// 녹음하는 중인 한 테이크
class _Take {
  _Take(this.room, this.number, this.from, this.name, this.part, this.backend);
  final RecRoom room;
  final int number;
  final double from;
  final String name;
  final String part;
  final Backend backend;
  late final Future<bool> started;

  // 카운트 첫 박과 곡이 시작한 시각 (BeatEngine.seconds 기준). 곡이 시작해야 정해진다.
  double? firstBeat;
  double? songAt;
  final video = <({double at, double pos})>[];
}

/// 녹음하고 서버에 올리는 일. 합주 화면과 녹음 방이 같이 쓴다.
class RecordingStore extends ChangeNotifier {
  RecordingStore({Mic? mic}) : _mic = mic ?? DeviceMic();

  static const defaultLatencyMs = 30;

  final Mic _mic;
  Backend? backend;
  bool _disposed = false;

  /// 합주에서 내 연주를 녹음할지
  bool armed = false;

  /// 들은 박자에 맞춰 연주한 소리가 늦게 녹음되는 만큼 당기는 값(ms).
  /// 소리 출력 지연(블루투스 등)은 앱이 재서 따로 더하므로, 이 값은 마이크 입력
  /// 지연처럼 재지 못하는 나머지다. 기기마다 달라서 사용자가 맞춘다.
  int latencyMs = defaultLatencyMs;

  /// 화면에 보여 줄 진행 상황
  String message = '';

  _Take? _take;
  bool get recording => _take != null;

  final _pending = <({Track track, RecRoom room, Uint8List wav})>[];
  bool _uploading = false;

  /// 영상 위치를 재지 못해 싱크를 장담할 수 없는 녹음인지
  bool _unsure = false;
  bool get uploading => _uploading;
  bool get canRetry => _pending.isNotEmpty && !_uploading;

  /// 올리기를 마치거나 지울 때마다 커진다 (트랙 목록을 다시 받을 때 쓴다)
  int uploaded = 0;

  /// 방금 올린 내 녹음. 다음 녹음을 시작하면 비운다.
  Track? get lastUploaded => _lastUploaded;
  Track? _lastUploaded;
  bool _deleting = false;

  /// 방금 올린 내 녹음을 지울 수 있는지
  bool get canDeleteLast =>
      _lastUploaded != null && !recording && !_uploading && !_deleting;

  Future<void> _last = Future.value();

  void _changed([String? text]) {
    if (text != null) message = text;
    // 화면을 그리거나 닫는 중에도 불리므로 알림은 다음 차례로 미룬다.
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
  }

  void reset() {
    unawaited(finish(discard: true));
    backend = null;
    armed = false;
    message = '';
    _lastUploaded = null;
    _pending.clear();
    _changed();
  }

  Future<bool> allowMic() async {
    try {
      return await _mic.allow();
    } catch (e) {
      debugPrint('마이크 권한을 확인하지 못했습니다: $e');
      return false;
    }
  }

  void setArmed(bool on) {
    armed = on;
    _changed('');
  }

  void setLatency(int ms) {
    latencyMs = ms.clamp(-500, 1000);
    _changed();
  }

  /// 마이크를 켠다. 카운트보다 먼저 불러 앞부분이 잘리지 않게 한다.
  Future<bool> begin({
    required RecRoom room,
    required int take,
    required double from,
    required String name,
    required String part,
  }) async {
    final b = backend;
    if (b == null) return false;
    if (recording) unawaited(finish());
    _lastUploaded = null;
    final t = _take = _Take(room, take, from, name, part, b);
    final before = _last;
    t.started = () async {
      await before;
      try {
        await _mic.start();
        return true;
      } catch (e) {
        debugPrint('마이크를 켜지 못했습니다: $e');
        return false;
      }
    }();
    _changed('테이크 $take 녹음 중');
    final ok = await t.started;
    if (!ok && identical(_take, t)) {
      _take = null;
      _changed('마이크를 켜지 못했어요');
    }
    return ok;
  }

  /// 곡이 시작했다. 시각은 모두 [BeatEngine.seconds] 기준.
  void songStarted({required double firstBeat, required double songAt}) {
    _take
      ?..firstBeat = firstBeat
      ..songAt = songAt;
  }

  /// 재생 중에 잰 영상 위치 ([VideoPanelState.clock])
  /// 묻고 답하는 데 오래 걸린 값은 부정확해서 쓰지 않는다.
  void videoAt(({double at, double pos, double error}) v) {
    if (v.error < 0.1) _take?.video.add((at: v.at, pos: v.pos));
  }

  /// 녹음을 끝내고 올린다. 곡이 시작하기 전이었으면 버린다.
  Future<void> finish({bool discard = false}) {
    final t = _take;
    if (t == null) return _last;
    _take = null;
    final stopped = _stopMic(t);
    _last = stopped.then((_) {});
    _changed(discard || t.songAt == null ? '녹음을 취소했어요' : '녹음을 정리하는 중');
    return stopped.then((m) async {
      if (discard || t.songAt == null) return;
      if (m == null) {
        _changed('녹음된 소리가 없어요. 마이크를 확인해 주세요');
        return;
      }
      _keep(t, m);
      await upload();
    });
  }

  Future<MicTake?> _stopMic(_Take t) async {
    if (!await t.started) return null;
    try {
      return await _mic.stop();
    } catch (e) {
      debugPrint('녹음을 끝내지 못했습니다: $e');
      return null;
    }
  }

  void _keep(_Take t, MicTake m) {
    // 카운트 0.3초 전부터만 남긴다 (못갖춘마디를 먼저 치는 경우를 위해).
    final skip = max(0.0, t.firstBeat! - 0.3 - m.startedAt);
    final pcm = louder(skipStart(m.pcm, skip));
    if (pcm.seconds < 1) {
      _changed('녹음이 너무 짧아 저장하지 않았어요');
      return;
    }
    final id = newUuid(), measured = videoOffset(t.video);
    _unsure = t.room.videoId != null && measured == null;
    _pending.add((
      room: t.room,
      wav: encodeWav(pcm),
      track: Track(
        id: id,
        roomId: t.room.id,
        userId: t.backend.userId,
        take: t.number,
        name: t.name,
        instrument: t.part,
        path: '${t.room.id}/${t.backend.userId}/$id.wav',
        duration: pcm.seconds,
        sampleRate: pcm.rate,
        songStart: songStartOf(
          from: t.from,
          songAt: t.songAt!,
          recAt: m.startedAt + skip,
          latencySec: BeatEngine.outputLatency + latencyMs / 1000,
          measured: measured,
        ),
      ),
    ));
  }

  /// 아직 못 올린 녹음을 올린다. 실패하면 남겨 두었다가 다시 시도할 수 있다.
  Future<void> upload() async {
    final b = backend;
    if (b == null || _uploading || _pending.isEmpty) return;
    _uploading = true;
    try {
      while (_pending.isNotEmpty) {
        final p = _pending.first;
        final mb = (p.wav.length / 1048576).toStringAsFixed(1);
        _changed('녹음 올리는 중 ($mb MB)');
        await b.uploadTrack(p.track, p.wav);
        if (backend != b) return;
        _pending.remove(p);
        _lastUploaded = p.track;
        uploaded++;
        _changed('테이크 ${p.track.take} 녹음을 올렸어요'
            '${_unsure ? '. 영상이 끊겨 싱크가 어긋날 수 있어요' : ''}');
      }
    } on BackendError catch (e) {
      if (backend == b) _changed('녹음을 올리지 못했어요. ${e.message}');
    } on BackendNotReady {
      if (backend == b) _changed('서버에 녹음 기능이 아직 설정되지 않았어요');
    } finally {
      _uploading = false;
      _changed();
    }
  }

  /// 방금 올린 내 녹음을 서버에서 지운다.
  Future<void> deleteLast() async {
    final b = backend, t = _lastUploaded;
    if (b == null || t == null || !canDeleteLast) return;
    _deleting = true;
    _changed('테이크 ${t.take} 녹음을 지우는 중');
    try {
      await b.deleteTrack(t);
      if (backend != b) return;
      if (identical(_lastUploaded, t)) _lastUploaded = null;
      uploaded++;
      _changed('테이크 ${t.take} 녹음을 지웠어요');
    } on BackendError catch (e) {
      if (backend == b) _changed('녹음을 지우지 못했어요. ${e.message}');
    } on BackendNotReady {
      if (backend == b) _changed('서버에 녹음 기능이 아직 설정되지 않았어요');
    } finally {
      _deleting = false;
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
