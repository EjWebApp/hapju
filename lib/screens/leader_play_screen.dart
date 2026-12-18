import 'dart:async';

import 'package:flutter/material.dart';

import '../main.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/common.dart';
import '../widgets/record_row.dart';
import '../widgets/session_stage.dart';
import '../widgets/screen_adjust_row.dart';

/// C4 합주 중 (리더). 박자가 화면 대부분을 채우고, 조작은 아래로 모았다.
class LeaderPlayScreen extends StatefulWidget {
  const LeaderPlayScreen({super.key});

  @override
  State<LeaderPlayScreen> createState() => _LeaderPlayScreenState();
}

class _LeaderPlayScreenState extends State<LeaderPlayScreen> {
  static const accent = HapjuColors.ensemble;
  final _stage = GlobalKey<SessionStageState>();

  Future<void> _pause(AppState s) async {
    // 멈추는 명령이 늦지 않게 위치는 잠깐만 기다린다.
    final pos = await _stage.currentState
        ?.position()
        .timeout(const Duration(milliseconds: 200), onTimeout: () => null);
    s.pauseAll(atSec: pos);
  }

  Future<void> _play(AppState s) async {
    final problem = await s.playAll();
    if (problem != null && mounted) showNotice(context, problem);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final session = s.hosting;
    if (session == null) return const Scaffold();
    final st = s.settings;
    final accepted = s.acceptedMembers;
    final playing = session.cue != null;
    final request = s.tempoRequest;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmEnd(context, s));
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: LiveHeader(
                  subtitle: 'LIVE · ${s.band?.name ?? ''} · 리더',
                  title: st.title,
                  actionLabel: '종료',
                  accent: accent,
                  onAction: () => _confirmEnd(context, s),
                ),
              ),
              Expanded(
                child:
                    SessionStage(key: _stage, session: session, leader: true),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(
                  children: [
                    if (request != null)
                      SettingRow(
                        label: '${request.name} 님: ${request.bpm} BPM으로 바꿔요',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                                onPressed: () => s.answerTempoRequest(false),
                                child: const Text('거절')),
                            OutlinePill(
                                label: '바꾸기',
                                onPressed: () => s.answerTempoRequest(true)),
                          ],
                        ),
                      ),
                    InkWell(
                      onTap: () => Navigator.pushNamed(context, Routes.lobby),
                      child: SizedBox(
                        height: 44,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                  accepted.isEmpty
                                      ? '아직 들어온 멤버가 없어요'
                                      : '${accepted.length}명 함께하는 중',
                                  style:
                                      krStyle(14, color: HapjuColors.textSub)),
                            ),
                            for (final m in accepted.take(6))
                              Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: Avatar(m.initial,
                                    ringColor: HapjuColors.ok),
                              ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right,
                                color: HapjuColors.textMuted, size: 20),
                          ],
                        ),
                      ),
                    ),
                    RecordRow(session: session, leader: true),
                    const ScreenAdjustRow(),
                    const SizedBox(height: 8),
                    TempoControl(
                      bpm: st.bpm,
                      onChanged: s.setBpm,
                      onTap: s.tapTempo,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: PillButton(
                            label: playing ? '재생 중' : '모두 재생',
                            icon: Icons.play_arrow_rounded,
                            color: accent,
                            onPressed: playing ? null : () => _play(s),
                          ),
                        ),
                        const SizedBox(width: 10),
                        RoundButton(
                          semanticLabel: '처음으로',
                          icon: Icons.skip_previous_rounded,
                          size: 64,
                          onPressed: () =>
                              s.pauseAll(atSec: st.playFromSec.toDouble()),
                        ),
                        const SizedBox(width: 10),
                        RoundButton(
                          semanticLabel: '일시정지',
                          icon: Icons.pause_rounded,
                          size: 64,
                          onPressed: playing ? () => _pause(s) : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmEnd(BuildContext context, AppState s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('합주를 끝낼까요?', style: krStyle(18, weight: FontWeight.w800)),
        content: Text('멤버 모두의 합주 화면이 닫혀요.',
            style: krStyle(14, color: HapjuColors.textSub)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('계속하기')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('끝내기')),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      Navigator.popUntil(context, (r) => r.isFirst);
      s.endSession();
    }
  }
}

/// 합주 화면 위쪽: LIVE 표시, 곡 제목, 오른쪽 버튼 (멤버 화면도 같이 씀)
class LiveHeader extends StatelessWidget {
  const LiveHeader({
    super.key,
    required this.subtitle,
    required this.title,
    required this.actionLabel,
    required this.accent,
    required this.onAction,
  });

  final String subtitle;
  final String title;
  final String actionLabel;
  final Color accent;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  StatusDot(accent, size: 7),
                  const SizedBox(width: 8),
                  Text(subtitle,
                      style: krStyle(13, color: HapjuColors.textSub)),
                ],
              ),
              const SizedBox(height: 4),
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: numStyle(26, letterSpacing: -0.03)),
            ],
          ),
        ),
        OutlinePill(label: actionLabel, onPressed: onAction),
      ],
    );
  }
}
