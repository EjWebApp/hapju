import 'package:flutter/material.dart';

import '../models/models.dart';
import '../models/recording.dart';
import '../theme/hapju_theme.dart';
import 'common.dart';

/// 녹음 방의 트랙 한 줄: 듣기, 음소거(M), 솔로(S), 볼륨, 싱크
class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.playing,
    required this.solo,
    required this.canDelete,
    required this.onPlay,
    required this.onMute,
    required this.onSolo,
    required this.onGain,
    required this.onShift,
    required this.onDelete,
  });

  final Track track;
  final bool playing;
  final bool solo;
  final bool canDelete;
  final VoidCallback? onPlay;
  final VoidCallback onMute;
  final VoidCallback onSolo;
  final ValueChanged<double> onGain;

  /// 인자는 옮길 시간(ms)
  final ValueChanged<double>? onShift;
  final VoidCallback onDelete;

  Widget _toggle(String text, String label, bool on, VoidCallback onTap) =>
      Semantics(
        toggled: on,
        child: RoundButton(
            semanticLabel: label,
            text: text,
            size: 40,
            filled: on,
            onPressed: onTap),
      );

  @override
  Widget build(BuildContext context) {
    final ms = track.offsetMs.round();
    final shift = onShift;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: HapjuColors.line)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              RoundButton(
                semanticLabel: playing ? '정지' : '이 트랙만 듣기',
                icon: playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                size: 40,
                onPressed: onPlay,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(track.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: krStyle(15, weight: FontWeight.w600)),
                    Text('테이크 ${track.take} · ${formatSec(track.duration)}',
                        style: krStyle(12, color: HapjuColors.textMuted)),
                  ],
                ),
              ),
              _toggle('M', '음소거', track.muted, onMute),
              const SizedBox(width: 6),
              _toggle('S', '솔로', solo, onSolo),
              if (canDelete)
                IconButton(
                  tooltip: '트랙 삭제',
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded,
                      size: 20, color: HapjuColors.textMuted),
                ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: track.gain.clamp(0.0, 1.5),
                  max: 1.5,
                  activeColor: HapjuColors.ensemble,
                  inactiveColor: HapjuColors.surface3,
                  semanticFormatterCallback: (v) =>
                      '볼륨 ${(v * 100).round()}퍼센트',
                  onChanged: onGain,
                ),
              ),
              RoundButton(
                  semanticLabel: '트랙 10ms 당기기',
                  text: '−',
                  size: 40,
                  onPressed: shift == null ? null : () => shift(-10)),
              SizedBox(
                width: 72,
                child: Text('${ms > 0 ? '+' : ''}$ms ms',
                    textAlign: TextAlign.center,
                    style: numStyle(13,
                        weight: FontWeight.w600, letterSpacing: 0)),
              ),
              RoundButton(
                  semanticLabel: '트랙 10ms 늦추기',
                  text: '+',
                  size: 40,
                  onPressed: shift == null ? null : () => shift(10)),
            ],
          ),
        ],
      ),
    );
  }
}
