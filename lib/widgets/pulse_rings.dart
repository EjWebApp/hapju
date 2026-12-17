import 'package:flutter/material.dart';

/// 가운데 [child] 주위로 원이 박자에 맞춰 퍼져 나가는 효과.
/// 홈(접속 인원)과 초대장(리더 아바타)에 쓴다.
class PulseRings extends StatefulWidget {
  const PulseRings({
    super.key,
    required this.color,
    required this.size,
    required this.child,
    this.rings = 2,
    this.period = const Duration(milliseconds: 2400),
    this.maxScale = 1.55,
  });

  final Color color;
  final double size;
  final Widget child;
  final int rings;
  final Duration period;
  final double maxScale;

  @override
  State<PulseRings> createState() => _PulseRingsState();
}

class _PulseRingsState extends State<PulseRings>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.period)..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final box = widget.size * widget.maxScale;
    return SizedBox(
      width: box,
      height: box,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (!reduceMotion)
            AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    for (var i = 0; i < widget.rings; i++)
                      _ring((_c.value + i / widget.rings) % 1.0),
                  ],
                );
              },
            ),
          SizedBox(
              width: widget.size, height: widget.size, child: widget.child),
        ],
      ),
    );
  }

  Widget _ring(double t) {
    // 0~0.7 구간에서 퍼지며 사라지고, 나머지는 쉰다.
    final p = (t / 0.7).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(p);
    final scale = 1 + (widget.maxScale - 1) * eased;
    final opacity = t > 0.7 ? 0.0 : 0.6 * (1 - p);
    return Opacity(
      opacity: opacity,
      child: Transform.scale(
        scale: scale,
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: widget.color, width: 2),
          ),
        ),
      ),
    );
  }
}
