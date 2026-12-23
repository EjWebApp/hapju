import 'dart:convert';
import 'dart:typed_data';

import 'package:hapju/audio/mic_recorder.dart';
import 'package:hapju/backend/backend.dart';
import 'package:hapju/models/models.dart';
import 'package:hapju/models/recording.dart';

/// 메모리 안의 서버. 보낸 값은 실제처럼 JSON 을 거친다.
class Hub {
  List<Band> bands = [];
  final links = <HubLink>[];

  // 녹음
  final rooms = <RecRoom>[];
  final tracks = <Track>[];

  /// 방 id → 그 방에 들어간 사람
  final entered = <String, Set<String>>{};

  /// 밴드 합주방: 방 id → (밴드 id, 설정 JSON)
  final bandRooms = <String, ({String bandId, Map<String, dynamic> settings})>{};
  bool uploadFails = false;

  void presence() {
    final people = <String, List<Map<String, dynamic>>>{};
    for (final l in links) {
      final s = l.state;
      if (s != null) (people[l.uid] ??= []).add(_copy(s));
    }
    for (final l in [...links]) {
      l.onPresence(people);
    }
  }
}

Map<String, dynamic> _copy(Map<String, dynamic> m) =>
    jsonDecode(jsonEncode(m)) as Map<String, dynamic>;

class HubLink implements BandLink {
  HubLink(this.hub, this.uid, this.onPresence, this.onMessage);
  final Hub hub;
  final String uid;
  final void Function(Map<String, List<Map<String, dynamic>>>) onPresence;
  final void Function(String, Map<String, dynamic>) onMessage;
  Map<String, dynamic>? state;

  @override
  void track(Map<String, dynamic> payload) {
    state = payload;
    if (hub.links.contains(this)) hub.presence();
  }

  @override
  void send(String event, Map<String, dynamic> payload) {
    for (final l in [...hub.links]) {
      if (l != this) l.onMessage(event, _copy(payload));
    }
  }

  @override
  void close() {
    hub.links.remove(this);
    hub.presence();
  }
}

class FakeBackend implements Backend {
  FakeBackend(this.hub, this.userId, {this.ready = true});
  final Hub hub;
  @override
  final String userId;
  final bool ready;
  final practiced = <int>[];

  @override
  Future<List<Band>> bands() async {
    if (!ready) throw BackendNotReady();
    return hub.bands
        .where((b) => b.members.any((m) => m.id == userId))
        .toList();
  }

  @override
  Future<String> createBand(String name, String part) async => 'x';
  @override
  Future<String> joinBand(String code, String part) async =>
      throw const BackendError('그 코드의 밴드를 찾지 못했어요');
  @override
  Future<void> leaveBand(Band band) async {}
  @override
  Future<List<Song>> librarySongs() async => const [];
  @override
  Future<Map<DateTime, int>> practiceDays() async => {};
  @override
  Future<void> addPractice(DateTime day, int seconds) async =>
      practiced.add(seconds);
  @override
  Future<RecRoom> createRoom(RecRoom draft) async {
    final n = hub.rooms.length + 1;
    final room = RecRoom(
        id: 'room$n',
        code: 'CODE0$n',
        hostId: userId,
        title: draft.title,
        videoId: draft.videoId,
        bpm: draft.bpm,
        beats: draft.beats,
        startSec: draft.startSec);
    hub.rooms.add(room);
    return room;
  }

  @override
  Future<List<RecRoom>> rooms() async =>
      hub.rooms.where((r) => !hub.bandRooms.containsKey(r.id)).toList();
  @override
  Future<void> deleteRoom(RecRoom room) async {
    if (room.hostId != userId) throw const BackendError('리더만 할 수 있어요');
    hub.rooms.removeWhere((r) => r.id == room.id);
    hub.bandRooms.remove(room.id);
    hub.tracks.removeWhere((t) => t.roomId == room.id);
  }

  Band _band(String id) => hub.bands.firstWhere((b) => b.id == id);
  bool _isMember(String bandId) =>
      _band(bandId).members.any((m) => m.id == userId);

  @override
  Future<List<BandRoom>> bandRooms(String bandId) async {
    if (!ready) throw BackendNotReady();
    if (!_isMember(bandId)) throw const BackendError('밴드 멤버만 들어갈 수 있어요');
    return [
      for (final r in hub.rooms.reversed)
        if (hub.bandRooms[r.id] case final br? when br.bandId == bandId)
          BandRoom(
            room: RecRoom(
                id: r.id,
                code: r.code,
                hostId: r.hostId,
                title: r.title,
                videoId: r.videoId,
                bpm: r.bpm,
                beats: r.beats,
                startSec: r.startSec,
                trackCount: hub.tracks.where((t) => t.roomId == r.id).length),
            bandId: bandId,
            settings: RoomSettings.fromJson(
                jsonDecode(jsonEncode(br.settings)) as Map<String, dynamic>),
          ),
    ];
  }

  @override
  Future<BandRoom> createBandRoom(String bandId, RoomSettings settings) async {
    if (_band(bandId).ownerId != userId) {
      throw const BackendError('리더만 할 수 있어요');
    }
    final room = await createRoom(RecRoom.draft(
        title: settings.title,
        videoId: settings.song?.videoId,
        bpm: settings.bpm,
        beats: settings.timeSignature.beats,
        startSec: settings.firstBeatSec));
    hub.bandRooms[room.id] = (bandId: bandId, settings: settings.toJson());
    hub.entered[room.id] = {userId};
    return BandRoom(room: room, bandId: bandId, settings: settings.copy());
  }

  @override
  Future<void> updateBandRoom(BandRoom room, RoomSettings settings) async {
    final br = hub.bandRooms[room.id];
    if (br == null) throw const BackendError('방을 찾지 못했어요');
    if (_band(br.bandId).ownerId != userId) {
      throw const BackendError('리더만 할 수 있어요');
    }
    hub.bandRooms[room.id] = (bandId: br.bandId, settings: settings.toJson());
  }

  @override
  Future<void> enterBandRoom(BandRoom room) async {
    final br = hub.bandRooms[room.id];
    if (br == null) throw const BackendError('방을 찾지 못했어요');
    if (!_isMember(br.bandId)) throw const BackendError('밴드 멤버만 들어갈 수 있어요');
    (hub.entered[room.id] ??= {}).add(userId);
  }
  @override
  Future<List<Track>> tracks(String roomId) async =>
      hub.tracks.where((t) => t.roomId == roomId).toList();
  @override
  Future<void> uploadTrack(Track track, Uint8List wav) async {
    if (hub.uploadFails) throw const BackendError('인터넷 연결을 확인해 주세요');
    hub.tracks.add(track);
  }

  @override
  Future<Uint8List> downloadTrack(Track track) async => Uint8List(0);
  @override
  Future<void> saveMix(Track track) async {}
  final reverbSaved = <String, bool>{};
  @override
  Future<void> saveReverb(Track track) async =>
      reverbSaved[track.id] = track.reverb;
  @override
  Future<void> deleteTrack(Track track) async => hub.tracks.remove(track);

  @override
  BandLink openLink(
    String bandId, {
    required void Function(Map<String, List<Map<String, dynamic>>>) onPresence,
    required void Function(String, Map<String, dynamic>) onMessage,
    required void Function(bool) onStatus,
  }) {
    final link = HubLink(hub, userId, onPresence, onMessage);
    Future<void>.microtask(() {
      hub.links.add(link);
      onStatus(true);
      hub.presence();
    });
    return link;
  }
}

Future<void> settle([int ms = 5]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

/// 정해 둔 소리를 돌려주는 마이크
class FakeMic implements Mic {
  bool allowed = true;
  bool running = false;
  MicTake? take;

  @override
  Future<bool> allow() async => allowed;
  @override
  Future<void> start() async => running = true;
  @override
  Future<MicTake?> stop() async {
    running = false;
    return take;
  }
}
