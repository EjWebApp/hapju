import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../audio/beat_engine.dart';
import '../theme/hapju_theme.dart';

/// 화면을 채우는 박자 표시. 막대 N칸이 [engine] 의 박자에 맞춰 차례로 켜지고,
/// 1박은 포인트 색, 나머지는 밝은 흰색으로 번쩍인다.
///
/// 멈춰 있으면 모두 꺼진 채 1박 숫자만 흐리게 보인다.
/// 기기의 '동작 줄이기'가 켜져 있으면 번쩍임 없이 칸만 바뀐다.
class BeatField extends StatefulWidget {
  const BeatField({
    super.key,
    required this.engine,
    required this.accent,
    required this.beats,
    this.numberSize = 240,
    this.gap = 3,
    this.haptic = true,
  });

  final BeatEngine engine;
  final Color accent;
  final int beats;
  final double numberSize;
  final double gap;
  final bool haptic;

  @override
  State<BeatField> createState() => _BeatFieldState();
}

class _BeatFieldState extends State<BeatField>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  int _lastBeat = -1;

  @override
  void initState() {
    super.initState();
    widget.engine.addListener(_onEngine);
    _onEngine();
  }

  @override
  void didUpdateWidget(covariant BeatField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.engine != widget.engine) {
      oldWidget.engine.removeListener(_onEngine);
      widget.engine.addListener(_onEngine);
      _onEngine();
    }
  }

  void _onEngine() {
    _lastBeat = -1;
    final run = widget.engine.running;
    if (run && !_ticker.isActive) _ticker.start();
    if (!run && _ticker.isActive) _ticker.stop();
    if (mounted) setState(() {});
  }

  void _onTick(Duration _) {
    setState(() {});
    final p = widget.engine.position;
    if (p.total == _lastBeat) return;
    _lastBeat = p.total;
    if (!widget.haptic || !p.started) return;
    if (p.index == 0) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  @override
  void dispose() {
    widget.engine.removeListener(_onEngine);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final running = widget.engine.running;
    final p = running ? widget.engine.position : null;
    final lit = p != null && p.started;
    final beats = running ? widget.engine.perBar : widget.beats;
    final current = lit ? p.index : 0;

    double intensity;
    if (!lit) {
      intensity = 0;
    } else if (reduceMotion) {
      intensity = 1;
    } else {
      intensity = p.phase < 0.22 ? 1 - p.phase / 0.22 : 0;
    }

    final columns = <Widget>[];
    for (var i = 0; i < beats; i++) {
      final on = i == 0 ? widget.accent : HapjuColors.beatOn;
      final color = i == current
          ? Color.lerp(HapjuColors.beatOff, on, intensity)!
          : HapjuColors.beatOff;
      if (i > 0) columns.add(SizedBox(width: widget.gap));
      columns.add(Expanded(child: ColoredBox(color: color)));
    }

    return Semantics(
      label: '박자 표시, $beats박 중 ${current + 1}박',
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: columns),
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${current + 1}',
                  style: GoogleFonts.interTight(
                    fontSize: widget.numberSize,
                    fontWeight: FontWeight.w900,
                    letterSpacing: widget.numberSize * -0.06,
                    height: 1,
                    foreground: Paint()
                      ..color = lit ? Colors.white : const Color(0x40FFFFFF)
                      ..blendMode = BlendMode.difference,
                  ),
                ),
              ),
            ),
            if (running && p!.counting)
              Positioned(
                left: 0,
                right: 0,
                top: 14,
                child: Text(
                  lit ? '카운트' : '곧 시작해요',
                  textAlign: TextAlign.center,
                  style: krStyle(14, weight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
