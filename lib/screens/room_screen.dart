import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../audio/beat_engine.dart';
import '../audio/track_player.dart';
import '../audio/wav.dart';
import '../backend/backend.dart';
import '../models/models.dart';
import '../models/recording.dart';
import '../state/app_state.dart';
import '../state/recording_store.dart';
import '../theme/hapju_theme.dart';
import '../widgets/beat_field.dart';
import '../widgets/common.dart';
import '../widgets/track_tile.dart';
import '../widgets/video_panel.dart';
import 'room_settings_screen.dart';

/// 개인 녹음 방 (밴드 밖)
Future<void> openRoom(BuildContext context, RecRoom room) => Navigator.push(
    context, MaterialPageRoute<void>(builder: (_) => RoomScreen(room: room)));

/// 밴드 합주방. 들어가 있는 동안 다른 멤버에게 "연습 중"으로 보인다.
Future<void> openBandRoom(BuildContext context, BandRoom room) async {
  final s = AppScope.read(context);
  s.setCurrentRoom(room.id);
  try {
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => RoomScreen(room: room.room, bandRoom: room)));
  } finally {
    s.setCurrentRoom(null);
    unawaited(s.refreshRooms());
  }
}

enum _Mode { idle, preparing, listening, playing, recording }

/// 합주방(녹음 방): 같이 들을 소리를 골라 각자 연습하고, 내 트랙을 한 겹 더 녹음한다.
/// 밴드 합주방이면 리더가 정한 설정을 따르고, 리더는 여기서 설정을 고친다.
class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key, required this.room, this.bandRoom});
  final RecRoom room;

  /// 밴드 합주방이면 그 방. 개인 녹음이면 null.
  final BandRoom? bandRoom;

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
  late BandRoom? _bandRoom = widget.bandRoom;

  /// 방 설정. 개인 녹음 방은 방에 적힌 곡과 템포로 만든다.
  late RoomSettings _st = _bandRoom?.settings.copy() ??
      RoomSettings(
        song: _room.videoId == null
            ? null
            : Song(title: _room.title, videoId: _room.videoId!),
        bpm: _room.bpm,
        timeSignature: TimeSignature(_room.beats, 4),
        countIn: _state.soloCountIn,
        firstBeatMs: (_room.startSec * 1000).round(),
      );

  // 같이 듣기. 기본: 녹음된 트랙, 없으면 메트로놈. 유튜브 원곡은 켜야 나온다.
  bool _useTracks = true;
  bool _useClick = false;
  bool _useVideo = false;
  /// 사용자가 직접 골랐는지. 고르기 전에는 트랙이 생기고 없어질 때마다 기본값을 다시 정한다.
  bool _backingTouched = false;

  /// 재생할 때 트랙을 함께 틀지 (재생을 시작할 때 정한다)
  bool _withTracks = true;
  Timer? _endTick;

  List<Track> _tracks = [];
  bool _loaded = false;
  String? _error;
  final _wavs = <String, Uint8List>{};
  final _solo = <String>{};
  final _saveTimers = <String, Timer>{};

  _Mode _mode = _Mode.idle;

  /// 몇 트랙만 듣는 중이면 그 id 들
  Set<String>? _only;

  /// 길게 눌러 트랙을 고르는 중이면 고른 id 들
  Set<String>? _picked;

  bool _sharing = false;

  /// 멈추거나 새로 시작할 때마다 커진다. 기다리는 사이에 바뀌었으면 그만둔다.
  int _run = 0;
  int _uploaded = 0;

  Timer? _tick;
  bool _ticking = false;
  double? _videoStartedAt;
  int _drift = 0;

  bool get _hasVideo => _st.song != null;
  bool get _isLeader =>
      _bandRoom != null && AppScope.read(context).isLeader;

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
    // 리더가 설정을 바꾸면 멈춰 있을 때 새 설정을 쓴다.
    final mine = _bandRoom;
    if (mine == null) return;
    final latest = AppScope.of(context).roomById(mine.id);
    if (latest == null || latest.updatedAt == mine.updatedAt) return;
    if (_mode != _Mode.idle) return;
    _applyRoom(latest);
  }

  void _applyRoom(BandRoom room) {
    _bandRoom = room;
    _st = room.settings.copy();
    if (!_hasVideo) _useVideo = false;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _run++;
    _rec.removeListener(_onRec);
    if (_mode == _Mode.recording) unawaited(_rec.finish());
    _tick?.cancel();
    _endTick?.cancel();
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
    final band = _bandRoom;
    if (band != null) {
      error = await _state.enterRoom(band);
      if (error != null) {
        if (mounted) setState(() => _error = error);
        return;
      }
    }
    try {
      final list = await b.tracks(_room.id);
      final ids = {for (final t in list) t.id};
      _wavs.removeWhere((id, _) => !ids.contains(id));
      _solo.removeWhere((id) => !ids.contains(id));
      _picked?.removeWhere((id) => !ids.contains(id));
      _tracks = list;
      _loaded = true;
      if (!_backingTouched) {
        _useTracks = list.isNotEmpty;
        _useClick = list.isEmpty;
      }
    } on BackendNotReady {
      error = '서버에 녹음 기능이 아직 설정되지 않았어요';
    } on BackendError catch (e) {
      error = e.message;
    }
    if (mounted) setState(() => _error = error);
  }

  bool _audible(Track t) => switch (_only) {
        final only? => only.contains(t.id),
        null => !t.muted && (_solo.isEmpty || _solo.contains(t.id)),
      };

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
        if (_withTracks)
          for (final t in _tracks)
          if (_wavs[t.id] case final wav?
              when _only == null || _only!.contains(t.id))
            (
              id: t.id,
              wav: wav,
              start: t.start,
              gain: _gain(t),
              reverb: t.reverb,
            ),
      ];

  // ── 듣기 ──────────────────────────────────────────────────
  /// [only] 가 있으면 그 트랙들만 듣는다. [guide] 는 영상이나 메트로놈도 함께 틀지.
  Future<void> _listen({Set<String>? only, bool guide = true}) async {
    final again = _mode == _Mode.listening && setEquals(_only, only);
    _stop();
    if (again) return;
    final run = ++_run;
    _withTracks = true;
    setState(() {
      _mode = _Mode.preparing;
      _only = only;
    });
    await _fetch(
        only == null ? _tracks : _tracks.where((t) => only.contains(t.id)));
    if (run != _run) return;
    final parts = _parts();
    if (parts.isEmpty) {
      _stop();
      return;
    }
    final first = parts.map((p) => p.start).reduce(min);
    setState(() => _mode = _Mode.listening);
    _engine.sound = _st.click;

    if (guide && _useVideo && _hasVideo) {
      // 영상은 바로 시작하지 않으므로, 움직이기 시작한 뒤에 트랙을 맞춘다.
      _engine.volume = 0;
      await _engine.start(
        bpm: _st.bpm,
        perBar: _st.timeSignature.beats,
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
    // 박자 막대의 첫 박을 곡의 첫 박 위치에 맞춘다.
    final zero = _st.firstBeatSec;
    _engine.volume = guide && _useClick ? 1 : 0;
    await _engine.start(
      bpm: _st.bpm,
      perBar: _st.timeSignature.beats,
      countIn: 0,
      clickAfterCount: true,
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
    _endTick?.cancel();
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

  // ── 연습하고 쌓아 올려 녹음 ───────────────────────────────
  /// 카운트를 세고 같이 듣기로 고른 소리를 함께 튼다. [record] 면 내 연주도 녹음한다.
  /// 구간이 있으면 끝에서 멈추고, 연습이면 다시 카운트부터 반복한다.
  Future<void> _play({bool record = false}) async {
    _stop();
    final run = ++_run;
    setState(() => _mode = _Mode.preparing);
    if (record) {
      final problem = await _prepareRoom();
      if (!mounted) return;
      if (problem != null) {
        _stop();
        _notice(problem);
        return;
      }
    }
    if (run != _run) return;
    final st = _st;
    _withTracks = _useTracks;
    if (_withTracks) await _fetch(_tracks);
    if (run != _run) return;
    final video = _hasVideo && _useVideo;
    final from = st.playFromSec;
    final parts = _parts();
    // 아무것도 고르지 않았으면 메트로놈이라도 튼다.
    final click = _useClick || (!video && parts.isEmpty);
    if (!video && parts.isNotEmpty && !await _player.prepare(parts, from)) {
      if (run == _run) {
        _stop();
        _notice('소리를 준비하지 못했어요');
      }
      return;
    }
    if (run != _run) return;
    if (record) {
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
    } else {
      setState(() => _mode = _Mode.playing);
    }
    _engine.sound = st.click;
    _engine.volume = 1;
    await _engine.start(
      bpm: st.bpm,
      perBar: st.timeSignature.beats,
      countIn: st.countIn,
      clickAfterCount: click,
      // 미리 틀기: 곡은 카운트가 끝나기 그만큼 전에 시작한다.
      songOffsetSec: st.songOffsetSec,
      leadSec: () => 0.5,
      onSong: (late) {
        if (record) {
          _rec.songStarted(
            firstBeat: _engine.firstBeatAt - _engine.clockOffset,
            songAt: _engine.songAt - _engine.clockOffset,
          );
        }
        if (video) _startVideo(from + late);
      },
    );
    if (run != _run) return;
    if (video) {
      _follow();
    } else if (parts.isNotEmpty) {
      _player.play(_engine.songAt);
    }
    final end = st.loopEndSec;
    _endTick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (run != _run) return;
      final pos = from + (_engine.clock - _engine.songAt);
      if (end != null && pos >= end) {
        record ? _stop() : unawaited(_play());
      } else if (!video &&
          !click &&
          parts.isNotEmpty &&
          _player.positionAt(_engine.clock) > _player.end + 0.3) {
        _stop();
      }
    });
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

  /// 리버브를 켜고 끈다. 재생 중이면 바로 바뀌고, 방 전체에 저장된다.
  Future<void> _toggleReverb(Track t) async {
    setState(() => t.reverb = !t.reverb);
    _player.setReverb(t.id, t.reverb);
    try {
      await _backend?.saveReverb(t);
    } on BackendNotReady {
      _notice('서버에 리버브 기능이 아직 설정되지 않았어요. 이 화면에서만 들려요');
    } on BackendError {
      _notice('리버브를 저장하지 못했어요');
    }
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
            (wav: wav, start: t.start, gain: t.gain, reverb: t.reverb),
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

  // ── 골라서 지우기·듣기 ─────────────────────────────────────
  void _pick(Track t) {
    final picked = _picked ?? <String>{};
    if (!picked.remove(t.id)) picked.add(t.id);
    setState(() => _picked = picked.isEmpty ? null : picked);
  }

  void _endPick() => setState(() => _picked = null);

  bool _canDelete(Track t) =>
      t.userId == _state.myId || _room.hostId == _state.myId;

  Future<void> _deletePicked() async {
    final picked = _tracks.where((t) => _picked!.contains(t.id)).toList();
    final mine = picked.where(_canDelete).toList();
    if (mine.isEmpty) return _notice('다른 사람의 트랙은 지울 수 없어요');
    final others = picked.length - mine.length;
    if (!await _confirm(
        '트랙 ${mine.length}개를 삭제할까요?',
        '${others > 0 ? '다른 사람의 트랙 $others개는 지우지 않아요.\n' : ''}'
            '되돌릴 수 없어요.')) {
      return;
    }
    _stop();
    final failed = <String>[];
    for (final t in mine) {
      try {
        await _backend?.deleteTrack(t);
      } on BackendError {
        failed.add(t.label);
      }
    }
    if (failed.isNotEmpty) _notice('지우지 못한 트랙: ${failed.join(', ')}');
    if (mounted) setState(() => _picked = null);
    await _load();
  }

  Future<void> _deleteRoom() async {
    final band = _bandRoom;
    if (!await _confirm(
        band == null ? '녹음을 모두 삭제할까요?' : '방을 지울까요?',
        '${band == null ? '' : '방이 목록에서 사라지고, '}'
            '이 방의 트랙 ${_tracks.length}개가 멤버 모두에게서 사라져요.\n되돌릴 수 없어요.')) {
      return;
    }
    _stop();
    if (band != null) {
      final problem = await _state.deleteRoom(band);
      if (!mounted) return;
      if (problem != null) return _notice(problem);
      Navigator.pop(context);
      return;
    }
    try {
      await _backend?.deleteRoom(_room);
      if (mounted) Navigator.pop(context);
    } on BackendError catch (e) {
      _notice(e.message);
    }
  }

  /// 리더: 방 설정을 고친다. 이미 쌓인 녹음은 그대로 둔다.
  Future<void> _editSettings() async {
    final band = _bandRoom;
    if (band == null) return;
    _stop();
    final saved = await openRoomSettings(context,
        room: BandRoom(
            room: RecRoom(
                id: _room.id,
                code: _room.code,
                hostId: _room.hostId,
                title: _room.title,
                videoId: _room.videoId,
                bpm: _room.bpm,
                beats: _room.beats,
                trackCount: _tracks.length),
            bandId: band.bandId,
            settings: _st,
            updatedAt: band.updatedAt));
    if (saved != null && mounted) _applyRoom(saved);
  }

  // ── 화면 ──────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final isHost = _room.hostId == s.myId;
    final recording = _mode == _Mode.recording;
    final picked = _picked;
    return PopScope(
      // 고르는 중에 뒤로 가면 고르기만 끝낸다.
      canPop: picked == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _endPick();
      },
      child: _scaffold(s, isHost, recording, picked),
    );
  }

  Widget _scaffold(
      AppState s, bool isHost, bool recording, Set<String>? picked) {
    final idle = _mode == _Mode.idle;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: picked != null
                  ? _pickHeader(picked)
                  : BackHeader(
                      title: _bandRoom?.title ?? _room.title,
                      trailing: _room.isDraft || recording
                          ? null
                          : _menu(canDeleteRoom: isHost),
                    ),
            ),
            if (picked == null) _summary(s),
            if (_st.song case final song? when _useVideo)
              IgnorePointer(
                child: VideoPanel(
                    key: _video, videoId: song.videoId, showControls: false),
              ),
            SizedBox(
              height: 110,
              child: BeatField(
                engine: _engine,
                beats: _st.timeSignature.beats,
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
                                  ? '아직 녹음이 없어요. 이어폰을 쓰고 [녹음]을 누르면 카운트 뒤에 시작해요.'
                                  : '불러오는 중…'),
                          style: krStyle(14, color: HapjuColors.textMuted)),
                    ),
                  for (final t in _tracks)
                    TrackTile(
                      key: ValueKey(t.id),
                      track: t,
                      playing: setEquals(_only, {t.id}),
                      solo: _solo.contains(t.id),
                      checked: picked?.contains(t.id),
                      onPick: () => _pick(t),
                      onLongPress: recording ? null : () => _pick(t),
                      onPlay: recording || _mode == _Mode.preparing
                          ? null
                          : () => _listen(only: {t.id}, guide: false),
                      onMute: () {
                        t.muted = !t.muted;
                        _mixed(t);
                      },
                      onReverb: () => _toggleReverb(t),
                      onSolo: () {
                        if (!_solo.remove(t.id)) _solo.add(t.id);
                        _mixed(t, save: false);
                      },
                      onGain: (v) {
                        t.gain = v;
                        _mixed(t);
                      },
                      onShift: recording ? null : (ms) => _shift(t, ms),
                    ),
                  _backingRow(enabled: idle),
                  _latencyRow(s),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                children: [
                  _statusLine(),
                  if (picked != null && _mode == _Mode.idle)
                    _pickButtons(picked)
                  else
                    _buttons(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pickHeader(Set<String> picked) {
    final all = picked.length == _tracks.length;
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          IconButton(
            tooltip: '선택 끝내기',
            onPressed: _endPick,
            icon: const Icon(Icons.close_rounded, size: 22),
          ),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text('${picked.length}개 선택',
                  style: krStyle(20, weight: FontWeight.w800)),
            ),
          ),
          TextButton(
            onPressed: () => setState(
                () => _picked = all ? null : {for (final t in _tracks) t.id}),
            child: Text(all ? '모두 해제' : '모두 선택'),
          ),
        ],
      ),
    );
  }

  /// 고르기는 여러 트랙을 한 번에 지울 때만 쓴다. 골라 듣기는 트랙의 S 로 한다.
  Widget _pickButtons(Set<String> picked) {
    final n = _tracks.where((t) => picked.contains(t.id) && _canDelete(t)).length;
    return SizedBox(
      width: double.infinity,
      child: PillButton(
        label: picked.isEmpty
            ? '지울 트랙을 골라 주세요'
            : n == 0
                ? '지울 수 있는 트랙이 없어요'
                : '트랙 $n개 삭제',
        icon: Icons.delete_outline_rounded,
        color: HapjuColors.danger,
        onPressed: n > 0 && !_sharing ? _deletePicked : null,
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
          if (_tracks.isNotEmpty && _mode == _Mode.idle)
            PopupMenuItem(
                value: () => setState(() => _picked = <String>{}),
                child: const Text('트랙 지우기')),
          if (_isLeader)
            PopupMenuItem(value: _editSettings, child: const Text('방 설정')),
          if (canDeleteRoom)
            PopupMenuItem(
                value: _deleteRoom,
                child: Text(_bandRoom == null ? '녹음 모두 삭제' : '방 지우기')),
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

  /// 방 설정 요약과 지금 들어와 있는 사람
  Widget _summary(AppState s) {
    final st = _st;
    final people = _bandRoom == null ? const <String>[] : s.peopleIn(_room.id);
    final parts = [
      '${st.bpm} BPM · ${st.timeSignature.label}',
      '카운트 ${st.countIn}',
      if (st.song != null && st.firstBeatMs > 0)
        '첫 박 ${formatMs(st.firstBeatMs)}',
      if (st.lead > 0) '미리 틀기 ${st.lead}박',
      if (st.loopReady) '${st.loopFromBar}–${st.loopToBar}마디',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Text(
          [parts.join(' · '), if (people.isNotEmpty) '${people.join(', ')} 연습 중']
              .join('\n'),
          style: krStyle(12, color: HapjuColors.textMuted, height: 1.4)),
    );
  }

  /// 같이 듣기 고르기
  Widget _backingRow({required bool enabled}) {
    Widget chip(String label, bool value, ValueChanged<bool> onChanged) =>
        FilterChip(
          label: Text(label),
          selected: value,
          showCheckmark: false,
          onSelected: enabled
              ? (v) => setState(() {
                    _backingTouched = true;
                    onChanged(v);
                  })
              : null,
          labelStyle: krStyle(13,
              weight: FontWeight.w700,
              color: value ? HapjuColors.onAccent : HapjuColors.textSub),
          selectedColor: HapjuColors.ensemble,
          backgroundColor: Colors.transparent,
          shape: StadiumBorder(
            side: BorderSide(
                color: value ? HapjuColors.ensemble : HapjuColors.lineStrong),
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: HapjuColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('같이 듣기', style: krStyle(15, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              chip('녹음된 트랙', _useTracks, (v) => _useTracks = v),
              chip('메트로놈', _useClick, (v) => _useClick = v),
              if (_hasVideo) chip('유튜브 원곡', _useVideo, (v) => _useVideo = v),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buttons() {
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
            label: '재생',
            icon: Icons.play_arrow_rounded,
            color: HapjuColors.text,
            onPressed: _loaded && !_sharing ? _play : null,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: PillButton(
            label: '녹음',
            icon: Icons.mic_rounded,
            color: HapjuColors.ensemble,
            onPressed:
                _loaded && !_sharing ? () => _play(record: true) : null,
          ),
        ),
      ],
    );
  }
}
