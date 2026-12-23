import 'package:flutter/material.dart';

import '../models/recording.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/common.dart';
import 'room_screen.dart';
import 'room_settings_screen.dart';

/// 밴드의 합주방 목록. 멤버는 골라서 아무 때나 들어가고, 리더는 방을 만든다.
class RoomListScreen extends StatefulWidget {
  const RoomListScreen({super.key});

  @override
  State<RoomListScreen> createState() => _RoomListScreenState();
}

class _RoomListScreenState extends State<RoomListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => mounted ? AppScope.read(context).refreshRooms() : null);
  }

  Future<void> _create() async {
    final room = await openRoomSettings(context);
    if (room != null && mounted) await openBandRoom(context, room);
  }

  String? _note(AppState s) {
    if (s.roomsError != null) return s.roomsError;
    if (!s.roomsLoaded) return '불러오는 중…';
    if (s.rooms.isNotEmpty) return null;
    return s.isLeader
        ? '아직 방이 없어요.\n[방 만들기]로 연습할 곡과 설정을 정해 주세요.'
        : '아직 방이 없어요.\n리더가 방을 만들면 여기에 나와요.';
  }

  static String _sub(BandRoom r, List<String> people) {
    final st = r.settings;
    final parts = [
      '${st.bpm} BPM · ${st.timeSignature.label}',
      '녹음 ${r.room.trackCount}개',
      if (people.isNotEmpty) '${people.join(', ')} 연습 중',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final note = _note(s);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 20, 0),
              child: BackHeader(title: '합주 · ${s.band?.name ?? ''}'),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: s.refreshRooms,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  children: [
                    if (note != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(note,
                            style: krStyle(14,
                                color: HapjuColors.textMuted, height: 1.5)),
                      ),
                    for (final r in s.rooms)
                      InkWell(
                        onTap: () => openBandRoom(context, r),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: const BoxDecoration(
                            border: Border(
                                bottom: BorderSide(color: HapjuColors.line)),
                          ),
                          child: Row(
                            children: [
                              VideoThumb(videoId: r.settings.song?.videoId),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(r.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: krStyle(16,
                                            weight: FontWeight.w700)),
                                    const SizedBox(height: 2),
                                    Text(_sub(r, s.peopleIn(r.id)),
                                        maxLines: 2,
                                        style: krStyle(12,
                                            color: HapjuColors.textMuted)),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right,
                                  color: HapjuColors.textMuted, size: 20),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (s.isLeader)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: PillButton(
                  label: '방 만들기',
                  icon: Icons.add_rounded,
                  color: HapjuColors.ensemble,
                  onPressed: _create,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
