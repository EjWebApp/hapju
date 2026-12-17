import 'dart:async';

import 'package:flutter/material.dart';

import '../main.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/common.dart';
import '../widgets/pulse_rings.dart';

/// C3 초대장 (멤버). 리더가 [초대]를 누르면 접속 중인 밴드 멤버에게 뜬다.
/// 남은 시간이 지나면 저절로 닫힌다.
class InviteScreen extends StatefulWidget {
  const InviteScreen({super.key});

  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  static const accent = HapjuColors.ensemble;
  Timer? _timer;
  bool _closing = false;

  /// 닫히는 동안에도 내용이 사라지지 않게 마지막 초대장을 들고 있는다.
  Invite? _invite;

  int get _left {
    final ms =
        _invite?.expiresAt.difference(DateTime.now()).inMilliseconds ?? 0;
    return (ms / 1000).ceil().clamp(0, 99);
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_left <= 0 && !_closing) {
        AppScope.read(context).expireInvite();
      } else {
        setState(() {});
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final now = AppScope.of(context).invite;
    if (now != null) {
      _invite = now;
    } else if (!_closing) {
      // 시간이 지났거나 리더가 합주를 끝냈다.
      _closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _accept() {
    _closing = true;
    AppScope.read(context).acceptInvite();
    Navigator.pushNamedAndRemoveUntil(
        context, Routes.memberPlay, (r) => r.isFirst);
  }

  void _decline() {
    _closing = true;
    AppScope.read(context).declineInvite();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final session = _invite?.session;
    if (session == null) return const Scaffold();
    final st = session.settings;
    final value = krStyle(16, weight: FontWeight.w700);

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_closing) s.declineInvite();
      },
      child: Scaffold(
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
                      const StatusDot(accent, size: 7),
                      const SizedBox(width: 8),
                      Text('합주 초대',
                          style: krStyle(13, color: HapjuColors.textSub)),
                      const Spacer(),
                      Text('$_left초',
                          semanticsLabel: '$_left초 후 닫힘',
                          style: numStyle(14,
                              weight: FontWeight.w600,
                              color: HapjuColors.textSub,
                              letterSpacing: 0)),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: PulseRings(
                      color: accent,
                      size: 140,
                      rings: 3,
                      maxScale: 1.7,
                      child: Avatar(
                        initialOf(session.leaderName),
                        size: 140,
                        color: accent,
                        textColor: HapjuColors.onAccent,
                      ),
                    ),
                  ),
                ),
                Text('${session.leaderName} 님이\n합주에 불렀어요',
                    textAlign: TextAlign.center,
                    style: krStyle(30,
                        weight: FontWeight.w800,
                        height: 1.33,
                        letterSpacing: -0.03)),
                const SizedBox(height: 28),
                const Divider(),
                _InfoRow('곡', st.title, value),
                _InfoRow('템포', '${st.bpm} BPM', value),
                _InfoRow('밴드', s.band?.name ?? '', value),
                const SizedBox(height: 32),
                Row(
                  children: [
                    SizedBox(
                      width: 120,
                      child: OutlinePill(
                          label: '거절',
                          height: 64,
                          fontSize: 16,
                          onPressed: _decline),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PillButton(
                          label: '합주 참여', color: accent, onPressed: _accept),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value, this.style);

  final String label;
  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: HapjuColors.line)),
      ),
      child: Row(
        children: [
          Text(label, style: krStyle(14, color: HapjuColors.textMuted)),
          const SizedBox(width: 24),
          Expanded(
            child: Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: style),
          ),
        ],
      ),
    );
  }
}
