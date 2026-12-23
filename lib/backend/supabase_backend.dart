import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import '../models/recording.dart';
import 'backend.dart';

class SupabaseBackend implements Backend {
  SupabaseBackend(this._client, this.userId);

  final SupabaseClient _client;

  @override
  final String userId;

  Future<T> _guard<T>(Future<T> Function() run,
      {Duration timeout = const Duration(seconds: 15)}) async {
    try {
      return await run().timeout(timeout);
    } on PostgrestException catch (e) {
      // 테이블·함수가 없을 때의 코드
      if (const {'42P01', '42883', 'PGRST202', 'PGRST205'}.contains(e.code)) {
        throw BackendNotReady();
      }
      if (e.message.contains('band not found')) {
        throw const BackendError('그 코드의 밴드를 찾지 못했어요');
      }
      if (e.message.contains('leader only')) {
        throw const BackendError('리더만 할 수 있어요');
      }
      if (e.message.contains('room not found')) {
        throw const BackendError('방을 찾지 못했어요. 리더가 지웠을 수 있어요');
      }
      if (e.message.contains('not a band member')) {
        throw const BackendError('밴드 멤버만 들어갈 수 있어요');
      }
      debugPrint('서버 오류: ${e.code} ${e.message}');
      throw const BackendError('서버에서 처리하지 못했어요. 다시 시도해 주세요');
    } on StorageException catch (e) {
      debugPrint('저장소 오류: ${e.statusCode} ${e.message}');
      throw const BackendError('녹음 파일을 주고받지 못했어요. 다시 시도해 주세요');
    } on BackendError {
      rethrow;
    } catch (e) {
      debugPrint('연결 오류: $e');
      throw const BackendError('인터넷 연결을 확인해 주세요');
    }
  }

  @override
  Future<List<Band>> bands() => _guard(() async {
        final rows = await _client
            .from('bands')
            .select(
                'id, name, code, owner_id, band_members(user_id, name, part, joined_at)')
            .order('created_at');
        return [
          for (final r in rows)
            Band(
              id: r['id'] as String,
              name: r['name'] as String,
              code: r['code'] as String,
              ownerId: r['owner_id'] as String,
              members: [
                for (final m in ([...r['band_members'] as List]..sort((a, b) =>
                    (a['joined_at'] as String)
                        .compareTo(b['joined_at'] as String))))
                  BandMember(
                    id: m['user_id'] as String,
                    name: (m['name'] as String).isEmpty
                        ? '이름 없음'
                        : m['name'] as String,
                    part: m['part'] as String,
                  ),
              ],
            ),
        ];
      });

  @override
  Future<String> createBand(String name, String part) => _guard(() async {
        final r = await _client.rpc<Map<String, dynamic>>('create_band',
            params: {'p_name': name, 'p_part': part});
        return r['id'] as String;
      });

  @override
  Future<String> joinBand(String code, String part) => _guard(() async {
        final r = await _client.rpc<Map<String, dynamic>>('join_band',
            params: {'p_code': code, 'p_part': part});
        return r['id'] as String;
      });

  @override
  Future<void> leaveBand(Band band) => _guard(() async {
        if (band.ownerId == userId) {
          await _client.from('bands').delete().eq('id', band.id);
        } else {
          await _client
              .from('band_members')
              .delete()
              .eq('band_id', band.id)
              .eq('user_id', userId);
        }
      });

  @override
  Future<List<Song>> librarySongs() => _guard(() async {
        final row = await _client
            .from('libraries')
            .select('songs')
            .eq('user_id', userId)
            .maybeSingle();
        final songs = row?['songs'];
        if (songs is! List) return const <Song>[];
        return songs.map(Song.fromLibrary).whereType<Song>().toList();
      });

  @override
  Future<Map<DateTime, int>> practiceDays() => _guard(() async {
        final rows = await _client
            .from('practice_days')
            .select('day, seconds')
            .order('day', ascending: false)
            .limit(400);
        return {
          for (final r in rows)
            DateTime.parse(r['day'] as String): r['seconds'] as int,
        };
      });

  @override
  Future<void> addPractice(DateTime day, int seconds) => _guard(() async {
        await _client.rpc<void>('add_practice', params: {
          'p_day': day.toIso8601String().substring(0, 10),
          'p_seconds': seconds,
        });
      });

  static const _fileTimeout = Duration(minutes: 5);
  static const _roomColumns =
      'id, code, host_id, vid, title, bpm, beats, start_sec, created_at';

  StorageFileApi get _files => _client.storage.from('recordings');

  @override
  Future<RecRoom> createRoom(RecRoom draft) => _guard(() async {
        for (var i = 0;; i++) {
          try {
            final row = await _client
                .from('sessions')
                .insert({
                  'vid': draft.videoId,
                  'title': draft.videoId == null ? '' : draft.title,
                  'bpm': draft.bpm,
                  'beats': draft.beats,
                  'start_sec': draft.startSec,
                })
                .select(_roomColumns)
                .single();
            return RecRoom.fromJson(row)!;
          } on PostgrestException catch (e) {
            // 방 코드가 우연히 겹쳤으면 다시 만든다.
            if (e.code != '23505' || i == 2) rethrow;
          }
        }
      });

  @override
  Future<List<RecRoom>> rooms() => _guard(() async {
        List<Map<String, dynamic>> rows;
        try {
          rows = await _client
              .from('sessions')
              .select('$_roomColumns, tracks(id), band_rooms(band_id)')
              .order('created_at', ascending: false)
              .limit(200);
        } on PostgrestException catch (e) {
          // 합주방 테이블을 아직 만들지 않았으면 모두 개인 녹음이다.
          if (e.code != 'PGRST200') rethrow;
          rows = await _client
              .from('sessions')
              .select('$_roomColumns, tracks(id)')
              .order('created_at', ascending: false)
              .limit(200);
        }
        return [
          for (final r in rows)
            if (r['band_rooms'] == null ||
                (r['band_rooms'] is List && (r['band_rooms'] as List).isEmpty))
              if (RecRoom.fromJson(r) case final room? when room.trackCount > 0)
                room,
        ];
      });

  @override
  Future<List<BandRoom>> bandRooms(String bandId) => _guard(() async {
        final rows = await _client.rpc<List<dynamic>>('list_band_rooms',
            params: {'p_band': bandId});
        return rows
            .map((r) => BandRoom.fromJson(r, bandId))
            .whereType<BandRoom>()
            .toList();
      });

  Map<String, dynamic> _roomParams(RoomSettings st) => {
        'p_settings': st.toJson(),
        'p_vid': st.song?.videoId,
        'p_title': st.title,
        'p_bpm': st.bpm,
        'p_beats': st.timeSignature.beats,
        'p_start': st.firstBeatSec,
      };

  @override
  Future<BandRoom> createBandRoom(String bandId, RoomSettings settings) =>
      _guard(() async {
        final r = await _client.rpc<Map<String, dynamic>>('create_band_room',
            params: {'p_band': bandId, ..._roomParams(settings)});
        return BandRoom(
          room: RecRoom.fromJson(r)!,
          bandId: bandId,
          settings: settings.copy(),
          updatedAt: DateTime.now(),
        );
      });

  @override
  Future<void> updateBandRoom(BandRoom room, RoomSettings settings) =>
      _guard(() async {
        await _client.rpc<void>('update_band_room',
            params: {'p_session': room.id, ..._roomParams(settings)});
      });

  @override
  Future<void> enterBandRoom(BandRoom room) => _guard(() async {
        await _client.rpc<Map<String, dynamic>>('enter_band_room',
            params: {'p_session': room.id});
      });

  @override
  Future<void> deleteRoom(RecRoom room) => _guard(() async {
        final rows = await _client
            .from('tracks')
            .select('path')
            .eq('session_id', room.id);
        final paths = [for (final r in rows) r['path'] as String];
        if (paths.isNotEmpty) await _files.remove(paths);
        await _client.from('sessions').delete().eq('id', room.id);
      }, timeout: const Duration(minutes: 1));

  @override
  Future<List<Track>> tracks(String roomId) => _guard(() async {
        final rows = await _client
            .from('tracks')
            .select()
            .eq('session_id', roomId)
            .order('take', ascending: true)
            .order('created_at', ascending: true);
        final tracks = rows.map(Track.fromJson).toList();
        try {
          final fx = await _client
              .from('track_fx')
              .select('track_id, reverb')
              .eq('session_id', roomId);
          final on = {
            for (final f in fx)
              if (f['reverb'] == true) f['track_id'] as String,
          };
          for (final t in tracks) {
            t.reverb = on.contains(t.id);
          }
        } on PostgrestException catch (e) {
          // 효과 테이블을 아직 만들지 않았으면 효과 없이 듣는다.
          if (!const {'42P01', 'PGRST205'}.contains(e.code)) rethrow;
        }
        return tracks;
      });

  @override
  Future<void> uploadTrack(Track track, Uint8List wav) => _guard(() async {
        try {
          await _files.uploadBinary(track.path, wav,
              fileOptions: const FileOptions(contentType: 'audio/wav'));
        } on StorageException catch (e) {
          // 다시 시도할 때 파일은 이미 올라가 있을 수 있다.
          if (e.statusCode != '409') rethrow;
        }
        try {
          await _client.from('tracks').insert(track.toInsert());
        } on PostgrestException catch (e) {
          if (e.code != '23505') rethrow;
        }
      }, timeout: _fileTimeout);

  @override
  Future<Uint8List> downloadTrack(Track track) =>
      _guard(() => _files.download(track.path), timeout: _fileTimeout);

  @override
  Future<void> saveMix(Track track) => _guard(() async {
        await _client.from('tracks').update({
          'gain': track.gain,
          'muted': track.muted,
          'offset_ms': track.offsetMs,
        }).eq('id', track.id);
      });

  @override
  Future<void> saveReverb(Track track) => _guard(() async {
        await _client.from('track_fx').upsert({
          'track_id': track.id,
          'session_id': track.roomId,
          'reverb': track.reverb,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      });

  @override
  Future<void> deleteTrack(Track track) => _guard(() async {
        await _files.remove([track.path]);
        await _client.from('tracks').delete().eq('id', track.id);
      });

  @override
  BandLink openLink(
    String bandId, {
    required void Function(Map<String, List<Map<String, dynamic>>> people)
        onPresence,
    required void Function(String event, Map<String, dynamic> payload)
        onMessage,
    required void Function(bool connected) onStatus,
  }) =>
      _SupabaseLink(_client, bandId, userId, onPresence, onMessage, onStatus);
}

class _SupabaseLink implements BandLink {
  _SupabaseLink(this._client, String bandId, String userId, this._onPresence,
      this._onMessage, this._onStatus) {
    _channel = _client.channel('band:$bandId',
        opts: RealtimeChannelConfig(key: userId, private: true, enabled: true));
    _channel.onPresenceSync((_) => _emitPresence());
    _channel.onBroadcast(
      event: 'msg',
      callback: (raw) {
        if (_closed) return;
        // 버전에 따라 payload 안에 한 번 더 싸여 온다.
        final inner = raw['payload'];
        final m = inner is Map ? Map<String, dynamic>.from(inner) : raw;
        final event = m['event'], data = m['data'];
        if (event is String && data is Map) {
          _onMessage(event, Map<String, dynamic>.from(data));
        }
      },
    );
    _channel.subscribe((status, error) {
      if (_closed) return;
      if (error != null) debugPrint('밴드 채널: $status $error');
      _joined = status == RealtimeSubscribeStatus.subscribed;
      _onStatus(_joined);
      final last = _last;
      if (_joined && last != null) track(last);
    });
  }

  final SupabaseClient _client;
  late final RealtimeChannel _channel;
  final void Function(Map<String, List<Map<String, dynamic>>>) _onPresence;
  final void Function(String, Map<String, dynamic>) _onMessage;
  final void Function(bool) _onStatus;
  Map<String, dynamic>? _last;
  bool _joined = false;
  bool _closed = false;

  void _emitPresence() {
    if (_closed) return;
    _onPresence({
      for (final s in _channel.presenceState())
        s.key: [for (final p in s.presences) p.payload],
    });
  }

  @override
  void track(Map<String, dynamic> payload) {
    _last = payload;
    if (_joined && !_closed) {
      unawaited(_channel.track(payload).then((_) {}, onError: (Object e) {
        debugPrint('접속 상태를 보내지 못했습니다: $e');
      }));
    }
  }

  @override
  void send(String event, Map<String, dynamic> payload) {
    if (_closed || !_joined) return;
    unawaited(_channel.sendBroadcastMessage(event: 'msg', payload: {
      'event': event,
      'data': payload,
    }).then((_) {}, onError: (Object e) {
      debugPrint('메시지를 보내지 못했습니다: $e');
    }));
  }

  @override
  void close() {
    _closed = true;
    unawaited(_client.removeChannel(_channel).then((_) {}, onError: (_) {}));
  }
}
