import 'package:flutter/material.dart';

import '../audio/beat_engine.dart';
import '../auth/auth_service.dart';
import '../theme/hapju_theme.dart';
import '../widgets/beat_field.dart';
import '../widgets/common.dart';

/// 로그인. 박자 막대가 소리 없이 움직이고 아래에 구글 로그인 버튼 하나만 둔다.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _engine = BeatEngine(audible: false);
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _engine.start(bpm: 72, perBar: 4, countIn: 0, clickAfterCount: false);
  }

  @override
  void dispose() {
    _engine.dispose();
    super.dispose();
  }

  Future<void> _login(AuthService auth) async {
    setState(() => _opening = true);
    await auth.signInWithGoogle();
    // 브라우저에서 그냥 돌아와도 다시 누를 수 있게 바로 풀어 준다.
    if (mounted) setState(() => _opening = false);
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final error =
        auth.enabled ? auth.error : '서버 주소 없이 빌드됐어요. README의 실행 방법을 확인해 주세요.';
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: BeatField(
                engine: _engine,
                beats: 4,
                accent: HapjuColors.ensemble,
                haptic: false,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Hapju', style: numStyle(44, weight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  Text('같은 박자로, 함께',
                      style: krStyle(17, color: HapjuColors.textSub)),
                  const SizedBox(height: 28),
                  PillButton(
                    label: _opening ? '여는 중' : 'Google로 로그인',
                    color: HapjuColors.text,
                    onPressed:
                        _opening || !auth.enabled ? null : () => _login(auth),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(error,
                          textAlign: TextAlign.center,
                          style: krStyle(13, color: HapjuColors.waiting)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
