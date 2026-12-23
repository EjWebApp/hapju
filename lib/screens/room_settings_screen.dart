import 'package:flutter/material.dart';

import '../models/models.dart';
import '../models/recording.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/common.dart';
import '../widgets/song_picker.dart';

/// 리더: 합주방을 만들거나([room] 이 null) 설정을 고친다.
/// 저장하면 저장한 방을 돌려준다.
Future<BandRoom?> openRoomSettings(BuildContext context, {BandRoom? room}) =>
    Navigator.push<BandRoom>(
        context,
        MaterialPageRoute<BandRoom>(
            builder: (_) => RoomSettingsScreen(room: room)));

class RoomSettingsScreen extends StatefulWidget {
  const RoomSettingsScreen({super.key, this.room});
  final BandRoom? room;

  @override
  State<RoomSettingsScreen> createState() => _RoomSettingsScreenState();
}

class _RoomSettingsScreenState extends State<RoomSettingsScreen> {
  static const accent = HapjuColors.ensemble;

  late final RoomSettings _st = widget.room?.settings.copy() ?? RoomSettings();
  bool _saving = false;

  bool get _creating => widget.room == null;

  void _set(void Function(RoomSettings s) change) =>
      setState(() => change(_st));

  Future<void> _save() async {
    final s = AppScope.read(context);
    final old = widget.room;
    if (old != null &&
        old.room.trackCount > 0 &&
        _st.breaksTracksOf(old.settings) &&
        !await _confirmBreak(old.room.trackCount)) {
      return;
    }
    setState(() => _saving = true);
    String? problem;
    BandRoom? saved;
    if (old == null) {
      final r = await s.createRoom(_st);
      problem = r.problem;
      saved = r.room;
    } else {
      problem = await s.updateRoom(old, _st);
      saved = BandRoom(
          room: old.room,
          bandId: old.bandId,
          settings: _st.copy(),
          updatedAt: DateTime.now());
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (problem != null) return showNotice(context, problem);
    Navigator.pop(context, saved);
  }

  Future<bool> _confirmBreak(int tracks) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('이미 쌓인 녹음과 어긋나요',
            style: krStyle(18, weight: FontWeight.w800)),
        content: Text(
            '곡이나 템포·박자가 바뀌면 녹음 $tracks개와 박이 맞지 않아요.\n'
            '녹음은 지우지 않으니, 맞지 않는 트랙은 방에서 직접 지워 주세요.',
            style: krStyle(14, color: HapjuColors.textSub)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('그래도 저장')),
        ],
      ),
    );
    return ok == true && mounted;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final st = _st;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(8, 8, 20, 24),
          children: [
            BackHeader(title: _creating ? '방 만들기' : '방 설정'),
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${s.band?.name ?? ''} · 리더',
                      style: krStyle(13, color: HapjuColors.textSub)),

                  // 이름
                  const SectionLabel('방 이름'),
                  SettingRow(
                    label: st.name.isEmpty ? '곡 제목을 써요' : st.name,
                    sub: st.name.isEmpty ? null : '비우면 곡 제목을 써요',
                    trailing: const _Chevron(),
                    onTap: _editName,
                  ),

                  // 곡
                  const SectionLabel('곡'),
                  _songCard(),

                  // 템포
                  const SectionLabel('템포'),
                  TempoControl(
                    bpm: st.bpm,
                    numberSize: 56,
                    numberColor: accent,
                    onChanged: (v) => _set((x) => x.bpm = v.clamp(30, 300)),
                    onTap: () {
                      final bpm = s.tapBpm();
                      if (bpm != null) _set((x) => x.bpm = bpm.clamp(30, 300));
                    },
                  ),
                  const SizedBox(height: 10),
                  SegmentedPills<TimeSignature>(
                    values: TimeSignature.common,
                    selected: st.timeSignature,
                    labelOf: (t) => t.label,
                    useNumberFont: true,
                    onChanged: (t) => _set((x) => x.timeSignature = t),
                  ),
                  const SizedBox(height: 24),
                  const Divider(),
                  SizedBox(
                    height: 60,
                    child: CountSelector(
                      value: st.countIn,
                      onChanged: (v) => _set((x) => x.countIn = v),
                    ),
                  ),
                  const Divider(),

                  if (st.song != null) ..._videoStart(),
                  ..._loop(),

                  SettingRow(
                    label: '클릭음',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final c in ClickSound.values)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: ChoiceChip(
                              label: Text(c.label),
                              selected: st.click == c,
                              showCheckmark: false,
                              onSelected: (_) => _set((x) => x.click = c),
                              labelStyle: krStyle(13,
                                  weight: FontWeight.w700,
                                  color: st.click == c
                                      ? HapjuColors.onAccent
                                      : HapjuColors.textSub),
                              selectedColor: HapjuColors.text,
                              backgroundColor: Colors.transparent,
                              shape: StadiumBorder(
                                side: BorderSide(
                                    color: st.click == c
                                        ? HapjuColors.text
                                        : HapjuColors.lineStrong),
                              ),
                              visualDensity: VisualDensity.compact,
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
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: PillButton(
          label: _saving
              ? '저장하는 중'
              : _creating
                  ? '방 만들기'
                  : '저장',
          icon: _creating ? Icons.add_rounded : Icons.check_rounded,
          color: accent,
          onPressed: _saving ? null : _save,
        ),
      ),
    );
  }

  Widget _songCard() {
    final st = _st;
    return Container(
      height: 80,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: HapjuColors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          VideoThumb(videoId: st.song?.videoId),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(st.song?.title ?? '메트로놈',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: numStyle(16,
                        weight: FontWeight.w700, letterSpacing: -0.01)),
                Text(st.song == null ? '영상 없이 박자만' : '유튜브',
                    style: krStyle(13, color: HapjuColors.textMuted)),
              ],
            ),
          ),
          if (st.song != null)
            IconButton(
              tooltip: '영상 빼고 메트로놈만',
              onPressed: () => _set((x) => x.applySong(null)),
              icon: const Icon(Icons.close_rounded,
                  size: 20, color: HapjuColors.textMuted),
            ),
          OutlinePill(
            label: st.song == null ? '곡 고르기' : '변경',
            onPressed: () async {
              final song = await pickSong(context);
              if (song != null) _set((x) => x.applySong(song));
            },
          ),
        ],
      ),
    );
  }

  /// 유튜브 시작 맞춤: 첫 박 위치와 미리 틀기
  List<Widget> _videoStart() {
    final st = _st;
    final beatMs = (st.beatSec * 1000).round();
    void shift(int ms) => _set((x) => x.firstBeatMs = _max0(x.firstBeatMs + ms));
    return [
      const SectionLabel('유튜브 시작 맞춤'),
      SettingRow(
        label: '첫 박 위치 ${formatMs(st.firstBeatMs)}',
        sub: '영상에서 1마디 1박이 나오는 곳. 카운트가 끝나는 순간과 맞춰요',
        trailing: const _Chevron(),
        onTap: _editFirstBeat,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinePill(label: '−1박', onPressed: () => shift(-beatMs)),
            OutlinePill(label: '+1박', onPressed: () => shift(beatMs)),
            OutlinePill(label: '−10ms', onPressed: () => shift(-10)),
            OutlinePill(label: '+10ms', onPressed: () => shift(10)),
          ],
        ),
      ),
      const Divider(),
      SettingRow(
        label: '미리 틀기 ${st.lead}박',
        sub: st.countIn == 0
            ? '카운트가 없으면 미리 틀 수 없어요'
            : '카운트 마지막 ${st.lead}박 동안 영상을 먼저 틀어요 (먼저 들어가는 곡)',
        trailing: _Stepper(
          name: '미리 틀기',
          onMinus: st.lead > 0 ? () => _set((x) => x.leadBeats = x.lead - 1) : null,
          onPlus: st.lead < st.countIn
              ? () => _set((x) => x.leadBeats = x.lead + 1)
              : null,
        ),
      ),
    ];
  }

  List<Widget> _loop() {
    final st = _st;
    final end = st.loopEndSec;
    return [
      SettingRow(
        label: '구간',
        sub: st.loopReady
            ? '${st.loopFromBar}마디 – ${st.loopToBar}마디'
                ' · ${formatSec(st.entrySec)} – ${formatSec(end!)}'
            : '처음부터 끝까지',
        trailing: AccentSwitch(
          value: st.loop,
          accent: accent,
          semanticLabel: '구간',
          onChanged: (v) => _set((x) => x.loop = v),
        ),
      ),
      if (st.loop) ...[
        SettingRow(
          label: '시작 ${st.loopFromBar}마디',
          trailing: _Stepper(
            name: '구간 시작',
            onMinus: st.loopFromBar > 1
                ? () => _set((x) => x.loopFromBar--)
                : null,
            onPlus: () => _set((x) {
              x.loopFromBar++;
              if (x.loopToBar < x.loopFromBar) x.loopToBar = x.loopFromBar;
            }),
          ),
        ),
        SettingRow(
          label: '끝 ${st.loopToBar}마디',
          trailing: _Stepper(
            name: '구간 끝',
            onMinus: st.loopToBar > st.loopFromBar
                ? () => _set((x) => x.loopToBar--)
                : null,
            onPlus: () => _set((x) => x.loopToBar++),
          ),
        ),
      ],
    ];
  }

  Future<void> _editName() async {
    final text = await _ask('방 이름', _st.name, '예: 주말 합주곡', TextInputType.text);
    if (text != null) _set((x) => x.name = text.trim());
  }

  Future<void> _editFirstBeat() async {
    final text = await _ask('첫 박 위치', formatMs(_st.firstBeatMs), '예: 0:03.250',
        TextInputType.datetime);
    if (text == null) return;
    final ms = parseMs(text);
    if (ms == null) {
      if (mounted) showNotice(context, '분:초.밀리초 형식으로 적어 주세요 (예: 0:03.250)');
      return;
    }
    _set((x) => x.firstBeatMs = ms);
  }

  Future<String?> _ask(
      String title, String current, String hint, TextInputType type) {
    final controller = TextEditingController(text: current);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title, style: krStyle(18, weight: FontWeight.w800)),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 30,
          keyboardType: type,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('확인')),
        ],
      ),
    );
  }
}

int _max0(int v) => v < 0 ? 0 : v;

class _Chevron extends StatelessWidget {
  const _Chevron();

  @override
  Widget build(BuildContext context) =>
      const Icon(Icons.chevron_right, color: HapjuColors.textMuted, size: 20);
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.name, this.onMinus, this.onPlus});

  final String name;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RoundButton(
            semanticLabel: '$name 줄이기', text: '−', size: 44, onPressed: onMinus),
        const SizedBox(width: 8),
        RoundButton(
            semanticLabel: '$name 늘리기', text: '+', size: 44, onPressed: onPlus),
      ],
    );
  }
}
