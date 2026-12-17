import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../main.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/common.dart';

/// C2 합주 준비 (리더): 초대를 보낸 뒤 멤버들의 응답을 기다리는 화면
class LobbyScreen extends StatelessWidget {
  const LobbyScreen({super.key});

  static const accent = HapjuColors.ensemble;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final st = s.settings;
    final total = s.invitedCount;
    final ready = s.acceptedCount;

    final live = s.hosting?.live ?? false;
    // 합주 중에 멤버를 보러 온 것이면 합주로, 아니면 설정으로 돌아간다.
    void back() => live
        ? Navigator.pop(context)
        : Navigator.pushReplacementNamed(context, Routes.setup);

    return PopScope(
      canPop: live,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '뒤로',
                      onPressed: back,
                      icon: const Icon(Icons.arrow_back_ios_new_rounded,
                          size: 20),
                    ),
                    const Spacer(),
                    Text('합주 준비 · 리더',
                        style: krStyle(13, color: HapjuColors.textSub)),
                    const Spacer(),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(st.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: krStyle(28,
                      weight: FontWeight.w800, letterSpacing: -0.03)),
              const SizedBox(height: 2),
              Row(
                children: [
                  Text('${st.bpm} BPM · 카운트 ${st.countIn}',
                      style: krStyle(14, color: HapjuColors.textMuted)),
                  if (!live)
                    TextButton(
                      onPressed: back,
                      child: Text('변경',
                          style: krStyle(14, weight: FontWeight.w600)
                              .copyWith(decoration: TextDecoration.underline)),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('$ready',
                      style: numStyle(96,
                          weight: FontWeight.w900, color: accent, height: 0.9)),
                  Text('/$total',
                      style: numStyle(32,
                          weight: FontWeight.w600,
                          color: HapjuColors.textMuted)),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('준비됨',
                        style: krStyle(15,
                            weight: FontWeight.w500,
                            color: HapjuColors.textSub)),
                  ),
                  const Spacer(),
                  OutlinePill(label: '다시 초대', onPressed: s.reinvite),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  for (var i = 0; i < total; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: Container(
                        height: 4,
                        color: i < ready ? accent : HapjuColors.surface3,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),
              for (final m in s.members) _MemberStatusRow(member: m),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: PillButton(
            label: live
                ? '합주로 돌아가기'
                : ready == 0
                    ? '혼자 시작'
                    : '$ready명과 합주 시작',
            icon: Icons.play_arrow_rounded,
            color: accent,
            onPressed: live
                ? back
                : () {
                    s.startSession();
                    Navigator.pushReplacementNamed(context, Routes.leaderPlay);
                  },
          ),
        ),
      ),
    );
  }
}

class _MemberStatusRow extends StatelessWidget {
  const _MemberStatusRow({required this.member});

  final Member member;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    final muted = member.status == InviteStatus.declined ||
        member.status == InviteStatus.none ||
        !member.online;

    Widget dot;
    Widget trailing;
    switch (member.status) {
      case InviteStatus.accepted:
        dot = const StatusDot(HapjuColors.ok, size: 10);
        trailing = Text('수락',
            style: krStyle(14, weight: FontWeight.w600, color: HapjuColors.ok));
      case InviteStatus.pending:
        dot = const StatusDot(HapjuColors.waiting, size: 10);
        trailing = Text('응답 대기',
            style: krStyle(14,
                weight: FontWeight.w600, color: HapjuColors.waiting));
      case InviteStatus.declined:
        dot = const StatusDot(Color(0xFF5A5A5A), size: 10, hollow: true);
        trailing = Text('거절', style: krStyle(14, color: HapjuColors.textMuted));
      case InviteStatus.expired:
        dot = const StatusDot(HapjuColors.surface3, size: 10);
        trailing = member.online
            ? OutlinePill(
                label: '응답 없음 · 다시', onPressed: () => s.inviteOne(member.id))
            : Text('응답 없음', style: krStyle(13, color: HapjuColors.textMuted));
      case InviteStatus.none:
        dot = const StatusDot(HapjuColors.surface3, size: 10);
        trailing = member.online
            ? OutlinePill(label: '초대', onPressed: () => s.inviteOne(member.id))
            : _CallButton(
                onPressed: () => unawaited(SharePlus.instance.share(ShareParams(
                    text:
                        "지금 '${s.band?.name ?? ''}' 합주를 열었어요. Hapju 앱을 켜면 바로 들어올 수 있어요."))));
    }

    return Container(
      height: 60,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: HapjuColors.line)),
      ),
      child: Row(
        children: [
          dot,
          const SizedBox(width: 14),
          Text(member.name,
              style: krStyle(17,
                  weight: FontWeight.w700,
                  color: muted ? HapjuColors.textMuted : HapjuColors.text)),
          const SizedBox(width: 6),
          Text(
              [
                if (member.part.isNotEmpty) member.part,
                if (!member.online) '미접속'
              ].join(' · '),
              style: krStyle(13, color: HapjuColors.textMuted)),
          const Spacer(),
          trailing,
        ],
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.ios_share_rounded, size: 16),
        label: Text('메시지로 부르기', style: krStyle(13, weight: FontWeight.w600)),
        style: FilledButton.styleFrom(
          backgroundColor: HapjuColors.surface2,
          foregroundColor: HapjuColors.text,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
      ),
    );
  }
}
