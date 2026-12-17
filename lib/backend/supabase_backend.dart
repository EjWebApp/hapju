import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import 'backend.dart';

class SupabaseBackend implements Backend {
  SupabaseBackend(this._client, this.userId);

  final SupabaseClient _client;

  @override
  final String userId;

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run().timeout(const Duration(seconds: 15));
    } on PostgrestException catch (e) {
      // 테이블·함수가 없을 때의 코드
      if (const {'42P01', '42883', 'PGRST202', 'PGRST205'}.contains(e.code)) {
        throw BackendNotReady();
      }
      if (e.message.contains('band not found')) {
        throw const BackendError('그 코드의 밴드를 찾지 못했어요');
      }
      debugPrint('서버 오류: ${e.code} ${e.message}');
      throw const BackendError('서버에서 처리하지 못했어요. 다시 시도해 주세요');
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

  @override
  Future<double> serverNow() => _guard(() async {
        final v = await _client.rpc<num>('server_now');
        return v.toDouble();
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
