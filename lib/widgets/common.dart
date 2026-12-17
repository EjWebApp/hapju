import 'package:flutter/material.dart';

import '../theme/hapju_theme.dart';

/// 꽉 찬 알약 모양 주요 버튼 (높이 64)
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.color,
    this.onPressed,
    this.icon,
    this.height = 64,
    this.textColor = HapjuColors.onAccent,
  });

  final String label;
  final Color color;
  final Color textColor;
  final IconData? icon;
  final VoidCallback? onPressed;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return SizedBox(
      height: height,
      child: Material(
        color: enabled ? color : HapjuColors.surface3,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon,
                      size: 20,
                      color: enabled ? textColor : HapjuColors.textMuted),
                  const SizedBox(width: 10),
                ],
                Text(
                  label,
                  style: krStyle(17,
                      weight: FontWeight.w800,
                      color: enabled ? textColor : HapjuColors.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 외곽선만 있는 알약 버튼
class OutlinePill extends StatelessWidget {
  const OutlinePill({
    super.key,
    required this.label,
    this.onPressed,
    this.height = 44,
    this.fontSize = 14,
  });

  final String label;
  final VoidCallback? onPressed;
  final double height;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: HapjuColors.text,
          side: const BorderSide(color: HapjuColors.lineStrong),
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          textStyle: krStyle(fontSize, weight: FontWeight.w600),
        ),
        child: Text(label),
      ),
    );
  }
}

/// 동그란 아이콘/글자 버튼 (−, +, 일시정지 등)
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.semanticLabel,
    this.icon,
    this.text,
    this.onPressed,
    this.size = 48,
    this.filled = false,
  });

  final String semanticLabel;
  final IconData? icon;
  final String? text;
  final VoidCallback? onPressed;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? HapjuColors.onAccent : HapjuColors.text;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: SizedBox(
        width: size,
        height: size,
        child: Material(
          color: filled ? HapjuColors.text : Colors.transparent,
          shape: CircleBorder(
            side: filled
                ? BorderSide.none
                : const BorderSide(color: HapjuColors.lineStrong),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Center(
              child: icon != null
                  ? Icon(icon, color: fg, size: size * 0.42)
                  : ExcludeSemantics(
                      child: Text(text ?? '',
                          style:
                              numStyle(20, weight: FontWeight.w600, color: fg)),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// − 100 BPM + TAP
class TempoControl extends StatelessWidget {
  const TempoControl({
    super.key,
    required this.bpm,
    required this.onChanged,
    required this.onTap,
    this.numberColor = HapjuColors.text,
    this.numberSize = 40,
  });

  final int bpm;
  final ValueChanged<int> onChanged;
  final VoidCallback onTap;
  final Color numberColor;
  final double numberSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        RoundButton(
            semanticLabel: 'BPM 1 내리기',
            text: '−',
            onPressed: () => onChanged(bpm - 1)),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('$bpm', style: numStyle(numberSize, color: numberColor)),
              const SizedBox(width: 6),
              Text('BPM',
                  style: numStyle(13,
                      weight: FontWeight.w600,
                      color: HapjuColors.textMuted,
                      letterSpacing: 0)),
            ],
          ),
        ),
        RoundButton(
            semanticLabel: 'BPM 1 올리기',
            text: '+',
            onPressed: () => onChanged(bpm + 1)),
        const SizedBox(width: 8),
        SizedBox(
          height: 48,
          child: FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(
              backgroundColor: HapjuColors.text,
              foregroundColor: HapjuColors.onAccent,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            child: Text('TAP',
                style: numStyle(13,
                    weight: FontWeight.w800,
                    color: HapjuColors.onAccent,
                    letterSpacing: 0.06)),
          ),
        ),
      ],
    );
  }
}

/// 카운트 박 수 선택 (1 2 3 4 8)
class CountSelector extends StatelessWidget {
  const CountSelector({
    super.key,
    required this.value,
    required this.onChanged,
    this.options = const [1, 2, 3, 4, 8],
    this.label = '카운트',
  });

  final int value;
  final ValueChanged<int> onChanged;
  final List<int> options;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
            child: Text(label, style: krStyle(15, weight: FontWeight.w600))),
        for (final o in options)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Semantics(
              selected: o == value,
              button: true,
              label: '카운트 $o박',
              child: SizedBox(
                width: 44,
                height: 44,
                child: Material(
                  color: o == value ? HapjuColors.text : Colors.transparent,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onChanged(o),
                    child: Center(
                      child: ExcludeSemantics(
                        child: Text('$o',
                            style: numStyle(16,
                                weight: o == value
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: o == value
                                    ? HapjuColors.onAccent
                                    : HapjuColors.textMuted,
                                letterSpacing: 0)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 두세 가지 중 하나를 고르는 알약 토글 (유튜브/메트로놈, 4/4·3/4·6/8)
class SegmentedPills<T> extends StatelessWidget {
  const SegmentedPills({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.useNumberFont = false,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;
  final bool useNumberFont;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: const ShapeDecoration(
        color: HapjuColors.surface,
        shape: StadiumBorder(),
      ),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: Semantics(
                selected: v == selected,
                button: true,
                child: Material(
                  color: v == selected ? HapjuColors.text : Colors.transparent,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onChanged(v),
                    child: Center(
                      child: Text(
                        labelOf(v),
                        style: (useNumberFont
                                ? numStyle(15, letterSpacing: 0)
                                : krStyle(14))
                            .copyWith(
                          fontWeight:
                              v == selected ? FontWeight.w800 : FontWeight.w600,
                          color: v == selected
                              ? HapjuColors.onAccent
                              : HapjuColors.textSub,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 아래 구분선이 있는 설정 한 줄
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.label,
    this.sub,
    this.trailing,
    this.onTap,
    this.height = 60,
  });

  final String label;
  final String? sub;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: height),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: HapjuColors.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: krStyle(15, weight: FontWeight.w600)),
                  if (sub != null)
                    Text(sub!,
                        style: krStyle(12, color: HapjuColors.textMuted)),
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

/// 포인트 색 스위치
class AccentSwitch extends StatelessWidget {
  const AccentSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.accent,
    required this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color accent;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      child: Switch(
        value: value,
        onChanged: onChanged,
        activeThumbColor: Colors.white,
        activeTrackColor: accent,
        inactiveThumbColor: HapjuColors.textMuted,
        inactiveTrackColor: HapjuColors.surface3,
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
    );
  }
}

/// 뒤로 가기와 제목이 있는 화면 위쪽
class BackHeader extends StatelessWidget {
  const BackHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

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
          Expanded(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: krStyle(20,
                    weight: FontWeight.w800, letterSpacing: -0.02)),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 32, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(text,
                style: krStyle(13,
                    weight: FontWeight.w600, color: HapjuColors.textMuted)),
          ),
          if (trailing != null)
            Text(trailing!, style: krStyle(13, color: HapjuColors.textMuted)),
        ],
      ),
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot(this.color, {super.key, this.size = 8, this.hollow = false});

  final Color color;
  final double size;
  final bool hollow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: hollow ? null : color,
        border: hollow ? Border.all(color: color, width: 1.5) : null,
      ),
    );
  }
}

/// 머리글자 동그라미
class Avatar extends StatelessWidget {
  const Avatar(
    this.initial, {
    super.key,
    this.size = 28,
    this.color = HapjuColors.surface3,
    this.textColor = HapjuColors.text,
    this.ringColor,
  });

  final String initial;
  final double size;
  final Color color;
  final Color textColor;
  final Color? ringColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border:
            ringColor != null ? Border.all(color: ringColor!, width: 2) : null,
      ),
      child: Text(initial,
          style:
              krStyle(size * 0.4, weight: FontWeight.w800, color: textColor)),
    );
  }
}

/// 개인 연습 연속 기록 막대 3칸
class StreakBars extends StatelessWidget {
  const StreakBars({super.key, required this.days, required this.accent});

  final int days;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Container(
            width: 28,
            height: 8,
            decoration: BoxDecoration(
              color: i < days ? accent : HapjuColors.surface3,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      ],
    );
  }
}

/// 유튜브 썸네일. [videoId] 가 없으면 메트로놈 표시.
class VideoThumb extends StatelessWidget {
  const VideoThumb({super.key, this.videoId});

  final String? videoId;

  @override
  Widget build(BuildContext context) {
    const metronome =
        Icon(Icons.graphic_eq_rounded, color: HapjuColors.textSub, size: 22);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 96,
          height: 54,
          color: HapjuColors.surface2,
          child: videoId == null
              ? metronome
              : Image.network(
                  'https://i.ytimg.com/vi/$videoId/mqdefault.jpg',
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Icon(
                      Icons.play_arrow_rounded,
                      color: HapjuColors.text,
                      size: 22),
                ),
        ),
      ),
    );
  }
}

void showNotice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
