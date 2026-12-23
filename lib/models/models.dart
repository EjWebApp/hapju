// Hapju 데이터 모델.

import 'dart:math';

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

/// 화면에 보여 줄 멤버: 밴드 멤버 + 지금 접속했는지
class Member {
  const Member({
    required this.id,
    required this.name,
    required this.part,
    required this.online,
  });

  final String id;
  final String name;
  final String part;
  final bool online;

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

/// 리더가 합주방에 정해 두는 값. 방(band_rooms.settings)에 저장된다.
///
/// 곡의 시간은 영상의 초로 센다 (메트로놈 방은 카운트가 끝난 순간이 0초).
/// 녹음 트랙도 같은 시간으로 저장되므로, 유튜브 방은 첫 박 위치나 템포를 바꿔도
/// 이미 쌓인 녹음이 어긋나지 않는다.
class RoomSettings {
  RoomSettings({
    this.name = '',
    this.song,
    this.bpm = 100,
    this.timeSignature = const TimeSignature(4, 4),
    this.countIn = 4,
    this.firstBeatMs = 0,
    this.leadBeats = 0,
    this.loop = false,
    this.loopFromBar = 1,
    this.loopToBar = 8,
    this.click = ClickSound.woodblock,
  });

  factory RoomSettings.fromJson(Map<String, dynamic> j) => RoomSettings(
        name: (j['name'] as String? ?? '').trim(),
        song: Song.fromJson(j['song']),
        bpm: (_num(j['bpm'])?.round() ?? 100).clamp(30, 300),
        timeSignature: TimeSignature(
            (_num(j['beats'])?.round() ?? 4).clamp(1, 16),
            _num(j['unit'])?.round() ?? 4),
        countIn: (_num(j['countIn'])?.round() ?? 4).clamp(0, 16),
        firstBeatMs: max(0, _num(j['firstBeatMs'])?.round() ?? 0),
        leadBeats: (_num(j['leadBeats'])?.round() ?? 0).clamp(0, 16),
        loop: j['loop'] == true,
        loopFromBar: max(1, _num(j['loopFromBar'])?.round() ?? 1),
        loopToBar: max(1, _num(j['loopToBar'])?.round() ?? 8),
        click: ClickSound.values.firstWhere((c) => c.name == j['click'],
            orElse: () => ClickSound.woodblock),
      );

  /// 방 이름. 비어 있으면 곡 제목을 쓴다.
  String name;

  /// null 이면 영상 없이 메트로놈 방
  Song? song;
  int bpm;
  TimeSignature timeSignature;
  int countIn;

  /// 곡의 1마디 1박이 영상의 몇 ms 지점인지 (유튜브 방만)
  int firstBeatMs;

  /// 카운트가 끝나기 몇 박 전부터 영상을 틀지 (못갖춘마디처럼 먼저 들어가는 곡)
  int leadBeats;

  /// 구간: 몇 마디부터 몇 마디까지 (1마디부터 센다)
  bool loop;
  int loopFromBar;
  int loopToBar;
  ClickSound click;

  String get title =>
      name.isNotEmpty ? name : song?.title ?? '메트로놈 $bpm BPM';

  double get beatSec => 60 / bpm;
  double get barSec => beatSec * timeSignature.beats;

  /// 실제로 미리 틀 박 수. 카운트보다 길 수는 없다.
  int get lead => song == null ? 0 : leadBeats.clamp(0, countIn);

  double get firstBeatSec => song == null ? 0 : firstBeatMs / 1000;

  bool get loopReady => loop && loopToBar >= loopFromBar;

  /// 카운트가 끝나는 순간의 곡 위치(초)
  double get entrySec =>
      firstBeatSec + (loopReady ? (loopFromBar - 1) * barSec : 0);

  /// 곡을 틀기 시작하는 위치(초). 미리 틀기만큼 앞이고, 0초보다 앞일 수는 없다.
  double get playFromSec => max(0, entrySec - lead * beatSec);

  /// 곡을 트는 순간이 카운트 끝보다 몇 초 앞인지 (0 이하)
  double get songOffsetSec => playFromSec - entrySec;

  /// 구간 끝의 곡 위치(초). 구간이 없으면 null.
  double? get loopEndSec =>
      loopReady ? firstBeatSec + loopToBar * barSec : null;

  /// [old] 에서 이 값으로 바꾸면 이미 쌓인 녹음과 어긋나는지.
  /// 곡이 바뀌거나, 메트로놈 방에서 템포·박자가 바뀔 때다.
  bool breaksTracksOf(RoomSettings old) =>
      song?.videoId != old.song?.videoId ||
      (song == null &&
          (bpm != old.bpm || timeSignature != old.timeSignature));

  /// 곡을 바꾸고, 내 노래에 저장해 둔 값이 있으면 가져온다.
  void applySong(Song? next) {
    song = next;
    if (next == null) return;
    if (next.bpm != null) bpm = next.bpm!.clamp(30, 300);
    final beats = next.beats;
    if (beats != null && beats != timeSignature.beats) {
      timeSignature =
          TimeSignature.common.where((t) => t.beats == beats).firstOrNull ??
              TimeSignature(beats.clamp(1, 16), 4);
    }
    firstBeatMs = next.startSec * 1000;
    leadBeats = 0;
    loop = false;
  }

  RoomSettings copy() => RoomSettings.fromJson(toJson());

  Map<String, dynamic> toJson() => {
        'name': name,
        'song': song?.toJson(),
        'bpm': bpm,
        'beats': timeSignature.beats,
        'unit': timeSignature.unit,
        'countIn': countIn,
        'firstBeatMs': firstBeatMs,
        'leadBeats': leadBeats,
        'loop': loop,
        'loopFromBar': loopFromBar,
        'loopToBar': loopToBar,
        'click': click.name,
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

/// ms 를 "1:23.450" 으로
String formatMs(int ms) {
  final m = ms ~/ 60000, s = (ms % 60000) ~/ 1000, r = ms % 1000;
  return '$m:${s.toString().padLeft(2, '0')}.${r.toString().padLeft(3, '0')}';
}

/// 입력한 "1:23.45", "1:23", "83.5" 를 ms 로 바꾼다. 형식이 틀리면 null.
int? parseMs(String input) {
  final t = input.trim();
  final m = RegExp(r'^(?:(\d+):)?(\d+)(?:\.(\d{1,3}))?$').firstMatch(t);
  if (m == null) return null;
  final min = int.parse(m.group(1) ?? '0'), sec = int.parse(m.group(2)!);
  if (m.group(1) != null && sec >= 60) return null;
  final frac = (m.group(3) ?? '').padRight(3, '0');
  return (min * 60 + sec) * 1000 + int.parse(frac);
}
