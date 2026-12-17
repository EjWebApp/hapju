import 'dart:async';

import 'package:flutter/material.dart';

import '../audio/beat_engine.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import 'beat_field.dart';
import 'video_panel.dart';

/// 합주 중 영상과 박자. 리더와 멤버가 같이 쓴다.
/// [HostSession.cue] 가 바뀌면 서버 시각에 맞춰 카운트하고 재생한다.
class SessionStage extends StatefulWidget {
  const SessionStage({
    super.key,
    required this.session,
    this.leader = false,
    this.volume = 1,
    this.syncMs = 0,
    this.numberSize = 240,
  });

  final HostSession session;
  final bool leader;

  /// 클릭음 크기 0~1
  final double volume;

  /// 내 기기만 이만큼 늦게(+) 또는 빠르게(−) 재생한다.
  final int syncMs;
  final double numberSize;

  @override
  State<SessionStage> createState() => SessionStageState();
}

class SessionStageState extends State<SessionStage> {
  final _engine = BeatEngine();
  final _video = GlobalKey<VideoPanelState>();
  int? _cueId;
  Timer? _watch;
  bool _songStarted = false;

  Future<double?> position() async => await _video.currentState?.position();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  @override
  void didUpdateWidget(covariant SessionStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final s = widget.session;
    final st = s.settings;
    _engine
      ..sound = st.click
      ..volume = widget.volume;
    final cue = s.cue;
    if (cue?.id == _cueId) return;
    _cueId = cue?.id;
    _watch?.cancel();
    _songStarted = false;
    unawaited(_video.currentState?.pause());
    if (cue == null) {
      _engine.stop();
      return;
    }
    final state = AppScope.read(context);
    final hasVideo = st.song != null;
    final sync = widget.syncMs / 1000;
    unawaited(_engine.start(
      bpm: st.bpm,
      perBar: st.timeSignature.beats,
      countIn: cue.countIn,
      clickAfterCount: !hasVideo,
      // 영상은 시작 시점만, 메트로놈은 전체를 싱크 보정만큼 옮긴다.
      songOffsetSec: hasVideo ? sync : 0,
      leadSec: () =>
          (cue.startAtMs - state.serverNowMs) / 1000 + (hasVideo ? 0 : sync),
      onSong: (late) {
        _songStarted = true;
        unawaited(_video.currentState?.playFrom(cue.posSec + late));
      },
    ));
    if (widget.leader && hasVideo) {
      _watch = Timer.periodic(
          const Duration(milliseconds: 200), (_) => _watchEnd(cue.id));
    }
  }

  /// 리더 기기가 구간 끝이나 영상 끝을 보고 다음 동작을 정한다.
  Future<void> _watchEnd(int cueId) async {
    final v = _video.currentState;
    if (!_songStarted || v == null) return;
    final st = widget.session.settings;
    final pos = await v.position();
    if (!mounted || _cueId != cueId || pos == null) return;
    final state = AppScope.read(context);
    if (st.loopReady && pos >= st.loopEndSec && pos < st.loopEndSec + 5) {
      _watch?.cancel();
      state.playAll(fromSec: st.loopStartSec.toDouble());
    } else if (v.ended) {
      _watch?.cancel();
      state.pauseAll(atSec: st.playFromSec.toDouble());
    }
  }

  @override
  void dispose() {
    _watch?.cancel();
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.session.settings.song;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (song != null)
          // 합주 중에는 한 기기만 따로 움직이지 않게 영상 조작을 막는다.
          IgnorePointer(
            child: VideoPanel(
                key: _video, videoId: song.videoId, showControls: false),
          ),
        Expanded(
          child: BeatField(
            engine: _engine,
            beats: widget.session.settings.timeSignature.beats,
            accent: HapjuColors.ensemble,
            numberSize: song != null ? 140 : widget.numberSize,
          ),
        ),
      ],
    );
  }
}
