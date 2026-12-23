import 'dart:async';

import 'package:flutter/material.dart';

import '../audio/beat_engine.dart';
import '../models/models.dart';
import '../models/recording.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/beat_field.dart';
import '../widgets/common.dart';
import '../widgets/song_picker.dart';
import '../widgets/video_panel.dart';
import 'recordings_screen.dart';
import 'room_screen.dart';
import '../widgets/screen_adjust_row.dart';

enum SoloSource { youtube, metronome }

/// C6/C7 개인 연습. 연속 연습 일수가 3일 이상이면 포인트 색이 라임으로 바뀐다.
class SoloScreen extends StatefulWidget {
  const SoloScreen({super.key});

  @override
  State<SoloScreen> createState() => _SoloScreenState();
}

class _SoloScreenState extends State<SoloScreen> {
  SoloSource _source = SoloSource.youtube;
  final _link = TextEditingController();
  final _videoKey = GlobalKey<VideoPanelState>();
  final _engine = BeatEngine();
  late final AppState _state = AppScope.read(context);

  bool _loading = false;
  bool _loop = false;
  int _loopStart = 0;
  int _loopEnd = 0;
  int _syncMs = 0;

  bool _playing = false;
  bool _songStarted = false;
  double _resumeAt = 0;
  Timer? _watch;
  final _practice = Stopwatch();

  bool get _loopReady => _loop && _loopEnd > _loopStart;
  bool get _hasVideo => _source == SoloSource.youtube && _state.solo != null;

  @override
  void initState() {
    super.initState();
    final song = _state.solo;
    if (song == null) return;
    _link.text = song.url;
    _applySong(song);
  }

  @override
  void dispose() {
    _watch?.cancel();
    _engine.dispose();
    _link.dispose();
    _savePractice();
    super.dispose();
  }

  void _savePractice() {
    _practice.stop();
    final sec = _practice.elapsed.inSeconds;
    _practice.reset();
    // 화면이 닫히는 중에도 불리므로 화면 갱신은 다음 차례로 미룬다.
    if (sec > 0) scheduleMicrotask(() => unawaited(_state.addPractice(sec)));
  }

  void _applySong(Song song) {
    _loopStart = song.startSec;
    _loopEnd = song.endSec;
    _loop = song.endSec > song.startSec;
    _resumeAt = song.startSec.toDouble();
  }

  Future<void> _useSong(Song song) async {
    await _stop();
    if (!mounted) return;
    _link.text = song.url;
    setState(() {
      _source = SoloSource.youtube;
      _applySong(song);
    });
    _state.setSoloSong(song);
  }

  Future<void> _load() async {
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    final song = await songFromLink(_link.text);
    if (!mounted) return;
    setState(() => _loading = false);
    if (song == null) {
      showNotice(context, '유튜브 링크가 아니에요');
      return;
    }
    await _useSong(song);
  }

  Future<void> _togglePlay() async {
    if (_playing) {
      await _stop();
      return;
    }
    if (_source == SoloSource.youtube && _state.solo == null) {
      showNotice(context, '유튜브 링크를 먼저 불러와 주세요');
      return;
    }
    _practice.start();
    _play();
  }

  /// 지금 곡과 템포로 녹음 방을 연다.
  Future<void> _openRecording() async {
    final song = _source == SoloSource.youtube ? _state.solo : null;
    if (_source == SoloSource.youtube && song == null) {
      showNotice(context, '유튜브 링크를 먼저 불러와 주세요');
      return;
    }
    await _stop();
    if (!mounted) return;
    await openRoom(
      context,
      RecRoom.draft(
        title: song?.title ?? '메트로놈',
        videoId: song?.videoId,
        bpm: _state.soloBpm,
        beats: 4,
        startSec: song == null ? 0 : _loopStart.toDouble(),
      ),
    );
  }

  /// 카운트를 세고 영상을 튼다. 메트로놈이면 카운트 뒤에도 계속 울린다.
  void _play() {
    final video = _hasVideo;
    final from = _loopReady ? _loopStart.toDouble() : _resumeAt;
    _songStarted = false;
    setState(() => _playing = true);
    unawaited(_videoKey.currentState?.pause());
    unawaited(_engine.start(
      bpm: _state.soloBpm,
      perBar: 4,
      countIn: _state.soloCountIn,
      clickAfterCount: !video,
      songOffsetSec: video ? _syncMs / 1000 : 0,
      onSong: (late) {
        _songStarted = true;
        if (video) {
          unawaited(_videoKey.currentState?.playFrom(from + late));
        }
      },
    ));
    _watch?.cancel();
    if (video) {
      _watch =
          Timer.periodic(const Duration(milliseconds: 200), (_) => _watchEnd());
    }
  }

  /// 구간 끝이면 처음으로 돌아가 다시 세고, 영상이 끝나면 멈춘다.
  Future<void> _watchEnd() async {
    final v = _videoKey.currentState;
    if (v == null || !_songStarted) return;
    final pos = await v.position();
    if (!mounted || !_playing || !_songStarted) return;
    if (_loopReady && pos != null && pos >= _loopEnd) {
      _play();
    } else if (v.ended) {
      await _stop();
      _resumeAt = 0;
    }
  }

  Future<void> _stop() async {
    if (!_playing) return;
    _watch?.cancel();
    _engine.stop();
    _savePractice();
    setState(() => _playing = false);
    final v = _videoKey.currentState;
    if (v == null) return;
    if (_songStarted) _resumeAt = await v.position() ?? _resumeAt;
    await v.pause();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final accent = HapjuColors.soloAccent(s.streakDays);
    final streak = s.streakDays;
    final done = streak >= 3;
    final hasVideo = _hasVideo;

    return Scaffold(
      body: SafeArea(
        // 화면이 작은 기기에서는 스크롤되도록 SliverFillRemaining 으로 감쌌다.
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 20, 0),
                    child: SizedBox(
                      height: 44,
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: '홈으로',
                            onPressed: () => Navigator.maybePop(context),
                            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                                size: 20),
                          ),
                          Expanded(
                            child: Text('개인 연습',
                                style: krStyle(20,
                                    weight: FontWeight.w800,
                                    letterSpacing: -0.02)),
                          ),
                          OutlinePill(label: '녹음', onPressed: _openRecording),
                          const SizedBox(width: 8),
                          OutlinePill(
                            label: '내 노래',
                            onPressed: () async {
                              final song = await pickSong(context);
                              if (song != null) await _useSong(song);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Column(
                      children: [
                        SegmentedPills<SoloSource>(
                          values: SoloSource.values,
                          selected: _source,
                          labelOf: (v) =>
                              v == SoloSource.youtube ? '유튜브 영상' : '메트로놈만',
                          onChanged: (v) async {
                            await _stop();
                            if (mounted) setState(() => _source = v);
                          },
                        ),
                        if (_source == SoloSource.youtube) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _link,
                                  keyboardType: TextInputType.url,
                                  onSubmitted: (_) => _load(),
                                  style: krStyle(15),
                                  decoration: InputDecoration(
                                    hintText: '유튜브 링크 붙여넣기',
                                    hintStyle: krStyle(15,
                                        color: HapjuColors.textMuted),
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 18, vertical: 14),
                                    enabledBorder: const OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.all(Radius.circular(24)),
                                      borderSide: BorderSide(
                                          color: HapjuColors.lineStrong),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: const BorderRadius.all(
                                          Radius.circular(24)),
                                      borderSide: BorderSide(color: accent),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                height: 48,
                                child: FilledButton(
                                  onPressed: _loading ? null : _load,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: HapjuColors.surface2,
                                    foregroundColor: HapjuColors.text,
                                    shape: const StadiumBorder(),
                                  ),
                                  child: Text(_loading ? '찾는 중' : '불러오기',
                                      style:
                                          krStyle(14, weight: FontWeight.w700)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (hasVideo)
                    VideoPanel(key: _videoKey, videoId: s.solo!.videoId),
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 140),
                      child: BeatField(
                        engine: _engine,
                        beats: 4,
                        accent: accent,
                        numberSize: hasVideo ? 96 : 150,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: Column(
                      children: [
                        TempoControl(
                          bpm: s.soloBpm,
                          onChanged: (v) {
                            s.setSoloBpm(v);
                            _engine.setBpm(s.soloBpm);
                          },
                          onTap: () {
                            s.tapSoloTempo();
                            _engine.setBpm(s.soloBpm);
                          },
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 48,
                          child: CountSelector(
                              value: s.soloCountIn,
                              onChanged: s.setSoloCountIn),
                        ),
                        const SizedBox(height: 4),
                        const Divider(),
                        const ScreenAdjustRow(),
                        if (_source == SoloSource.youtube)
                          SettingRow(
                            label: '구간반복 · 싱크',
                            height: 52,
                            onTap: () => _editLoopSync(context),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                    _loopReady
                                        ? '${formatSec(_loopStart)} – ${formatSec(_loopEnd)}'
                                        : '꺼짐',
                                    style:
                                        krStyle(14, weight: FontWeight.w600)),
                                const Icon(Icons.chevron_right,
                                    color: HapjuColors.textMuted, size: 20),
                              ],
                            ),
                          ),
                        SettingRow(
                          label: '내 녹음',
                          height: 52,
                          onTap: () async {
                            await _stop();
                            if (!context.mounted) return;
                            await Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                    builder: (_) => const RecordingsScreen()));
                          },
                          trailing: const Icon(Icons.chevron_right,
                              color: HapjuColors.textMuted, size: 20),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            StreakBars(
                                days: streak.clamp(0, 3), accent: accent),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      streak == 0
                                          ? '오늘부터 시작해요'
                                          : done
                                              ? '$streak일 연속 달성'
                                              : '연속 $streak일째',
                                      style: krStyle(15,
                                          weight: FontWeight.w700,
                                          color: done
                                              ? HapjuColors.soloStreak
                                              : HapjuColors.text)),
                                  Text(
                                      !s.practicedToday
                                          ? '1분 이상 연습하면 오늘 기록이 남아요'
                                          : done
                                              ? '라임 모드가 켜졌어요'
                                              : '${3 - streak}일 더 하면 라임 모드',
                                      style: krStyle(13,
                                          color: HapjuColors.textMuted)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: PillButton(
                            label: _playing ? '정지' : '카운트 후 재생',
                            icon: _playing
                                ? Icons.stop_rounded
                                : Icons.play_arrow_rounded,
                            color: accent,
                            onPressed: _togglePlay,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editLoopSync(BuildContext context) async {
    final start = TextEditingController(text: formatSec(_loopStart));
    final end = TextEditingController(text: formatSec(_loopEnd));
    final sync = TextEditingController(text: '$_syncMs');
    var loop = _loop;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('구간반복 · 싱크', style: krStyle(18, weight: FontWeight.w800)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title:
                    Text('구간반복', style: krStyle(15, weight: FontWeight.w600)),
                subtitle: Text('끝에 닿으면 시작 위치로 돌아가 카운트 후 다시',
                    style: krStyle(12, color: HapjuColors.textMuted)),
                value: loop,
                onChanged: (v) => setSheet(() => loop = v),
              ),
              Row(
                children: [
                  Expanded(child: _field(start, '시작 (예: 0:32)')),
                  const SizedBox(width: 12),
                  Expanded(child: _field(end, '끝 (예: 0:58)')),
                ],
              ),
              const SizedBox(height: 12),
              _field(sync, '싱크 보정 ms (영상이 늦으면 음수)'),
              const SizedBox(height: 16),
              PillButton(
                label: '적용',
                color:
                    HapjuColors.soloAccent(AppScope.read(context).streakDays),
                height: 56,
                onPressed: () {
                  setState(() {
                    _loop = loop;
                    _loopStart = parseSec(start.text) ?? _loopStart;
                    _loopEnd = parseSec(end.text) ?? _loopEnd;
                    _syncMs = (int.tryParse(sync.text.trim()) ?? _syncMs)
                        .clamp(-2000, 2000);
                    _resumeAt = _loopStart.toDouble();
                  });
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: TextInputType.datetime,
        style: krStyle(15),
        decoration: InputDecoration(labelText: label),
      );
}
