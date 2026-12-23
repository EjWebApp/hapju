import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hapju/audio/beat_engine.dart';
import 'package:hapju/audio/mic_recorder.dart';
import 'package:hapju/audio/wav.dart';
import 'package:hapju/backend/backend.dart';
import 'package:hapju/models/models.dart';
import 'package:hapju/models/recording.dart';
import 'package:hapju/state/app_state.dart';
import 'package:hapju/state/recording_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

Uint8List wavOf(List<int> samples, {int rate = 1000}) =>
    encodeWav(Pcm(Int16List.fromList(samples), rate));

const room = RecRoom(
    id: 'r', code: 'ROOM01', hostId: 'L', title: '메트로놈', bpm: 100, beats: 4);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('소리 계산', () {
    test('WAV 로 만들었다가 읽으면 그대로다', () {
      final p = decodeWav(wavOf([0, 1, -1, 32767, -32768], rate: 48000));
      expect(p.samples, [0, 1, -1, 32767, -32768]);
      expect(p.rate, 48000);
      expect(() => decodeWav(Uint8List(100)), throwsFormatException);
    });

    test('작게 녹음된 소리는 키우되 8배까지만, 큰 소리는 그대로', () {
      Pcm of(List<int> v) => Pcm(Int16List.fromList(v), 1000);
      expect(louder(of([0, 16383, -5000])).samples, [0, 29490, -9000]);
      expect(louder(of([0, 100, -10])).samples, [0, 800, -80]);
      expect(louder(of([0, 30000])).samples, [0, 30000]);
      expect(louder(of([0, 0])).samples, [0, 0]);
    });

    test('트랙을 곡 시간에 맞춰 더하고, 넘치면 줄인다', () {
      final a = List.filled(100, 8000), b = List.filled(100, 4000);
      // b 는 a 보다 0.05초(50샘플) 늦게 시작한다.
      final mix = decodeWav(mixdown([
        (wav: wavOf(a), start: -1, gain: 1, reverb: false),
        (wav: wavOf(b), start: -0.95, gain: 0.5, reverb: false),
        (wav: wavOf(b), start: -5, gain: 0, reverb: false),
      ])!);
      expect(mix.samples[10], closeTo(8000, 2));
      expect(mix.samples[75], closeTo(10000, 2));
      expect(mix.samples[120], closeTo(2000, 2));

      final loud = List.filled(100, 30000);
      final clipped = decodeWav(mixdown([
        (wav: wavOf(loud), start: 0, gain: 1, reverb: false),
        (wav: wavOf(loud), start: 0, gain: 1, reverb: false),
      ])!);
      expect(clipped.samples.reduce(max), closeTo(0.98 * 32767, 2));
      expect(mixdown([(wav: wavOf(a), start: 0, gain: 0, reverb: false)]), isNull);
    });

    test('리버브: 끄면 그대로, 켜면 꼬리가 남고, 공유 파일에도 들어간다', () {
      final impulse = Float32List(4000)..[0] = 0.5;
      // 세기 0 이면 소리가 그대로다.
      expect(freeverb(impulse, wet: 0), impulse);
      final wet = freeverb(impulse, tailSamples: 2000);
      expect(wet.length, 6000);
      expect(wet[0], closeTo(0.5 * (1 - reverbWet), 1e-6));
      // 가장 짧은 지연(1116샘플) 전에는 울림이 없고, 뒤에는 남는다.
      expect(wet.sublist(1, 1116).every((v) => v == 0), isTrue);
      expect(wet.sublist(1116, 4000).any((v) => v.abs() > 1e-4), isTrue);

      final dry = decodeWav(mixdown([
        (wav: wavOf(List.filled(1000, 8000)), start: 0, gain: 1, reverb: false),
      ])!);
      final rev = decodeWav(mixdown([
        (wav: wavOf(List.filled(1000, 8000)), start: 0, gain: 1, reverb: true),
      ])!);
      expect(rev.seconds - dry.seconds, closeTo(reverbTailSec, 0.01));
      expect(rev.samples.sublist(1000).any((v) => v != 0), isTrue);
    });

    test('샘플레이트가 달라도 길이와 시간이 맞는다', () {
      final mix = decodeWav(mixdown([
        (wav: wavOf(List.filled(1000, 1000)), start: 0, gain: 1, reverb: false),
        (wav: wavOf(List.filled(2000, 1000), rate: 2000), start: 0, gain: 1, reverb: false),
      ])!);
      expect(mix.rate, 2000);
      expect(mix.seconds, closeTo(1, 0.01));
      expect(mix.samples[1000], closeTo(2000, 2));
    });

    test('녹음이 곡의 몇 초 지점인지', () {
      // 곡 30초 지점이 시각 10 에 나왔고 녹음은 시각 8 에 시작했다.
      double start(List<({double at, double pos})> video) => songStartOf(
          from: 30,
          songAt: 10,
          recAt: 8,
          latencySec: 0.1,
          measured: videoOffset(video));
      expect(start(const []), closeTo(27.9, 1e-9));
      // 영상이 실제로는 0.2초 늦게 시작했으면 재어 본 값을 쓴다.
      expect(
          start([
            for (var i = 0; i < 20; i++) (at: 11.0 + i, pos: 30.8 + i),
          ]),
          closeTo(27.7, 1e-9));
      // 영상이 한참 늦게 시작했어도 일정하게 흘렀으면 믿는다.
      expect(
          start([
            for (var i = 0; i < 20; i++) (at: 21.0 + i, pos: 30.0 + i),
          ]),
          closeTo(16.9, 1e-9));
      // 버퍼링으로 멈춰 있던 값은 버린다.
      expect(
          start([
            for (var i = 0; i < 20; i++) (at: 11.0 + i, pos: 31),
          ]),
          closeTo(27.9, 1e-9));
    });
  });

  group('녹음하고 올리기', () {
    late Hub hub;
    late FakeMic mic;
    late RecordingStore rec;

    setUp(() {
      hub = Hub();
      // 시각 99 부터 5초 녹음
      mic = FakeMic()..take = MicTake(Pcm(Int16List(5000), 1000), 99);
      rec = RecordingStore(mic: mic)..backend = FakeBackend(hub, 'M');
    });

    Future<void> begin() =>
        rec.begin(room: room, take: 2, from: 0, name: '멤버', part: '베이스');

    test('카운트 0.3초 전부터 남기고, 지연만큼 당겨 저장한다', () async {
      await begin();
      expect(mic.running, isTrue);
      rec.songStarted(firstBeat: 100, songAt: 102);
      await rec.finish();
      final t = hub.tracks.single;
      expect((t.take, t.name, t.instrument), (2, '멤버', '베이스'));
      expect(t.duration, closeTo(4.3, 0.002));
      // 잰 출력 지연과 녹음 보정(기본값)을 더한 만큼 당긴다.
      expect(
          t.songStart,
          closeTo(
              -2.3 -
                  BeatEngine.outputLatency -
                  RecordingStore.defaultLatencyMs / 1000,
              0.002));
      expect(t.path, 'r/M/${t.id}.wav');
      expect(rec.uploaded, 1);
    });

    test('영상 위치를 재지 못했으면 싱크가 어긋날 수 있다고 알린다', () async {
      const song = RecRoom(
          id: 'v',
          code: 'VIDEO1',
          hostId: 'M',
          title: '곡',
          videoId: 'x',
          bpm: 100,
          beats: 4);
      Future<void> take({required double error}) async {
        await rec.begin(room: song, take: 1, from: 0, name: '', part: '');
        rec.songStarted(firstBeat: 100, songAt: 102);
        for (var i = 0; i < 10; i++) {
          rec.videoAt((at: 103.0 + i, pos: 0.5 + i, error: error));
        }
        await rec.finish();
      }

      await take(error: 0.02);
      expect(rec.message, isNot(contains('싱크')));
      expect(
          hub.tracks.last.songStart,
          closeTo(
              -2.8 -
                  BeatEngine.outputLatency -
                  RecordingStore.defaultLatencyMs / 1000,
              0.002));
      await take(error: 0.5); // 느리게 온 값은 쓰지 않는다
      expect(rec.message, contains('싱크'));
    });

    test('방금 올린 내 녹음만 지우고, 다음 녹음을 시작하면 지울 수 없다', () async {
      final other = Track(
          id: 'o',
          roomId: 'r',
          userId: 'L',
          take: 1,
          name: '리더',
          instrument: '기타',
          path: 'r/L/o.wav',
          duration: 3,
          sampleRate: 1000,
          songStart: 0);
      hub.tracks.add(other);
      await begin();
      rec.songStarted(firstBeat: 100, songAt: 102);
      await rec.finish();
      final mine = hub.tracks.last;
      expect(rec.lastUploaded?.id, mine.id);
      expect(rec.canDeleteLast, isTrue);
      final before = rec.uploaded;
      await rec.deleteLast();
      expect(hub.tracks.map((t) => t.id), [other.id]);
      expect(rec.lastUploaded, isNull);
      expect(rec.uploaded, before + 1); // 트랙 화면이 다시 받는다
      expect(rec.message, contains('지웠어요'));

      await begin();
      rec.songStarted(firstBeat: 100, songAt: 102);
      await rec.finish();
      await begin(); // 다음 녹음을 시작하면 앞 녹음은 지울 수 없다
      expect(rec.lastUploaded, isNull);
      expect(rec.canDeleteLast, isFalse);
      await rec.finish(discard: true);
    });

    test('카운트 중에 멈추면 버린다', () async {
      await begin();
      await rec.finish();
      expect(mic.running, isFalse);
      expect(hub.tracks, isEmpty);
    });

    test('올리기에 실패하면 남겨 두고 다시 올릴 수 있다', () async {
      hub.uploadFails = true;
      await begin();
      rec.songStarted(firstBeat: 100, songAt: 102);
      await rec.finish();
      expect(rec.canRetry, isTrue);
      hub.uploadFails = false;
      await rec.upload();
      expect(hub.tracks, hasLength(1));
      expect(rec.canRetry, isFalse);
    });
  });

  group('합주방 녹음', () {
    late Hub hub;
    late AppState leader, member;

    setUp(() async {
      hub = Hub()
        ..bands = const [
          Band(id: 'b', name: '밴드', code: 'ABCD1234', ownerId: 'L', members: [
            BandMember(id: 'L', name: '리더', part: '기타'),
            BandMember(id: 'M', name: '멤버', part: '베이스'),
          ]),
        ];
      leader = AppState(rec: RecordingStore(mic: FakeMic()));
      member = AppState(
          rec: RecordingStore(
              mic: FakeMic()..take = MicTake(Pcm(Int16List(5000), 1000), 99)));
      await leader.attach(FakeBackend(hub, 'L'), '리더');
      await member.attach(FakeBackend(hub, 'M'), '멤버');
      await settle();
    });

    tearDown(() {
      leader.dispose();
      member.dispose();
    });

    test('멤버가 방에 들어가 각자 녹음하면 방에 쌓이고, 지우기 전까지 남는다', () async {
      final made = await leader.createRoom(RoomSettings(bpm: 90));
      await settle();
      final room = member.rooms.single;
      expect(room.id, made.room!.id);
      expect(await member.enterRoom(room), isNull);
      expect(hub.entered[room.id], contains('M'));

      await member.rec
          .begin(room: room.room, take: 1, from: 0, name: '멤버', part: '베이스');
      member.rec.songStarted(firstBeat: 100, songAt: 102);
      await member.rec.finish();
      expect(hub.tracks.single.roomId, room.id);

      // 설정을 바꿔도 녹음은 그대로 남는다.
      await leader.updateRoom(leader.rooms.single, RoomSettings(bpm: 120));
      await settle();
      expect(member.rooms.single.settings.bpm, 120);
      expect(member.rooms.single.room.trackCount, 1);
    });

    test('밴드 합주방은 내 녹음 목록에 나오지 않는다', () async {
      await leader.createRoom(RoomSettings());
      final personal = await FakeBackend(hub, 'L').createRoom(
          const RecRoom.draft(title: '혼자', bpm: 100, beats: 4));
      final mine = await FakeBackend(hub, 'L').rooms();
      expect(mine.map((r) => r.id), [personal.id]);
    });
  });

  test('웹에서 만든 방과 트랙을 읽는다', () {
    final r = RecRoom.fromJson({
      'id': 'x',
      'code': 'ABC123',
      'host_id': 'h',
      'vid': null,
      'title': '',
      'bpm': 92.0,
      'beats': 3,
      'start_sec': 0,
      'created_at': '2026-12-12T00:00:00Z',
      'tracks': [
        {'id': '1'},
      ],
    })!;
    expect((r.title, r.bpm, r.beats, r.trackCount), ('메트로놈', 92, 3, 1));
    expect(r.fits(videoId: null, bpm: 92, beats: 3), isTrue);
    expect(r.fits(videoId: 'v', bpm: 92, beats: 3), isFalse);
    expect(newUuid(), matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4')));
    expect(const BackendError('x').message, 'x');
  });
}
