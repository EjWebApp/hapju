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
  final entered = <String>{};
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
  FakeBackend(this.hub, this.userId, {this.ready = true, this.skewMs = 0});
  final Hub hub;
  @override
  final String userId;
  final bool ready;
  final double skewMs;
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
  Future<RecRoom> joinRoom(String code) async {
    hub.entered.add(userId);
    return hub.rooms.firstWhere((r) => r.code == code,
        orElse: () => RecRoom(
            id: 'r', code: code, hostId: '', title: '', bpm: 100, beats: 4));
  }

  @override
  Future<List<RecRoom>> rooms() async => hub.rooms;
  @override
  Future<void> deleteRoom(RecRoom room) async => hub.rooms.remove(room);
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
  @override
  Future<void> deleteTrack(Track track) async => hub.tracks.remove(track);

  @override
  Future<double> serverNow() async =>
      DateTime.now().millisecondsSinceEpoch + skewMs;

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
