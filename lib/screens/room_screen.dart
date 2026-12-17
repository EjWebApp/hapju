import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../audio/beat_engine.dart';
import '../audio/track_player.dart';
import '../audio/wav.dart';
import '../backend/backend.dart';
import '../models/recording.dart';
import '../state/app_state.dart';
import '../state/recording_store.dart';
import '../theme/hapju_theme.dart';
import '../widgets/beat_field.dart';
import '../widgets/common.dart';
import '../widgets/track_tile.dart';
import '../widgets/video_panel.dart';

Future<void> openRoom(BuildContext context, RecRoom room) => Navigator.push(
    context, MaterialPageRoute<void>(builder: (_) => RoomScreen(room: room)));

enum _Mode { idle, preparing, listening, recording }

/// 녹음 방: 트랙을 섞어 듣고, 들으면서 내 트랙을 한 겹 더 녹음한다.
class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key, required this.room});
  final RecRoom room;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  final _engine = BeatEngine();
  final _player = TrackPlayer();
  final _video = GlobalKey<VideoPanelState>();
  late final AppState _state = AppScope.read(context);
  late final RecordingStore _rec = _state.rec;
  late final Backend? _backend = _state.backend;
  late RecRoom _room = widget.room;

  List<Track> _tracks = [];
  bool _loaded = false;
  String? _error;
  final _wavs = <String, Uint8List>{};
  final _solo = <String>{};
  final _saveTimers = <String, Timer>{};

  _Mode _mode = _Mode.idle;

  /// 한 트랙만 듣는 중이면 그 id
  String? _only;

  /// 들을 때 영상(또는 메트로놈)도 함께 틀지
  bool _guide = true;
  bool _sharing = false;

  /// 멈추거나 새로 시작할 때마다 커진다. 기다리는 사이에 바뀌었으면 그만둔다.
  int _run = 0;
  int _uploaded = 0;

  Timer? _tick;
  bool _ticking = false;
  double? _videoStartedAt;
  int _drift = 0;

  bool get _hasVideo => _room.videoId != null;

  @override
  void initState() {
    super.initState();
    _uploaded = _rec.uploaded;
    _rec.addListener(_onRec);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 초대장이 오거나 합주 재생이 시작되면 여기 소리는 멈춘다.
    final s = AppScope.of(context);
    final busy = s.invite != null || (s.hosting ?? s.joined)?.cue != null;
    if (busy && _mode != _Mode.idle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _stop();
      });
    }
  }

  @override
  void dispose() {
    _run++;
    _rec.removeListener(_onRec);
    if (_mode == _Mode.recording) unawaited(_rec.finish());
    _tick?.cancel();
    for (final e in _saveTimers.entries) {
      if (e.value.isActive) {
        e.value.cancel();
        _save(e.key);
      }
    }
    _player.stop();
    _engine.dispose();
    super.dispose();
  }

  void _onRec() {
    if (_uploaded == _rec.uploaded) return;
    _uploaded = _rec.uploaded;
    unawaited(_load());
  }

  void _notice(String text) {
    if (mounted) showNotice(context, text);
  }

  // ── 트랙 ──────────────────────────────────────────────────
  Future<void> _load() async {
    final b = _backend;
    if (!mounted) return;
    if (b == null || _room.isDraft) {
      setState(() => _loaded = true);
      return;
    }
    String? error;
    try {
      final list = await b.tracks(_room.id);
      final ids = {for (final t in list) t.id};
      _wavs.removeWhere((id, _) => !ids.contains(id));
      _solo.removeWhere((id) => !ids.contains(id));
      _tracks = list;
      _loaded = true;
    } on BackendNotReady {
      error = '서버에 녹음 기능이 아직 설정되지 않았어요';
    } on BackendError catch (e) {
      error = e.message;
    }
    if (mounted) setState(() => _error = error);
  }

  bool _audible(Track t) =>
      _only == t.id ||
      (_only == null && !t.muted && (_solo.isEmpty || _solo.contains(t.id)));

  double _gain(Track t) => _audible(t) ? t.gain : 0;

  /// 아직 안 받은 트랙을 받는다. 못 받은 트랙은 빼고 진행한다.
  Future<void> _fetch(Iterable<Track> tracks) async {
    final b = _backend;
    if (b == null) return;
    final failed = <String>[];
    await Future.wait([
      for (final t in tracks)
        if (!_wavs.containsKey(t.id))
          () async {
            try {
              _wavs[t.id] = await b.downloadTrack(t);
            } catch (_) {
              failed.add(t.label);
            }
          }(),
    ]);
    if (failed.isNotEmpty) _notice('불러오지 못한 트랙: ${failed.join(', ')}');
  }

  List<PlayPart> _parts() => [
        for (final t in _tracks)
          if (_wavs[t.id] case final wav? when _only == null || _only == t.id)
            (id: t.id, wav: wav, start: t.start, gain: _gain(t)),
      ];

  // ── 듣기 ──────────────────────────────────────────────────
  Future<void> _listen({Track? only}) async {
    final again = _mode == _Mode.listening && _only == only?.id;
    _stop();
    if (again) return;
    final run = ++_run;
    setState(() {
      _mode = _Mode.preparing;
      _only = only?.id;
    });
    await _fetch(only == null ? _tracks : [only]);
    if (run != _run) return;
    final parts = _parts();
    if (parts.isEmpty) {
      _stop();
      return;
    }
    final guide = _guide && only == null;
    final first = parts.map((p) => p.start).reduce(min);
    setState(() => _mode = _Mode.listening);

    if (guide && _hasVideo) {
      // 영상은 바로 시작하지 않으므로, 움직이기 시작한 뒤에 트랙을 맞춘다.
      _engine.volume = 0;
      await _engine.start(
        bpm: _room.bpm,
        perBar: _room.beats,
        countIn: 0,
        clickAfterCount: false,
        onSong: (_) => _startVideo(max(0.0, first)),
      );
      if (run == _run) _follow();
      return;
    }

    if (!await _player.prepare(parts, first)) {
      if (run == _run) _stop();
      return;
    }
    if (run != _run) return;
    // 박자 막대의 첫 박을 곡이 시작한 위치에 맞춘다.
    final zero = _hasVideo ? _room.startSec : 0.0;
    _engine.volume = guide ? 1 : 0;
    await _engine.start(
      bpm: _room.bpm,
      perBar: _room.beats,
      countIn: 0,
      clickAfterCount: !_hasVideo,
      leadSec: () => 0.3 + zero - first,
    );
    if (run != _run) return;
    _player.play(_engine.songAt - zero + first);
    _tick = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (_player.positionAt(_engine.clock) > _player.end + 0.3) _stop();
    });
  }

  void _startVideo(double from) {
    _videoStartedAt = BeatEngine.seconds;
    unawaited(_video.currentState?.playFrom(from));
  }

  /// 영상 위치를 따라가며 트랙을 맞춘다. 녹음 중이면 영상 위치도 적어 둔다.
  void _follow() {
    _drift = 0;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) async {
      final v = _video.currentState, started = _videoStartedAt;
      if (_ticking || started == null || v == null) return;
      // 재생 직후에는 위치가 흔들리므로 잠깐 기다린다.
      if (BeatEngine.seconds - started < 0.7) return;
      if (v.ended) {
        _stop();
        return;
      }
      _ticking = true;
      final run = _run;
      try {
        final now = await v.clock();
        if (run != _run || now == null) return;
        if (_mode == _Mode.recording) _rec.videoAt(now);
        await _align(run, now.at + _engine.clockOffset, now.pos, now.error);
      } finally {
        _ticking = false;
      }
    });
  }

  /// 오디오 시각 [at] 에 영상이 [pos] 초였다. 트랙이 잰 오차보다 0.08초 넘게
  /// 어긋난 채로 있으면 다시 맞춘다.
  Future<void> _align(int run, double at, double pos, double error) async {
    if (_player.playing) {
      if ((_player.positionAt(at) - pos).abs() < 0.08 + error) {
        _drift = 0;
        return;
      }
      if (++_drift < 3) return;
    }
    _drift = 0;
    final parts = _parts().where((p) => p.gain > 0 || _player.playing).toList();
    if (parts.isEmpty) return;
    // 트랙을 자르는 동안 시간이 지나므로 조금 뒤 위치로 예약한다.
    for (final lead in [0.4, 1.5]) {
      if (!await _player.prepare(parts, pos + lead) || run != _run) return;
      if (at + lead > _engine.clock + 0.03) {
        _player.play(at + lead);
        return;
      }
    }
  }

  void _stop() {
    _run++;
    _tick?.cancel();
    _player.stop();
    _engine.stop();
    _videoStartedAt = null;
    unawaited(_video.currentState?.pause());
    if (_mode == _Mode.recording) unawaited(_rec.finish());
    setState(() {
      _only = null;
      _mode = _Mode.idle;
    });
  }

  // ── 쌓아 올려 녹음 ──────────────────────────────────────────
  Future<void> _record() async {
    _stop();
    final run = ++_run;
    setState(() => _mode = _Mode.preparing);
    final problem = await _prepareRoom();
    if (!mounted) return;
    if (problem != null) {
      _stop();
      _notice(problem);
      return;
    }
    if (run != _run) return;
    await _fetch(_tracks);
    if (run != _run) return;
    final video = _hasVideo, from = video ? _room.startSec : 0.0;
    if (!video && !await _player.prepare(_parts(), from)) {
      if (run == _run) {
        _stop();
        _notice('소리를 준비하지 못했어요');
      }
      return;
    }
    if (run != _run) return;
    setState(() => _mode = _Mode.recording);
    final ok = await _rec.begin(
      room: _room,
      take: _tracks.fold(0, (n, t) => max(n, t.take)) + 1,
      from: from,
      name: _state.myName,
      part: _state.myPart,
    );
    if (run != _run) return;
    if (!ok) {
      _stop();
      return;
    }
    _engine.volume = 1;
    await _engine.start(
      bpm: _room.bpm,
      perBar: _room.beats,
      countIn: _state.soloCountIn,
      clickAfterCount: !video,
      leadSec: () => 0.5,
      onSong: (late) {
        _rec.songStarted(
          firstBeat: _engine.firstBeatAt - _engine.clockOffset,
          songAt: _engine.songAt - _engine.clockOffset,
        );
        if (video) _startVideo(from + late);
      },
    );
    if (run != _run) return;
    if (video) {
      _follow();
    } else {
      _player.play(_engine.songAt);
    }
  }

  /// 마이크 권한을 받고, 아직 없는 방이면 만든다. 실패하면 안내문.
  Future<String?> _prepareRoom() async {
    final b = _backend;
    if (b == null) return '먼저 로그인해 주세요';
    if (!await _rec.allowMic()) return '마이크 권한을 허용해야 녹음할 수 있어요';
    if (!_room.isDraft) return null;
    try {
      _room = await b.createRoom(_room);
      return null;
    } on BackendNotReady {
      return '서버에 녹음 기능이 아직 설정되지 않았어요';
    } on BackendError catch (e) {
      return e.message;
    }
  }

  // ── 믹스 ──────────────────────────────────────────────────
  void _mixed(Track t, {bool save = true}) {
    setState(() {});
    for (final x in _tracks) {
      _player.setGain(x.id, _gain(x));
    }
    if (!save) return;
    _saveTimers[t.id]?.cancel();
    _saveTimers[t.id] =
        Timer(const Duration(milliseconds: 500), () => _save(t.id));
  }

  Future<void> _save(String id) async {
    final t = _tracks.where((x) => x.id == id).firstOrNull;
    if (t == null) return;
    try {
      await _backend?.saveMix(t);
    } catch (_) {
      _notice('믹스를 저장하지 못했어요');
    }
  }

  void _shift(Track t, double ms) {
    if (_mode == _Mode.listening) _stop();
    t.offsetMs = (t.offsetMs + ms).clamp(-5000.0, 5000.0);
    _mixed(t);
  }

  Future<void> _share() async {
    _stop();
    final tracks = _tracks.where((t) => _gain(t) > 0).toList();
    if (tracks.isEmpty) return _notice('합칠 트랙이 없어요. 음소거를 확인해 주세요');
    setState(() => _sharing = true);
    try {
      await _fetch(tracks);
      final mix = await compute(mixdown, <MixPart>[
        for (final t in tracks)
          if (_wavs[t.id] case final wav?)
            (wav: wav, start: t.start, gain: t.gain),
      ]);
      if (mix == null) return _notice('합칠 소리가 없어요');
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(mix, mimeType: 'audio/wav')],
        fileNameOverrides: ['hapju-${_room.code}-mix.wav'],
      ));
    } catch (e) {
      debugPrint('합치지 못했습니다: $e');
      _notice('트랙을 합치지 못했어요');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title, style: krStyle(18, weight: FontWeight.w800)),
        content: Text(body, style: krStyle(14, color: HapjuColors.textSub)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('삭제')),
        ],
      ),
    );
    return ok == true && mounted;
  }

  Future<void> _deleteTrack(Track t) async {
    if (!await _confirm(
        '트랙을 삭제할까요?', '${t.label} · 테이크 ${t.take}\n되돌릴 수 없어요.')) {
      return;
    }
    _stop();
    try {
      await _backend?.deleteTrack(t);
    } on BackendError catch (e) {
      _notice(e.message);
    }
    await _load();
  }

  Future<void> _deleteRoom() async {
    if (!await _confirm('녹음을 모두 삭제할까요?',
        '이 방의 트랙 ${_tracks.length}개가 멤버 모두에게서 사라져요.\n되돌릴 수 없어요.')) {
      return;
    }
    _stop();
    try {
      await _backend?.deleteRoom(_room);
      if (mounted) Navigator.pop(context);
    } on BackendError catch (e) {
      _notice(e.message);
    }
  }

  // ── 화면 ──────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final inSession = s.hosting != null || s.joined != null;
    final isHost = _room.hostId == s.myId;
    final recording = _mode == _Mode.recording;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: BackHeader(
                title: _room.title,
                trailing: _room.isDraft || recording
                    ? null
                    : _menu(canDeleteRoom: isHost && !inSession),
              ),
            ),
            if (_room.videoId case final vid?)
              IgnorePointer(
                child:
                    VideoPanel(key: _video, videoId: vid, showControls: false),
              ),
            SizedBox(
              height: 110,
              child: BeatField(
                engine: _engine,
                beats: _room.beats,
                accent: HapjuColors.ensemble,
                numberSize: 72,
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                children: [
                  if (_error != null || _tracks.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                          _error ??
                              (_loaded
                                  ? '아직 트랙이 없어요. 이어폰을 쓰고 [녹음]을 누르면 카운트 뒤에 시작해요.'
                                  : '불러오는 중…'),
                          style: krStyle(14, color: HapjuColors.textMuted)),
                    ),
                  for (final t in _tracks)
                    TrackTile(
                      key: ValueKey(t.id),
                      track: t,
                      playing: _only == t.id,
                      solo: _solo.contains(t.id),
                      canDelete: !recording && (t.userId == s.myId || isHost),
                      onPlay: recording || _mode == _Mode.preparing
                          ? null
                          : () => _listen(only: t),
                      onMute: () {
                        t.muted = !t.muted;
                        _mixed(t);
                      },
                      onSolo: () {
                        if (!_solo.remove(t.id)) _solo.add(t.id);
                        _mixed(t, save: false);
                      },
                      onGain: (v) {
                        t.gain = v;
                        _mixed(t);
                      },
                      onShift: recording ? null : (ms) => _shift(t, ms),
                      onDelete: () => _deleteTrack(t),
                    ),
                  SettingRow(
                    label: _hasVideo ? '들을 때 영상도 함께' : '들을 때 메트로놈도 함께',
                    trailing: AccentSwitch(
                      semanticLabel: '반주 함께 듣기',
                      value: _guide,
                      accent: HapjuColors.ensemble,
                      onChanged: _mode == _Mode.idle
                          ? (v) => setState(() => _guide = v)
                          : null,
                    ),
                  ),
                  _latencyRow(s),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                children: [_statusLine(), _buttons(canRecord: !inSession)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _menu({required bool canDeleteRoom}) => PopupMenuButton<VoidCallback>(
        tooltip: '더 보기',
        onSelected: (run) => run(),
        itemBuilder: (_) => [
          PopupMenuItem(value: _load, child: const Text('새로고침')),
          if (_tracks.isNotEmpty && !_sharing)
            PopupMenuItem(value: _share, child: const Text('하나로 합쳐 공유')),
          if (canDeleteRoom)
            PopupMenuItem(value: _deleteRoom, child: const Text('녹음 모두 삭제')),
        ],
      );

  Widget _latencyRow(AppState s) => ListenableBuilder(
        listenable: _rec,
        builder: (context, _) => SettingRow(
          label: '녹음 보정 ${_rec.latencyMs} ms',
          sub: '내 녹음이 늦게 들리면 올리세요. 다음 녹음부터 적용',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RoundButton(
                  semanticLabel: '녹음 보정 10ms 줄이기',
                  text: '−',
                  size: 44,
                  onPressed: () => s.setRecLatency(_rec.latencyMs - 10)),
              const SizedBox(width: 8),
              RoundButton(
                  semanticLabel: '녹음 보정 10ms 늘리기',
                  text: '+',
                  size: 44,
                  onPressed: () => s.setRecLatency(_rec.latencyMs + 10)),
            ],
          ),
        ),
      );

  Widget _statusLine() => ListenableBuilder(
        listenable: _rec,
        builder: (context, _) {
          final text = _sharing
              ? '트랙을 합치는 중'
              : _mode == _Mode.preparing
                  ? '준비하는 중'
                  : _rec.message;
          if (text.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(text,
                        style: krStyle(13, color: HapjuColors.textSub)),
                  ),
                ),
                if (_rec.canRetry)
                  OutlinePill(label: '다시 올리기', onPressed: _rec.upload),
              ],
            ),
          );
        },
      );

  Widget _buttons({required bool canRecord}) {
    if (_mode != _Mode.idle) {
      return SizedBox(
        width: double.infinity,
        child: PillButton(
            label: '정지',
            icon: Icons.stop_rounded,
            color: HapjuColors.text,
            onPressed: _stop),
      );
    }
    return Row(
      children: [
        Expanded(
          child: PillButton(
            label: '모두 듣기',
            icon: Icons.play_arrow_rounded,
            color: HapjuColors.text,
            onPressed: _tracks.isEmpty || _sharing ? null : _listen,
          ),
        ),
        // 합주 중에는 합주 화면에서 함께 녹음한다.
        if (canRecord) ...[
          const SizedBox(width: 10),
          Expanded(
            child: PillButton(
              label: '녹음',
              icon: Icons.mic_rounded,
              color: HapjuColors.ensemble,
              onPressed: _loaded && !_sharing ? _record : null,
            ),
          ),
        ],
      ],
    );
  }
}
