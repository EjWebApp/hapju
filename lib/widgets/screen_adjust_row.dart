import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'common.dart';

/// 화면 박자를 소리에 맞추는 줄. 블루투스 이어폰은 소리가 늦게 들려서
/// 자동으로 늦춰 보여 주는데, 그래도 화면이 빠르면 여기서 더 늦춘다.
class ScreenAdjustRow extends StatefulWidget {
  const ScreenAdjustRow({super.key});

  @override
  State<ScreenAdjustRow> createState() => _ScreenAdjustRowState();
}

class _ScreenAdjustRowState extends State<ScreenAdjustRow> {
  void _add(int ms) {
    final s = AppScope.read(context);
    setState(() => s.setScreenAdjust(s.screenAdjustMs + ms));
  }

  @override
  Widget build(BuildContext context) {
    final ms = AppScope.read(context).screenAdjustMs;
    return SettingRow(
      label: '화면 보정 ${ms > 0 ? '+' : ''}$ms ms',
      sub: '화면 박자가 소리보다 빠르면 올리세요',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RoundButton(
              semanticLabel: '화면 보정 20ms 줄이기',
              text: '−',
              size: 44,
              onPressed: () => _add(-20)),
          const SizedBox(width: 8),
          RoundButton(
              semanticLabel: '화면 보정 20ms 늘리기',
              text: '+',
              size: 44,
              onPressed: () => _add(20)),
        ],
      ),
    );
  }
}
