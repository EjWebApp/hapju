// Hapju 데이터 모델.

import 'recording.dart';

enum InviteStatus {
  /// 아직 초대하지 않음
  none,

  /// 초대장을 받고 응답 대기 중
  pending,

  /// 합주에 들어옴
  accepted,

  /// 거절
  declined,

  /// 시간 안에 답이 없음
  expired,
}

enum ClickSound { woodblock, beep, hihat }

extension ClickSoundLabel on ClickSound {
  String get label {
    switch (this) {
      case ClickSound.woodblock:
        return '우드블록';
      case ClickSound.beep:
        return '비프';
      case ClickSound.hihat:
        return '하이햇';
    }
  }
}

class TimeSignature {
  const TimeSignature(this.beats, this.unit);

  final int beats;
  final int unit;

  String get label => '$beats/$unit';

  static const common = <TimeSignature>[
    TimeSignature(4, 4),
    TimeSignature(3, 4),
    TimeSignature(6, 8),
  ];

  @override
  bool operator ==(Object other) =>
      other is TimeSignature && other.beats == beats && other.unit == unit;

  @override
  int get hashCode => Object.hash(beats, unit);
}

String initialOf(String name) =>
    name.isEmpty ? '?' : String.fromCharCode(name.runes.first);

class Band {
  const Band({
    required this.id,
    required this.name,
    required this.code,
    required this.ownerId,
    required this.members,
  });

  final String id;
  final String name;
  final String code;
  final String ownerId;
  final List<BandMember> members;
}

class BandMember {
  const BandMember({required this.id, required this.name, required this.part});

  final String id;
  final String name;
  final String part;
}

/// 화면에 보여 줄 멤버: 밴드 멤버 + 지금 상태
class Member {
  const Member({
    required this.id,
    required this.name,
    required this.part,
    required this.online,
    this.status = InviteStatus.none,
  });

  final String id;
  final String name;
  final String part;
  final bool online;
  final InviteStatus status;

  String get initial => initialOf(name);
}

/// 유튜브 곡 하나와 저장해 둔 설정
class Song {
  const Song({
    required this.title,
    required this.videoId,
    this.durationSec = 0,
    this.bpm,
    this.beats,
    this.startSec = 0,
    this.endSec = 0,
  });

  /// 기존 웹의 '내 노래' 한 줄 (libraries.songs)
  static Song? fromLibrary(Object? json) {
    if (json is! Map) return null;
    final vid = json['vid'];
    if (vid is! String || vid.length != 11) return null;
    final title = json['title'];
    return Song(
      title: title is String && title.isNotEmpty ? title : '제목 없음',
      videoId: vid,
      bpm: _num(json['bpm'])?.round(),
      beats: _num(json['beats'])?.round(),
      startSec: _num(json['start'])?.round() ?? 0,
      endSec: _num(json['end'])?.round() ?? 0,
    );
  }

  static Song? fromJson(Object? json) {
    if (json is! Map || json['videoId'] is! String) return null;
    return Song(
      title: json['title'] as String? ?? '제목 없음',
      videoId: json['videoId'] as String,
      durationSec: _num(json['durationSec'])?.round() ?? 0,
    );
  }

  final String title;
  final String videoId;

  /// 0 이면 아직 모름
  final int durationSec;
  final int? bpm;
  final int? beats;
  final int startSec;
  final int endSec;

  String get url => 'https://www.youtube.com/watch?v=$videoId';

  Map<String, dynamic> toJson() =>
      {'title': title, 'videoId': videoId, 'durationSec': durationSec};
}

num? _num(Object? v) => v is num ? v : (v is String ? num.tryParse(v) : null);

/// 리더가 합주 설정 화면에서 정하는 값
class SessionSettings {
  SessionSettings({
    this.song,
    this.bpm = 100,
    this.timeSignature = const TimeSignature(4, 4),
    this.countIn = 4,
    this.startSec = 0,
    this.loop = false,
    this.loopStartSec = 0,
    this.loopEndSec = 0,
    this.click = ClickSound.woodblock,
    this.allowMemberPause = true,
    this.allowTempoRequest = false,
  });

  factory SessionSettings.fromJson(Map<String, dynamic> j) => SessionSettings(
        song: Song.fromJson(j['song']),
        bpm: (_num(j['bpm'])?.round() ?? 100).clamp(30, 300),
        timeSignature: TimeSignature(
            (_num(j['beats'])?.round() ?? 4).clamp(1, 16),
            _num(j['unit'])?.round() ?? 4),
        countIn: (_num(j['countIn'])?.round() ?? 4).clamp(0, 16),
        startSec: _num(j['startSec'])?.round() ?? 0,
        loop: j['loop'] == true,
        loopStartSec: _num(j['loopStartSec'])?.round() ?? 0,
        loopEndSec: _num(j['loopEndSec'])?.round() ?? 0,
        click: ClickSound.values.firstWhere((c) => c.name == j['click'],
            orElse: () => ClickSound.woodblock),
        allowMemberPause: j['allowMemberPause'] == true,
        allowTempoRequest: j['allowTempoRequest'] == true,
      );

  /// null 이면 영상 없이 메트로놈으로 합주
  Song? song;
  int bpm;
  TimeSignature timeSignature;
  int countIn;
  int startSec;
  bool loop;
  int loopStartSec;
  int loopEndSec;
  ClickSound click;
  bool allowMemberPause;
  bool allowTempoRequest;

  String get title => song?.title ?? '메트로놈';

  bool get loopReady => song != null && loop && loopEndSec > loopStartSec;

  /// 처음 재생할 위치(초)
  int get playFromSec => loopReady ? loopStartSec : startSec;

  /// 구간 길이를 마디 수로 (반올림)
  int get loopBars {
    final barSec = 60 / bpm * timeSignature.beats;
    return ((loopEndSec - loopStartSec) / barSec).round();
  }

  Map<String, dynamic> toJson() => {
        'song': song?.toJson(),
        'bpm': bpm,
        'beats': timeSignature.beats,
        'unit': timeSignature.unit,
        'countIn': countIn,
        'startSec': startSec,
        'loop': loop,
        'loopStartSec': loopStartSec,
        'loopEndSec': loopEndSec,
        'click': click.name,
        'allowMemberPause': allowMemberPause,
        'allowTempoRequest': allowTempoRequest,
      };
}

/// 모두가 같은 순간에 시작하기 위한 재생 명령
class PlayCue {
  const PlayCue({
    required this.id,
    required this.startAtMs,
    required this.posSec,
    required this.countIn,
    this.take = 0,
  });

  static PlayCue? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = _num(j['id']), at = _num(j['startAtMs']);
    if (id == null || at == null) return null;
    return PlayCue(
      id: id.toInt(),
      startAtMs: at.toDouble(),
      posSec: _num(j['posSec'])?.toDouble() ?? 0,
      countIn: _num(j['countIn'])?.round() ?? 0,
      take: _num(j['take'])?.toInt() ?? 0,
    );
  }

  final int id;

  /// 카운트 첫 박의 서버 시각 (ms)
  final double startAtMs;

  /// 카운트가 끝났을 때 영상 위치(초)
  final double posSec;
  final int countIn;

  /// 몇 번째 녹음인지. 0 이면 녹음하지 않는 재생.
  final int take;

  Map<String, dynamic> toJson() => {
        'id': id,
        'startAtMs': startAtMs,
        'posSec': posSec,
        'countIn': countIn,
        'take': take,
      };
}

/// 리더가 밴드에 알리는 합주 상태. 바뀔 때마다 통째로 보내고 [rev] 가 큰 것을 쓴다.
class HostSession {
  const HostSession({
    required this.sid,
    required this.leaderId,
    required this.leaderName,
    required this.settings,
    required this.rev,
    this.live = false,
    this.cue,
    this.posSec = 0,
    this.room,
    this.recording = false,
  });

  static HostSession? fromJson(Object? json) {
    if (json is! Map) return null;
    final j = Map<String, dynamic>.from(json);
    if (j['sid'] is! String ||
        j['leaderId'] is! String ||
        j['settings'] is! Map) {
      return null;
    }
    return HostSession(
      sid: j['sid'] as String,
      leaderId: j['leaderId'] as String,
      leaderName: j['leaderName'] as String? ?? '리더',
      settings: SessionSettings.fromJson(
          Map<String, dynamic>.from(j['settings'] as Map)),
      rev: _num(j['rev'])?.toInt() ?? 0,
      live: j['live'] == true,
      cue: PlayCue.fromJson(j['cue']),
      posSec: _num(j['posSec'])?.toDouble() ?? 0,
      room: RecRoom.fromJson(j['room']),
      recording: j['recording'] == true,
    );
  }

  final String sid;
  final String leaderId;
  final String leaderName;
  final SessionSettings settings;
  final int rev;

  /// 리더가 [합주 시작]을 눌렀는지
  final bool live;

  /// 재생 중이면 시작 명령, 멈춰 있으면 null
  final PlayCue? cue;

  /// 멈춘 영상 위치(초)
  final double posSec;

  /// 이 합주의 녹음이 모이는 방. 리더가 녹음을 켜면 생긴다.
  final RecRoom? room;

  /// 다음 재생부터 녹음하는지
  final bool recording;

  Map<String, dynamic> toJson() => {
        'sid': sid,
        'leaderId': leaderId,
        'leaderName': leaderName,
        'settings': settings.toJson(),
        'rev': rev,
        'live': live,
        'cue': cue?.toJson(),
        'posSec': posSec,
        'room': room?.toJson(),
        'recording': recording,
      };
}

/// 오늘(또는 어제)까지 하루도 빠지지 않은 연습 일수.
/// 오늘 아직 안 했더라도 어제까지 이어졌다면 기록은 살아 있다.
int streakOf(Set<DateTime> days, DateTime today) {
  DateTime key(DateTime d) => DateTime(d.year, d.month, d.day);
  final done = days.map(key).toSet();
  var day = key(today);
  if (!done.contains(day)) day = DateTime(day.year, day.month, day.day - 1);
  var n = 0;
  while (done.contains(day)) {
    n++;
    day = DateTime(day.year, day.month, day.day - 1);
  }
  return n;
}

String formatSec(num sec) {
  final t = sec.floor();
  final m = t ~/ 60;
  final s = t % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// 입력한 "1:23" 또는 "83"을 초로 바꾼다. 형식이 틀리면 null.
int? parseSec(String input) {
  final t = input.trim();
  if (t.isEmpty) return null;
  if (t.contains(':')) {
    final parts = t.split(':');
    if (parts.length != 2) return null;
    final m = int.tryParse(parts[0]);
    final s = int.tryParse(parts[1]);
    if (m == null || s == null || s >= 60) return null;
    return m * 60 + s;
  }
  return int.tryParse(t);
}
