import 'package:flutter/material.dart';

import '../auth/auth_service.dart';
import '../main.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/common.dart';
import '../widgets/pulse_rings.dart';
import 'band_sheets.dart';
import 'recordings_screen.dart';

/// C1 홈
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final auth = AuthScope.of(context);
    final account = auth.account;
    final ongoing = s.ongoing;
    final solo = s.solo;
    final streak = s.streakDays;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    Text('Hapju', style: numStyle(19, letterSpacing: -0.03)),
                    const Spacer(),
                    if (s.band != null)
                      TextButton(
                        onPressed: () => showBandSheet(context),
                        style: TextButton.styleFrom(
                            foregroundColor: HapjuColors.text),
                        child: Row(
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 160),
                              child: Text(s.band!.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: krStyle(15, weight: FontWeight.w500)),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.expand_more, size: 18),
                          ],
                        ),
                      ),
                    if (account != null)
                      IconButton(
                        tooltip: '내 계정',
                        onPressed: () => _showAccount(context, auth, account),
                        icon: Avatar(
                            String.fromCharCode(account.name.runes.first),
                            size: 30),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: s.band == null ? _NoBand(s) : _Online(s),
                ),
              ),
              if (ongoing != null)
                SettingRow(
                  label: '${ongoing.leaderName} 님의 합주가 열려 있어요',
                  sub: ongoing.settings.title,
                  trailing: OutlinePill(
                    label: '참여',
                    onPressed: () {
                      s.joinSession(ongoing);
                      Navigator.pushNamed(context, Routes.memberPlay);
                    },
                  ),
                ),
              if (solo != null)
                SettingRow(
                  height: 64,
                  label: solo.title,
                  sub: '이어서',
                  onTap: () => Navigator.pushNamed(context, Routes.solo),
                  trailing: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text('${s.soloBpm} BPM',
                        style: numStyle(15,
                            weight: FontWeight.w400,
                            color: HapjuColors.textMuted,
                            letterSpacing: 0)),
                  ),
                ),
              SettingRow(
                label: '녹음',
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => const RecordingsScreen())),
                trailing: const Icon(Icons.chevron_right,
                    color: HapjuColors.textMuted, size: 20),
              ),
              const SizedBox(height: 24),
              _ModeButton(
                label: '합주',
                trailing: Text('멤버 부르기',
                    style: krStyle(14,
                        weight: FontWeight.w600, color: HapjuColors.onAccent)),
                filled: HapjuColors.ensemble,
                onTap: () {
                  if (s.band == null) {
                    showNotice(context, '먼저 밴드를 만들거나 들어가 주세요');
                    return;
                  }
                  s.prepareInvites();
                  Navigator.pushNamed(context, Routes.setup);
                },
              ),
              const SizedBox(height: 10),
              _ModeButton(
                label: '개인 연습',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: StatusDot(
                          i < streak
                              ? HapjuColors.soloStreak
                              : const Color(0xFF5A5A5A),
                          hollow: i >= streak,
                        ),
                      ),
                    const SizedBox(width: 8),
                    Text(streak == 0 ? '오늘 시작' : '$streak일 연속',
                        style: krStyle(14,
                            weight: FontWeight.w500,
                            color: HapjuColors.textSub)),
                  ],
                ),
                onTap: () => Navigator.pushNamed(context, Routes.solo),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAccount(BuildContext context, AuthService auth, Account account) {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(account.name, style: krStyle(18, weight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(account.email,
                  style: krStyle(14, color: HapjuColors.textMuted)),
              const SizedBox(height: 12),
              SettingRow(
                label: '로그아웃',
                trailing: const Icon(Icons.logout_rounded,
                    size: 20, color: HapjuColors.textSub),
                onTap: () {
                  Navigator.pop(context);
                  auth.signOut();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 밴드가 있을 때: 지금 접속한 사람 수
class _Online extends StatelessWidget {
  const _Online(this.s);
  final AppState s;

  @override
  Widget build(BuildContext context) {
    return PulseRings(
      color: HapjuColors.ensemble,
      size: 220,
      child: Material(
        color: const Color(0xFF141414),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showBandSheet(context),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: '${s.onlineCount}',
                      style: numStyle(88,
                          weight: FontWeight.w900,
                          letterSpacing: -0.05,
                          height: 1)),
                  TextSpan(
                      text: '/${s.bandSize}',
                      style: numStyle(32,
                          weight: FontWeight.w600,
                          color: HapjuColors.textMuted)),
                ]),
              ),
              const SizedBox(height: 4),
              Text(s.connected ? '명 접속 중' : '연결하는 중',
                  style: krStyle(14, color: HapjuColors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 밴드가 없을 때: 만들거나 들어가기
class _NoBand extends StatelessWidget {
  const _NoBand(this.s);
  final AppState s;

  @override
  Widget build(BuildContext context) {
    if (s.loading) return const CircularProgressIndicator(strokeWidth: 2);
    final problem = s.setupNeeded
        ? '서버에 밴드 기능이 아직 설정되지 않았어요.\n개인 연습은 지금 쓸 수 있어요.'
        : s.loadError;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(problem == null ? '함께할 밴드가\n아직 없어요' : '밴드를\n불러오지 못했어요',
            textAlign: TextAlign.center,
            style: krStyle(26,
                weight: FontWeight.w800, height: 1.35, letterSpacing: -0.03)),
        const SizedBox(height: 10),
        Text(problem ?? '밴드를 만들고 초대 코드를 보내 보세요',
            textAlign: TextAlign.center,
            style: krStyle(14, color: HapjuColors.textSub)),
        const SizedBox(height: 24),
        if (problem != null)
          OutlinePill(label: '다시 시도', onPressed: s.refreshBands)
        else
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              OutlinePill(
                  label: '밴드 만들기',
                  onPressed: () => showBandForm(context, join: false)),
              OutlinePill(
                  label: '초대 코드 입력',
                  onPressed: () => showBandForm(context, join: true)),
            ],
          ),
      ],
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.label,
    required this.trailing,
    required this.onTap,
    this.filled,
  });

  final String label;
  final Widget trailing;
  final VoidCallback onTap;
  final Color? filled;

  @override
  Widget build(BuildContext context) {
    final isFilled = filled != null;
    return SizedBox(
      height: 76,
      child: Material(
        color: filled ?? Colors.transparent,
        shape: StadiumBorder(
          side: isFilled
              ? BorderSide.none
              : const BorderSide(color: HapjuColors.text, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Row(
              children: [
                Expanded(
                  child: Text(label,
                      style: krStyle(22,
                          weight: FontWeight.w800,
                          letterSpacing: -0.02,
                          color: isFilled
                              ? HapjuColors.onAccent
                              : HapjuColors.text)),
                ),
                trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
