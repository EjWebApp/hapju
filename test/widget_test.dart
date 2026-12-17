import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hapju/audio/beat_engine.dart';
import 'package:hapju/audio/click_sounds.dart';
import 'package:hapju/auth/auth_service.dart';
import 'package:hapju/backend/backend.dart';
import 'package:hapju/models/models.dart';
import 'package:hapju/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 메모리 안의 서버. 보낸 값은 실제처럼 JSON 을 거친다.
class Hub {
  List<Band> bands = [];
  final links = <HubLink>[];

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('합주', () {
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
      leader = AppState();
      member = AppState();
      await leader.attach(FakeBackend(hub, 'L'), '리더');
      // 멤버 기기는 시계가 3초 틀어져 있다고 치자.
      await member.attach(FakeBackend(hub, 'M', skewMs: 3000), '멤버');
      await settle();
    });

    tearDown(() {
      leader.dispose();
      member.dispose();
    });

    Future<void> join() async {
      leader.prepareInvites();
      leader.sendInvites();
      member.acceptInvite();
      await settle();
    }

    test('실제 접속한 사람만 센다', () {
      expect(leader.onlineCount, 2);
      expect(leader.bandSize, 3);
      expect(leader.members.map((m) => (m.id, m.online)),
          [('M', true), ('X', false)]);
    });

    test('초대는 접속한 멤버에게만 가고, 수락하면 들어온다', () async {
      leader.prepareInvites();
      expect(leader.invitees.map((m) => m.id), ['M']);
      leader.sendInvites();
      expect(member.invite?.session.leaderName, '리더');
      expect(leader.members.first.status, InviteStatus.pending);
      member.acceptInvite();
      await settle();
      expect(leader.members.first.status, InviteStatus.accepted);
      expect(leader.acceptedCount, 1);
    });

    test('거절, 그리고 다시 초대', () {
      leader.prepareInvites();
      leader.sendInvites();
      member.declineInvite();
      expect(leader.members.first.status, InviteStatus.declined);
      leader.reinvite();
      expect(leader.members.first.status, InviteStatus.pending);
      expect(member.invite, isNotNull);
    });

    test('재생: 같은 명령을 받고, 시계가 달라도 남은 시간이 같다', () async {
      await join();
      leader.startSession();
      leader.playAll();
      final a = leader.hosting!.cue!, b = member.joined!.cue!;
      expect(b.id, a.id);
      expect(member.joined!.live, isTrue);
      // 멤버의 서버 시각은 자기 시계 + 3초로 계산돼야 한다.
      expect(member.serverNowMs - leader.serverNowMs, closeTo(3000, 30));
      expect(a.startAtMs - leader.serverNowMs,
          closeTo(AppState.startLeadMs, 30));
      leader.pauseAll(atSec: 12.5);
      expect(member.joined!.cue, isNull);
      expect(member.joined!.posSec, 12.5);
    });

    test('설정이 멤버에게 전해지고, 메트로놈 템포 변경은 다시 맞춰 시작한다', () async {
      await join();
      leader.startSession();
      leader.playAll();
      final first = member.joined!.cue!.id;
      leader.setBpm(132);
      await settle(450);
      expect(member.joined!.settings.bpm, 132);
      expect(member.joined!.cue!.id, isNot(first));
      expect(member.joined!.cue!.countIn, 0);
    });

    test('멤버 요청: 일시정지는 허락한 경우만, 템포는 승인해야', () async {
      await join();
      leader.startSession();
      leader.playAll();
      leader.settings.allowMemberPause = false;
      member.askPause(3);
      expect(leader.hosting!.cue, isNotNull);
      leader.settings.allowMemberPause = true;
      member.askPause(3);
      expect(leader.hosting!.cue, isNull);
      expect(leader.hosting!.posSec, 3);

      leader.settings.allowTempoRequest = true;
      member.askTempo(90);
      expect(leader.tempoRequest?.bpm, 90);
      expect(leader.settings.bpm, 100);
      leader.answerTempoRequest(true);
      expect(leader.settings.bpm, 90);
    });

    test('늦게 온 멤버는 진행 중인 합주로 들어간다', () async {
      leader.prepareInvites();
      leader.sendInvites();
      member.expireInvite();
      expect(member.ongoing?.leaderId, 'L');
      member.joinSession(member.ongoing!);
      await settle();
      expect(leader.acceptedCount, 1);
    });

    test('리더가 끝내면 멤버도 닫히고, 남은 흔적이 없다', () async {
      await join();
      leader.endSession();
      expect(member.joined, isNull);
      expect(member.closedReason, isNotNull);
      expect(member.ongoing, isNull);
      expect(leader.members.first.status, InviteStatus.none);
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

  test('첫 박은 나머지 박과 같은 소리이고 크기만 두 배 이상이다', () {
    for (final s in ClickSound.values) {
      List<int> samples(bool accent) {
        final wav = ClickSounds.wav(s, accent: accent);
        expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
        return wav.buffer.asInt16List(44);
      }

      final first = samples(true), other = samples(false);
      expect(first.length, other.length);
      const ratio = ClickSounds.accentPeak / ClickSounds.normalPeak;
      expect(ratio, greaterThan(2));
      for (var i = 0; i < first.length; i++) {
        expect(first[i], closeTo(other[i] * ratio, 2));
      }
      expect(other.map((v) => v.abs()).reduce((a, b) => a > b ? a : b),
          greaterThan(14000));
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
    final s = Song.fromLibrary(
        {'vid': 'r-Z8KuwI7Gc', 'title': '곡', 'bpm': 92.4, 'beats': 3, 'start': 10, 'end': 20})!;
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

  test('템포 범위와 시간 입력', () {
    final s = AppState()..setBpm(500);
    expect(s.settings.bpm, 300);
    s.setBpm(10);
    expect(s.settings.bpm, 30);
    expect(parseSec('1:05'), 65);
    expect(parseSec('90'), 90);
    expect(parseSec('1:75'), isNull);
    s.dispose();
  });
}
