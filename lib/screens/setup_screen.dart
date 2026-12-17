import 'package:flutter/material.dart';

import '../main.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/common.dart';
import '../widgets/song_picker.dart';

/// C1-1 합주 설정 (리더)
class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  static const accent = HapjuColors.ensemble;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final st = s.settings;
    final invited = s.invitees.length;

    return PopScope(
      // 설정에서 뒤로 나가면 열어 둔 합주도 닫는다.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) s.endSession();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              _Header(bandName: s.band?.name ?? ''),
              const SizedBox(height: 16),
              Text('합주 설정',
                  style: krStyle(30,
                      weight: FontWeight.w800, letterSpacing: -0.03)),

              // 곡
              const SectionLabel('곡'),
              Container(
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
                          Text(st.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: numStyle(16,
                                  weight: FontWeight.w700,
                                  letterSpacing: -0.01)),
                          Text(st.song == null ? '영상 없이 박자만' : '유튜브',
                              style: krStyle(13, color: HapjuColors.textMuted)),
                        ],
                      ),
                    ),
                    if (st.song != null)
                      IconButton(
                        tooltip: '영상 빼고 메트로놈만',
                        onPressed: () => s.setSong(null),
                        icon: const Icon(Icons.close_rounded,
                            size: 20, color: HapjuColors.textMuted),
                      ),
                    OutlinePill(
                        label: st.song == null ? '곡 고르기' : '변경',
                        onPressed: () => _changeSong(context, s)),
                  ],
                ),
              ),

              // 템포
              const SectionLabel('템포'),
              TempoControl(
                bpm: st.bpm,
                numberSize: 56,
                numberColor: accent,
                onChanged: s.setBpm,
                onTap: s.tapTempo,
              ),
              const SizedBox(height: 10),
              SegmentedPills<TimeSignature>(
                values: TimeSignature.common,
                selected: st.timeSignature,
                labelOf: (t) => t.label,
                useNumberFont: true,
                onChanged: (t) => s.update((x) => x.timeSignature = t),
              ),

              // 연주
              const SizedBox(height: 32),
              const Divider(),
              SizedBox(
                height: 60,
                child: CountSelector(
                  value: st.countIn,
                  onChanged: (v) => s.update((x) => x.countIn = v),
                ),
              ),
              const Divider(),
              if (st.song != null)
                SettingRow(
                  label: '시작 위치',
                  trailing: _ValueChevron(formatSec(st.startSec)),
                  onTap: () async {
                    final v = await _askTime(context, '시작 위치', st.startSec);
                    if (v != null) s.update((x) => x.startSec = v);
                  },
                ),
              if (st.song != null)
                SettingRow(
                  label: '구간 반복',
                  onTap: () => _editLoop(context, s),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        st.loopEndSec > st.loopStartSec
                            ? '${formatSec(st.loopStartSec)} – ${formatSec(st.loopEndSec)} · ${st.loopBars}마디'
                            : '구간 정하기',
                        style: numStyle(14,
                            weight: FontWeight.w400,
                            color: HapjuColors.textSub,
                            letterSpacing: 0),
                      ),
                      const SizedBox(width: 4),
                      AccentSwitch(
                        value: st.loop,
                        accent: accent,
                        semanticLabel: '구간 반복',
                        onChanged: (v) {
                          if (v && st.loopEndSec <= st.loopStartSec) {
                            _editLoop(context, s);
                          } else {
                            s.update((x) => x.loop = v);
                          }
                        },
                      ),
                    ],
                  ),
                ),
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
                          onSelected: (_) => s.update((x) => x.click = c),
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

              // 멤버 권한
              const SectionLabel('멤버가 할 수 있는 것'),
              const Divider(),
              SettingRow(
                label: '일시정지',
                trailing: AccentSwitch(
                  value: st.allowMemberPause,
                  accent: accent,
                  semanticLabel: '멤버 일시정지 허용',
                  onChanged: (v) => s.update((x) => x.allowMemberPause = v),
                ),
              ),
              SettingRow(
                label: '템포 변경 요청',
                sub: '요청이 오면 리더가 승인',
                trailing: AccentSwitch(
                  value: st.allowTempoRequest,
                  accent: accent,
                  semanticLabel: '멤버 템포 변경 요청 허용',
                  onChanged: (v) => s.update((x) => x.allowTempoRequest = v),
                ),
              ),

              // 초대할 멤버
              SectionLabel('초대할 멤버', trailing: '$invited명 선택'),
              const Divider(),
              if (s.members.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text('아직 다른 멤버가 없어요. 홈에서 밴드 이름을 눌러 초대 코드를 보내세요.',
                      style: krStyle(14, color: HapjuColors.textMuted)),
                ),
              for (final m in s.members)
                _InviteRow(
                  member: m,
                  checked: m.online && s.invitedIds.contains(m.id),
                  onChanged: () => s.toggleInvite(m.id),
                ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: PillButton(
            label: invited == 0 ? '초대 없이 열기' : '$invited명에게 초대 보내기',
            icon: Icons.send_rounded,
            color: accent,
            onPressed: () {
              s.sendInvites();
              Navigator.pushReplacementNamed(context, Routes.lobby);
            },
          ),
        ),
      ),
    );
  }

  Future<void> _changeSong(BuildContext context, AppState s) async {
    final song = await pickSong(context);
    if (song != null) s.setSong(song);
  }

  Future<void> _editLoop(BuildContext context, AppState s) async {
    final start = await _askTime(context, '구간 시작', s.settings.loopStartSec);
    if (start == null || !context.mounted) return;
    final end = await _askTime(context, '구간 끝', s.settings.loopEndSec);
    if (end == null) return;
    if (end <= start) {
      if (context.mounted) showNotice(context, '끝이 시작보다 뒤여야 해요');
      return;
    }
    s.update((x) {
      x.loopStartSec = start;
      x.loopEndSec = end;
      x.loop = true;
    });
  }
}

Future<int?> _askTime(BuildContext context, String title, int current) async {
  final controller = TextEditingController(text: formatSec(current));
  final text = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title, style: krStyle(18, weight: FontWeight.w800)),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: TextInputType.datetime,
        decoration: const InputDecoration(hintText: '예: 0:32'),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('확인')),
      ],
    ),
  );
  return text == null ? null : parseSec(text);
}

class _Header extends StatelessWidget {
  const _Header({required this.bandName});

  final String bandName;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          IconButton(
            tooltip: '뒤로',
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          ),
          const Spacer(),
          const StatusDot(HapjuColors.ensemble, size: 7),
          const SizedBox(width: 8),
          Text('$bandName · 리더',
              style: krStyle(13, color: HapjuColors.textSub)),
          const Spacer(),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

class _ValueChevron extends StatelessWidget {
  const _ValueChevron(this.value);

  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value,
            style: numStyle(15,
                weight: FontWeight.w400,
                color: HapjuColors.textSub,
                letterSpacing: 0)),
        const SizedBox(width: 4),
        const Icon(Icons.chevron_right, color: HapjuColors.textMuted, size: 20),
      ],
    );
  }
}

class _InviteRow extends StatelessWidget {
  const _InviteRow({
    required this.member,
    required this.checked,
    required this.onChanged,
  });

  final Member member;
  final bool checked;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final online = member.online;
    return InkWell(
      onTap: online ? onChanged : null,
      child: Container(
        height: 56,
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: HapjuColors.line)),
        ),
        child: Row(
          children: [
            Checkbox(
              value: checked,
              onChanged: online ? (_) => onChanged() : null,
              activeColor: HapjuColors.ensemble,
              checkColor: HapjuColors.text,
              side: const BorderSide(color: HapjuColors.lineStrong, width: 1.5),
            ),
            const SizedBox(width: 4),
            Text(member.name,
                style: krStyle(16,
                    weight: FontWeight.w700,
                    color: online ? HapjuColors.text : HapjuColors.textMuted)),
            const SizedBox(width: 6),
            Text(member.part, style: krStyle(13, color: HapjuColors.textMuted)),
            const Spacer(),
            if (online) ...[
              const StatusDot(HapjuColors.ok, size: 7),
              const SizedBox(width: 6),
              Text('접속 중', style: krStyle(13, color: HapjuColors.textSub)),
            ] else
              Text('미접속', style: krStyle(13, color: HapjuColors.textMuted)),
          ],
        ),
      ),
    );
  }
}
