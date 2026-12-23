import 'dart:typed_data';

import '../models/models.dart';
import '../models/recording.dart';

/// DB 에 밴드 테이블이 아직 없음 (supabase/migrations 를 적용하기 전)
class BackendNotReady implements Exception {}

/// 사용자에게 그대로 보여 줄 수 있는 오류
class BackendError implements Exception {
  const BackendError(this.message);
  final String message;
}

/// 서버 기능. 테스트에서는 메모리 안의 가짜로 바꿔 끼운다.
abstract class Backend {
  String get userId;

  Future<List<Band>> bands();
  Future<String> createBand(String name, String part);
  Future<String> joinBand(String code, String part);

  /// 내가 만든 밴드면 밴드를 지우고, 아니면 나만 나간다.
  Future<void> leaveBand(Band band);

  /// 기존 웹에서 저장한 '내 노래'
  Future<List<Song>> librarySongs();

  Future<Map<DateTime, int>> practiceDays();
  Future<void> addPractice(DateTime day, int seconds);

  // 녹음: 기존 웹의 합주방(sessions)·트랙(tracks)·recordings 저장소를 같이 쓴다.
  Future<RecRoom> createRoom(RecRoom draft);

  /// 내가 들어가 있고 녹음이 있는 방 중 밴드 합주방이 아닌 것 (개인 녹음, 최근 순)
  Future<List<RecRoom>> rooms();
  Future<void> deleteRoom(RecRoom room);
  Future<List<Track>> tracks(String roomId);
  Future<void> uploadTrack(Track track, Uint8List wav);
  Future<Uint8List> downloadTrack(Track track);

  /// 볼륨·음소거·싱크를 방 전체에 저장한다.
  Future<void> saveMix(Track track);

  /// 리버브를 켰는지 방 전체에 저장한다.
  Future<void> saveReverb(Track track);
  Future<void> deleteTrack(Track track);

  // 밴드 합주방: 리더만 만들고 고친다. 지우기는 [deleteRoom].
  Future<List<BandRoom>> bandRooms(String bandId);
  Future<BandRoom> createBandRoom(String bandId, RoomSettings settings);
  Future<void> updateBandRoom(BandRoom room, RoomSettings settings);

  /// 방 멤버가 된다. 그래야 트랙을 읽고 올릴 수 있다.
  Future<void> enterBandRoom(BandRoom room);

  BandLink openLink(
    String bandId, {
    required void Function(Map<String, List<Map<String, dynamic>>> people)
        onPresence,
    required void Function(String event, Map<String, dynamic> payload)
        onMessage,
    required void Function(bool connected) onStatus,
  });
}

/// 밴드 실시간 채널: 접속 상태와 메시지
abstract class BandLink {
  /// 내 접속 상태를 알린다. 같은 사람이 다시 부르면 바뀐 값으로 덮어쓴다.
  void track(Map<String, dynamic> payload);
  void send(String event, Map<String, dynamic> payload);
  void close();
}
