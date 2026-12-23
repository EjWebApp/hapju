import 'package:flutter/material.dart';

import '../backend/backend.dart';
import '../models/recording.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/common.dart';
import 'room_screen.dart';

/// 내 녹음: 밴드 합주방이 아닌 녹음 (개인 연습에서 녹음한 것, 웹에서 만든 방)
class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({super.key});

  @override
  State<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends State<RecordingsScreen> {
  List<RecRoom>? _rooms;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final b = AppScope.read(context).backend;
    if (b == null) return;
    String? error;
    List<RecRoom>? rooms;
    try {
      rooms = await b.rooms();
    } on BackendNotReady {
      error = '서버에 녹음 기능이 아직 설정되지 않았어요';
    } on BackendError catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _rooms = rooms ?? _rooms;
      _error = error;
    });
  }

  static String _date(DateTime? d) =>
      d == null ? '' : '${d.year}. ${d.month}. ${d.day}. · ';

  String? get _note {
    if (_error != null) return _error;
    final rooms = _rooms;
    if (rooms == null) return '불러오는 중…';
    return rooms.isEmpty ? '아직 녹음이 없어요.\n개인 연습의 [녹음]으로 녹음해 보세요.' : null;
  }

  @override
  Widget build(BuildContext context) {
    final note = _note;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(8, 8, 20, 0),
              child: BackHeader(title: '내 녹음'),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  children: [
                    if (note != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(note,
                            style: krStyle(14, color: HapjuColors.textMuted)),
                      ),
                    for (final r in _rooms ?? const <RecRoom>[])
                      SettingRow(
                        height: 68,
                        label: r.title,
                        sub: '${_date(r.createdAt)}트랙 ${r.trackCount}개',
                        trailing: const Icon(Icons.chevron_right,
                            color: HapjuColors.textMuted, size: 20),
                        onTap: () async {
                          await openRoom(context, r);
                          await _load();
                        },
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
