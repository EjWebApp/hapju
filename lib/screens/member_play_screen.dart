import 'dart:async';

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/common.dart';
import '../widgets/record_row.dart';
import '../widgets/session_stage.dart';
import 'leader_play_screen.dart';
import '../widgets/screen_adjust_row.dart';

/// C5 합주 중 (멤버). 리더가 조종하는 박자를 따라간다.
/// 내 기기에서 바꿀 수 있는 것은 클릭음 크기와 싱크 보정뿐이고,
/// 리더가 허락했으면 일시정지와 템포 변경을 부탁할 수 있다.
class MemberPlayScreen extends StatefulWidget {
  const MemberPlayScreen({super.key});

  @override
  State<MemberPlayScreen> createState() => _MemberPlayScreenState();
}

class _MemberPlayScreenState extends State<MemberPlayScreen> {
  static const accent = HapjuColors.ensemble;

  final _stage = GlobalKey<SessionStageState>();
  double _clickVolume = 100;
  int _syncMs = 0;
  bool _closing = false;

  /// 닫히는 동안에도 화면이 비지 않게 들고 있는다.
  HostSession? _session;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.of(context);
    if (s.joined != null) {
      _session = s.joined;
    } else if (!_closing) {
      _closing = true;
      final reason = s.closedReason;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (reason != null) showNotice(context, reason);
        Navigator.popUntil(context, (r) => r.isFirst);
      });
    }
  }

  void _leave() {
    _closing = true;
    Navigator.popUntil(context, (r) => r.isFirst);
    AppScope.read(context).leaveSession();
  }

  Future<void> _askTempo(AppState s, int current) async {
    var bpm = current;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title:
              Text('템포 변경 부탁하기', style: krStyle(18, weight: FontWeight.w800)),
          content: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              RoundButton(
                  semanticLabel: 'BPM 5 내리기',
                  text: '−',
                  onPressed: () =>
                      setDialog(() => bpm = (bpm - 5).clamp(30, 300))),
              SizedBox(
                width: 96,
                child: Text('$bpm',
                    textAlign: TextAlign.center, style: numStyle(36)),
              ),
              RoundButton(
                  semanticLabel: 'BPM 5 올리기',
                  text: '+',
                  onPressed: () =>
                      setDialog(() => bpm = (bpm + 5).clamp(30, 300))),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('취소')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('보내기')),
          ],
        ),
      ),
    );
    if (ok != true || bpm == current) return;
    s.askTempo(bpm);
    if (mounted) showNotice(context, '리더에게 보냈어요');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final session = _session;
    if (session == null) return const Scaffold();
    final st = session.settings;
    final playing = session.cue != null;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_closing) {
          _closing = true;
          s.leaveSession();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: LiveHeader(
                  subtitle: 'LIVE · ${s.band?.name ?? ''} · 멤버',
                  title: st.title,
                  actionLabel: '나가기',
                  accent: accent,
                  onAction: _leave,
                ),
              ),
              Expanded(
                child: SessionStage(
                  key: _stage,
                  session: session,
                  volume: _clickVolume / 100,
                  syncMs: _syncMs,
                  numberSize: 260,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Avatar(initialOf(session.leaderName),
                            color: accent, textColor: HapjuColors.onAccent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                              playing
                                  ? '${session.leaderName} 님이 조종 중'
                                  : '${session.leaderName} 님이 시작하기를 기다려요',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: krStyle(14, color: HapjuColors.textSub)),
                        ),
                        Text('${st.bpm}', style: numStyle(22)),
                        const SizedBox(width: 6),
                        Text('BPM · ${st.timeSignature.label}',
                            style: numStyle(12,
                                weight: FontWeight.w600,
                                color: HapjuColors.textMuted,
                                letterSpacing: 0)),
                      ],
                    ),
                    if (st.allowMemberPause || st.allowTempoRequest) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (st.allowMemberPause)
                            Expanded(
                              child: OutlinePill(
                                label: '모두 일시정지',
                                onPressed: playing
                                    ? () async => s.askPause(
                                        await _stage.currentState?.position())
                                    : null,
                              ),
                            ),
                          if (st.allowMemberPause && st.allowTempoRequest)
                            const SizedBox(width: 10),
                          if (st.allowTempoRequest)
                            Expanded(
                              child: OutlinePill(
                                  label: '템포 변경 부탁',
                                  onPressed: () => _askTempo(s, st.bpm)),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    const Divider(),
                    RecordRow(session: session, leader: false),
                    const ScreenAdjustRow(),
                    Row(
                      children: [
                        SizedBox(
                          width: 72,
                          child: Text('클릭음',
                              style: krStyle(14, color: HapjuColors.textSub)),
                        ),
                        Expanded(
                          child: Slider(
                            value: _clickVolume,
                            max: 100,
                            activeColor: accent,
                            inactiveColor: HapjuColors.surface3,
                            onChanged: (v) => setState(() => _clickVolume = v),
                          ),
                        ),
                        SizedBox(
                          width: 32,
                          child: Text('${_clickVolume.round()}',
                              textAlign: TextAlign.right,
                              style: numStyle(15,
                                  weight: FontWeight.w600, letterSpacing: 0)),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('싱크 보정',
                                  style:
                                      krStyle(14, color: HapjuColors.textSub)),
                              Text('다음 재생부터 적용',
                                  style: krStyle(12,
                                      color: HapjuColors.textMuted)),
                            ],
                          ),
                        ),
                        RoundButton(
                          semanticLabel: '싱크 10ms 줄이기',
                          text: '−',
                          size: 44,
                          onPressed: () => setState(() => _syncMs -= 10),
                        ),
                        SizedBox(
                          width: 80,
                          child: Text('${_syncMs > 0 ? '+' : ''}$_syncMs ms',
                              textAlign: TextAlign.center,
                              style: numStyle(16,
                                  weight: FontWeight.w700, letterSpacing: 0)),
                        ),
                        RoundButton(
                          semanticLabel: '싱크 10ms 늘리기',
                          text: '+',
                          size: 44,
                          onPressed: () => setState(() => _syncMs += 10),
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
}
