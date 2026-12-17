import 'package:flutter/material.dart';

import '../models/models.dart';
import '../screens/room_screen.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import 'common.dart';

/// 합주 화면의 녹음 줄. 리더는 합주 녹음을, 멤버는 자기 녹음을 켜고 끈다.
class RecordRow extends StatefulWidget {
  const RecordRow({super.key, required this.session, required this.leader});

  final HostSession session;
  final bool leader;

  @override
  State<RecordRow> createState() => _RecordRowState();
}

class _RecordRowState extends State<RecordRow> {
  bool _busy = false;

  Future<void> _set(bool on) async {
    final s = AppScope.read(context);
    setState(() => _busy = true);
    final problem =
        await (widget.leader ? s.setRecording(on) : s.setMyRecording(on));
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) showNotice(context, problem);
  }

  String _hint(bool on) {
    if (on) return '다음 재생부터 녹음해요. 이어폰을 쓰세요';
    if (widget.leader) return '켜면 멤버도 각자 녹음할 수 있어요';
    return widget.session.recording ? '리더가 녹음을 켰어요' : '리더가 녹음을 껐어요';
  }

  @override
  Widget build(BuildContext context) {
    final rec = AppScope.read(context).rec;
    final session = widget.session, room = session.room;
    // 멤버에게는 리더가 녹음을 켠 뒤에만 보인다.
    if (!widget.leader && room == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: rec,
      builder: (context, _) {
        final playing = session.cue != null;
        final on = rec.armed && session.recording;
        final locked = _busy ||
            playing ||
            rec.recording ||
            (!widget.leader && !session.recording);
        return SettingRow(
          label: widget.leader ? '녹음' : '내 연주 녹음',
          sub: rec.message.isEmpty ? _hint(on) : rec.message,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (rec.canRetry)
                OutlinePill(label: '다시 올리기', onPressed: rec.upload)
              else if (room != null)
                OutlinePill(
                  label: '트랙',
                  onPressed: playing ? null : () => openRoom(context, room),
                ),
              const SizedBox(width: 8),
              AccentSwitch(
                semanticLabel: '녹음',
                value: on,
                accent: HapjuColors.ensemble,
                onChanged: locked ? null : _set,
              ),
            ],
          ),
        );
      },
    );
  }
}
