import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hapju/audio/beat_engine.dart';
import 'package:hapju/audio/click_sounds.dart';
import 'package:hapju/auth/auth_service.dart';
import 'package:hapju/models/models.dart';
import 'package:hapju/models/recording.dart';
import 'package:hapju/state/app_state.dart';
import 'package:hapju/state/recording_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('합주방', () {
    late Hub hub;
    late AppState leader, member;

    setUp(() async {
      hub = Hub()
        ..bands = const [
          Band(id: 'b', name: '밴드', code: 'ABCD1234', ownerId: 'L', members: [
            BandMember(id: 'L', name: '리더', part: '기타'),
            BandMember(id: 'M', name: '멤버', part: '베이스'),
            BandMember(id: 'X', name: '결석', part: '드럼'),
          ]),
        ];
      leader = AppState(rec: RecordingStore(mic: FakeMic()));
      member = AppState(rec: RecordingStore(mic: FakeMic()));
      await leader.attach(FakeBackend(hub, 'L'), '리더');
      await member.attach(FakeBackend(hub, 'M'), '멤버');
      await settle();
    });

    tearDown(() {
      leader.dispose();
      member.dispose();
    });

    test('실제 접속한 사람만 센다', () {
      expect(leader.onlineCount, 2);
      expect(leader.bandSize, 3);
      expect(leader.members.map((m) => (m.id, m.online)),
          [('M', true), ('X', false)]);
    });

    test('밴드를 만든 사람만 리더이고, 리더만 방을 만든다', () async {
      expect(leader.isLeader, isTrue);
      expect(member.isLeader, isFalse);
      final denied = await member.createRoom(RoomSettings());
      expect(denied.room, isNull);
      expect(denied.problem, isNotNull);
      expect(hub.bandRooms, isEmpty);

      final made = await leader.createRoom(RoomSettings(name: '주말 합주곡'));
      expect(made.problem, isNull);
      expect(leader.rooms.single.title, '주말 합주곡');
    });

    test('방이 생기거나 바뀌면 멤버 목록에도 바로 나온다', () async {
      expect(member.roomsLoaded, isTrue);
      expect(member.rooms, isEmpty);
      await leader.createRoom(RoomSettings(bpm: 90));
      await settle();
      expect(member.rooms.single.settings.bpm, 90);

      final next = leader.rooms.single.settings.copy()..bpm = 132;
      expect(await leader.updateRoom(leader.rooms.single, next), isNull);
      await settle();
      expect(member.rooms.single.settings.bpm, 132);
      // 멤버는 설정을 바꿀 수 없다.
      expect(await member.updateRoom(member.rooms.single, RoomSettings()),
          isNotNull);
    });

    test('누가 어느 방에서 연습 중인지 보이고, 나오면 사라진다', () async {
      await leader.createRoom(RoomSettings());
      await settle();
      final id = member.rooms.single.id;
      member.setCurrentRoom(id);
      await settle();
      expect(leader.peopleIn(id), ['멤버']);
      member.setCurrentRoom(null);
      await settle();
      expect(leader.peopleIn(id), isEmpty);
    });

    test('리더가 방을 지우면 녹음도 사라지고, 멤버는 지울 수 없다', () async {
      await leader.createRoom(RoomSettings());
      await settle();
      final room = member.rooms.single;
      hub.tracks.add(Track(
          id: 't',
          roomId: room.id,
          userId: 'M',
          take: 1,
          name: '멤버',
          instrument: '베이스',
          path: 'p',
          duration: 1,
          sampleRate: 1000,
          songStart: 0));
      expect(await member.deleteRoom(room), isNotNull);
      expect(hub.tracks, hasLength(1));
      expect(await leader.deleteRoom(leader.rooms.single), isNull);
      await settle();
      expect(member.rooms, isEmpty);
      expect(hub.tracks, isEmpty);
    });
  });

  group('방 설정', () {
    test('유튜브 시작 맞춤: 첫 박 위치와 미리 틀기', () {
      final st = RoomSettings(
          song: const Song(title: '곡', videoId: 'r-Z8KuwI7Gc'),
          bpm: 120, // 1박 0.5초
          countIn: 4,
          firstBeatMs: 3000);
      expect((st.entrySec, st.playFromSec, st.songOffsetSec), (3.0, 3.0, 0.0));
      // 1박 먼저 들어가는 곡: 카운트 마지막 박부터 영상을 튼다.
      st.leadBeats = 1;
      expect((st.playFromSec, st.songOffsetSec), (2.5, -0.5));
      // 카운트보다 길게 미리 틀 수는 없다.
      st.leadBeats = 6;
      expect(st.lead, 4);
      expect(st.playFromSec, 1.0);
      // 영상 0초보다 앞에서 틀 수는 없다.
      st
        ..firstBeatMs = 200
        ..leadBeats = 1;
      expect(st.playFromSec, 0);
      expect(st.songOffsetSec, closeTo(-0.2, 1e-9));
    });

    test('구간은 첫 박부터 마디로 센다', () {
      final st = RoomSettings(
          song: const Song(title: '곡', videoId: 'r-Z8KuwI7Gc'),
          bpm: 120, // 1마디 2초
          firstBeatMs: 3000,
          loop: true,
          loopFromBar: 3,
          loopToBar: 4);
      expect(st.entrySec, 7.0);
      expect(st.loopEndSec, 11.0);
      st.loop = false;
      expect((st.entrySec, st.loopEndSec), (3.0, null));
    });

    test('메트로놈 방은 첫 박 위치와 미리 틀기를 쓰지 않는다', () {
      final st = RoomSettings(firstBeatMs: 5000, leadBeats: 2);
      expect((st.entrySec, st.playFromSec, st.lead), (0.0, 0.0, 0));
      expect(st.title, '메트로놈 100 BPM');
    });

    test('기존 녹음과 어긋나는 변경만 알린다', () {
      RoomSettings video() => RoomSettings(
          song: const Song(title: '곡', videoId: 'r-Z8KuwI7Gc'), bpm: 100);
      expect(video().breaksTracksOf(video()..firstBeatMs = 900), isFalse);
      expect((video()..bpm = 120).breaksTracksOf(video()), isFalse);
      expect(RoomSettings().breaksTracksOf(video()), isTrue);
      expect(RoomSettings(bpm: 120).breaksTracksOf(RoomSettings()), isTrue);
      expect(
          RoomSettings(timeSignature: const TimeSignature(3, 4))
              .breaksTracksOf(RoomSettings()),
          isTrue);
    });

    test('저장했다 읽으면 그대로이고, 범위를 넘는 값은 줄인다', () {
      final st = RoomSettings(
          name: '방',
          song: const Song(title: '곡', videoId: 'r-Z8KuwI7Gc'),
          bpm: 87,
          timeSignature: const TimeSignature(6, 8),
          countIn: 2,
          firstBeatMs: 1234,
          leadBeats: 1,
          loop: true,
          loopFromBar: 5,
          loopToBar: 9,
          click: ClickSound.hihat);
      final back = RoomSettings.fromJson(
          jsonDecode(jsonEncode(st.toJson())) as Map<String, dynamic>);
      expect(back.toJson(), st.toJson());
      expect(RoomSettings.fromJson({'bpm': 500}).bpm, 300);
      expect(RoomSettings.fromJson({'bpm': 10}).bpm, 30);
      expect(RoomSettings.fromJson({'firstBeatMs': -5}).firstBeatMs, 0);
    });
  });

  test('DB 설정 전이면 안내 상태가 되고 앱은 멈추지 않는다', () async {
    final s = AppState();
    await s.attach(FakeBackend(Hub(), 'A', ready: false), 'A');
    expect(s.setupNeeded, isTrue);
    expect(s.loading, isFalse);
    expect(s.onlineCount, 0);
    s.dispose();
  });

  test('로그아웃하면 앞 사람의 값이 남지 않는다', () async {
    final s = AppState();
    await s.attach(FakeBackend(Hub(), 'A'), 'A');
    s.setSoloSong(const Song(title: 't', videoId: 'r-Z8KuwI7Gc', bpm: 80));
    await s.addPractice(90);
    expect(s.streakDays, 1);
    s.detach();
    await s.attach(FakeBackend(Hub(), 'B'), 'B');
    expect(s.solo, isNull);
    expect(s.soloBpm, 100);
    expect(s.streakDays, 0);
    s.detach();
    await s.attach(FakeBackend(Hub(), 'A'), 'A');
    expect(s.solo?.title, 't');
    expect(s.soloBpm, 80);
    s.dispose();
  });

  test('박자: 카운트 8박은 마디로 나눠 세고, 끝나면 1박부터', () {
    BeatPosition at(double b, int countIn) =>
        BeatPosition.at(b, countIn: countIn, perBar: 4);
    expect(at(-0.5, 4).started, isFalse);
    expect((at(0, 4).counting, at(0, 4).index), (true, 0));
    expect(at(3.9, 4).index, 3);
    expect((at(4, 4).counting, at(4, 4).index), (false, 0));
    expect((at(3, 3).counting, at(3, 3).index), (false, 0));
    expect(at(6, 8).index, 2);
  });

  test('첫 박은 나머지 박과 같은 소리이고 크기만 세 배 이상이다', () {
    for (final s in ClickSound.values) {
      List<int> samples(bool accent) {
        final wav = ClickSounds.wav(s, accent: accent);
        expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
        return wav.buffer.asInt16List(44);
      }

      final first = samples(true), other = samples(false);
      expect(first.length, other.length);
      const ratio = ClickSounds.accentPeak / ClickSounds.normalPeak;
      expect(ratio, greaterThan(3));
      for (var i = 0; i < first.length; i++) {
        expect(first[i], closeTo(other[i] * ratio, ratio));
      }
      expect(other.map((v) => v.abs()).reduce((a, b) => a > b ? a : b),
          greaterThan(9000));
    }
  });

  test('연속 연습 일수', () {
    final today = DateTime(2026, 12, 17);
    DateTime ago(int n) => DateTime(2026, 12, 17 - n);
    expect(streakOf({}, today), 0);
    expect(streakOf({ago(0), ago(1), ago(2)}, today), 3);
    expect(streakOf({ago(1), ago(2)}, today), 2);
    expect(streakOf({ago(0), ago(2)}, today), 1);
    expect(streakOf({ago(2)}, today), 0);
  });

  test('웹의 내 노래를 읽는다', () {
    final s = Song.fromLibrary({
      'vid': 'r-Z8KuwI7Gc',
      'title': '곡',
      'bpm': 92.4,
      'beats': 3,
      'start': 10,
      'end': 20
    })!;
    expect((s.bpm, s.beats, s.startSec, s.endSec), (92, 3, 10, 20));
    expect(Song.fromLibrary({'vid': 'bad'}), isNull);
  });

  test('계정 이름: full_name → name → 이메일 앞부분', () {
    String name(Map<String, dynamic>? m, [String? mail = 'bass@example.com']) =>
        Account.from(id: '1', email: mail, metadata: m).name;
    expect(name({'full_name': '김서연', 'name': 'x'}), '김서연');
    expect(name({'full_name': ' ', 'name': '지훈'}), '지훈');
    expect(name(null), 'bass');
    expect(name(null, null), '이름 없음');
  });

  test('시간 입력', () {
    expect(parseSec('1:05'), 65);
    expect(parseSec('90'), 90);
    expect(parseSec('1:75'), isNull);
    expect(parseMs('0:03.25'), 3250);
    expect(parseMs('1:02'), 62000);
    expect(parseMs('83.5'), 83500);
    expect(parseMs('1:75'), isNull);
    expect(parseMs('abc'), isNull);
    expect(formatMs(63250), '1:03.250');
  });
}
