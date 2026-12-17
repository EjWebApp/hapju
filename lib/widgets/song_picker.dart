import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../backend/backend.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import 'common.dart';
import 'video_panel.dart';

/// 링크로 곡을 만든다. 제목은 유튜브에서 가져온다. 링크가 아니면 null.
Future<Song?> songFromLink(String link) async {
  final id = VideoPanel.idFrom(link.trim());
  if (id == null) return null;
  var title = '유튜브 영상';
  try {
    final r = await http
        .get(Uri.https('www.youtube.com', '/oembed', {
          'format': 'json',
          'url': 'https://www.youtube.com/watch?v=$id',
        }))
        .timeout(const Duration(seconds: 6));
    if (r.statusCode == 200) {
      final t = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['title'];
      if (t is String && t.isNotEmpty) title = t;
    }
  } catch (_) {
    // 제목을 못 가져와도 재생에는 문제가 없다.
  }
  return Song(title: title, videoId: id);
}

/// 곡 고르기: 유튜브 링크 또는 기존 웹에 저장한 '내 노래'
Future<Song?> pickSong(BuildContext context) => showModalBottomSheet<Song>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _SongPicker(),
    );

class _SongPicker extends StatefulWidget {
  const _SongPicker();

  @override
  State<_SongPicker> createState() => _SongPickerState();
}

class _SongPickerState extends State<_SongPicker> {
  final _link = TextEditingController();
  late final Future<List<Song>> _songs = AppScope.read(context).librarySongs();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final song = await songFromLink(_link.text);
    if (!mounted) return;
    if (song != null) {
      Navigator.pop(context, song);
    } else {
      setState(() {
        _busy = false;
        _error = '유튜브 링크가 아니에요';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 12 + media.viewInsets.bottom),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('곡 고르기', style: krStyle(18, weight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(
              controller: _link,
              keyboardType: TextInputType.url,
              onSubmitted: (_) => _load(),
              style: krStyle(15),
              decoration: InputDecoration(
                hintText: '유튜브 링크 붙여넣기',
                errorText: _error,
                suffixIcon: TextButton(
                  onPressed: _busy ? null : _load,
                  child: Text(_busy ? '찾는 중' : '불러오기',
                      style: krStyle(14, weight: FontWeight.w700)),
                ),
              ),
            ),
            const SectionLabel('내 노래'),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: media.size.height * 0.4),
              child: FutureBuilder<List<Song>>(
                future: _songs,
                builder: (context, snap) {
                  if (snap.hasError) {
                    final e = snap.error;
                    return _note(
                        e is BackendError ? e.message : '내 노래를 불러오지 못했어요');
                  }
                  final songs = snap.data;
                  if (songs == null) return _note('불러오는 중…');
                  if (songs.isEmpty) {
                    return _note('hapju 웹에서 저장한 노래가 여기에 나와요');
                  }
                  return ListView(
                    shrinkWrap: true,
                    children: [
                      for (final s in songs)
                        SettingRow(
                          label: s.title,
                          sub: s.bpm == null ? null : '${s.bpm} BPM',
                          onTap: () => Navigator.pop(context, s),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _note(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(text, style: krStyle(14, color: HapjuColors.textMuted)),
      );
}
