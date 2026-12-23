import 'dart:math';

import 'models.dart';

/// 녹음을 모아 두는 방. 기존 웹의 합주방(sessions)과 같은 것이라
/// 웹에서 방 코드로 들어가도 같은 트랙을 들을 수 있다.
class RecRoom {
  const RecRoom({
    required this.id,
    required this.code,
    required this.hostId,
    required this.title,
    required this.bpm,
    required this.beats,
    this.videoId,
    this.startSec = 0,
    this.createdAt,
    this.trackCount = 0,
  });

  /// 아직 서버에 만들지 않은 방. 첫 녹음을 시작할 때 만든다.
  const RecRoom.draft({
    required this.title,
    required this.bpm,
    required this.beats,
    this.videoId,
    this.startSec = 0,
  })  : id = '',
        code = '',
        hostId = '',
        createdAt = null,
        trackCount = 0;

  static RecRoom? fromJson(Object? json) {
    if (json is! Map || json['id'] is! String || json['code'] is! String) {
      return null;
    }
    final vid = json['vid'], title = json['title'], tracks = json['tracks'];
    return RecRoom(
      id: json['id'] as String,
      code: json['code'] as String,
      hostId: json['host_id'] as String? ?? '',
      title: title is String && title.isNotEmpty
          ? title
          : (vid == null ? '메트로놈' : '제목 없음'),
      videoId: vid is String && vid.isNotEmpty ? vid : null,
      bpm: ((json['bpm'] as num?)?.round() ?? 100).clamp(30, 300),
      beats: ((json['beats'] as num?)?.round() ?? 4).clamp(1, 16),
      startSec: (json['start_sec'] as num?)?.toDouble() ?? 0,
      createdAt: DateTime.tryParse('${json['created_at']}')?.toLocal(),
      trackCount: tracks is List
          ? tracks.length
          : (json['track_count'] as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final String code;
  final String hostId;
  final String title;

  /// null 이면 메트로놈 방
  final String? videoId;
  final int bpm;
  final int beats;
  final double startSec;
  final DateTime? createdAt;
  final int trackCount;

  bool get isDraft => id.isEmpty;

  /// 같은 곡의 녹음을 이 방에 모아도 되는지. 메트로놈은 템포와 박자가 곧 곡이다.
  bool fits({String? videoId, required int bpm, required int beats}) =>
      this.videoId == videoId &&
      (videoId != null || (this.bpm == bpm && this.beats == beats));

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'host_id': hostId,
        'title': title,
        'vid': videoId,
        'bpm': bpm,
        'beats': beats,
        'start_sec': startSec,
      };
}

/// 밴드의 합주방: 녹음이 모이는 방([RecRoom]) + 리더가 정한 설정.
/// 리더가 지울 때까지 남고, 녹음도 지우기 전까지 계속 쌓인다.
class BandRoom {
  const BandRoom({
    required this.room,
    required this.bandId,
    required this.settings,
    this.updatedAt,
  });

  /// list_band_rooms 한 줄
  static BandRoom? fromJson(Object? json, String bandId) {
    final room = RecRoom.fromJson(json);
    if (room == null || json is! Map) return null;
    final st = json['settings'];
    return BandRoom(
      room: room,
      bandId: bandId,
      settings: RoomSettings.fromJson(
          st is Map ? Map<String, dynamic>.from(st) : const {}),
      updatedAt: DateTime.tryParse('${json['updated_at']}')?.toLocal(),
    );
  }

  final RecRoom room;
  final String bandId;
  final RoomSettings settings;
  final DateTime? updatedAt;

  String get id => room.id;
  String get title => settings.title;
}

/// 한 사람이 한 번 녹음한 트랙 (웹의 tracks 한 줄)
class Track {
  Track({
    required this.id,
    required this.roomId,
    required this.userId,
    required this.take,
    required this.name,
    required this.instrument,
    required this.path,
    required this.duration,
    required this.sampleRate,
    required this.songStart,
    this.gain = 1,
    this.muted = false,
    this.offsetMs = 0,
    this.reverb = false,
  });

  factory Track.fromJson(Map<String, dynamic> j) => Track(
        id: j['id'] as String,
        roomId: j['session_id'] as String,
        userId: j['user_id'] as String,
        take: (j['take'] as num).toInt(),
        name: j['name'] as String? ?? '',
        instrument: j['instrument'] as String? ?? '',
        path: j['path'] as String,
        duration: (j['duration'] as num).toDouble(),
        sampleRate: (j['sample_rate'] as num).toInt(),
        songStart: (j['song_start'] as num).toDouble(),
        gain: (j['gain'] as num?)?.toDouble() ?? 1,
        muted: j['muted'] == true,
        offsetMs: (j['offset_ms'] as num?)?.toDouble() ?? 0,
      );

  final String id;
  final String roomId;
  final String userId;
  final int take;
  final String name;
  final String instrument;
  final String path;
  final double duration;
  final int sampleRate;

  /// 첫 샘플이 곡의 몇 초 지점인지 (카운트부터 녹음하므로 음수일 수 있다)
  final double songStart;

  // 믹스 값: 방 전체가 같이 쓴다
  double gain;
  bool muted;
  double offsetMs;

  /// 리버브를 켰는지 (앱 전용 track_fx 에 저장, 웹에서는 효과 없이 들린다)
  bool reverb;

  /// 싱크 보정까지 더한 시작 위치(초)
  double get start => songStart + offsetMs / 1000;

  String get label {
    final who = name.isEmpty ? '참여자' : name;
    return instrument.isEmpty ? who : '$instrument · $who';
  }

  Map<String, dynamic> toInsert() => {
        'id': id,
        'session_id': roomId,
        'take': take,
        'name': name,
        'instrument': instrument,
        'duration': duration,
        'sample_rate': sampleRate,
        'song_start': songStart,
        'path': path,
      };
}

/// 트랙 id 로 쓸 UUID v4
String newUuid() {
  final r = Random.secure();
  final b = List.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}
