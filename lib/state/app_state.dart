import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/beat_engine.dart';
import '../backend/backend.dart';
import '../models/models.dart';
import '../models/recording.dart';
import 'recording_store.dart';

/// 받은 초대장
class Invite {
  const Invite(this.session, this.expiresAt);
  final HostSession session;
  final DateTime expiresAt;
}

/// 앱 전체 상태.
///
/// 합주는 DB 에 남기지 않고 밴드 실시간 채널로만 주고받는다.
/// - 접속 상태(presence): 누가 접속했는지, 리더의 [HostSession], 참여 중인 합주 id
/// - 메시지: host(합주 상태) · invite(초대) · reply(응답) · ask(멤버의 요청) · end(끝)
class AppState extends ChangeNotifier {
  AppState({DateTime Function()? now, RecordingStore? rec})
      : _clock = now ?? DateTime.now,
        rec = rec ?? RecordingStore();

  static const inviteTimeout = Duration(seconds: 30);

  /// [모두 재생]을 누르고 카운트가 시작될 때까지. 모든 기기에 전해질 시간.
  static const startLeadMs = 2000;

  final DateTime Function() _clock;

  /// 녹음하기와 올리기
  final RecordingStore rec;

  Backend? _backend;
  Backend? get backend => _backend;
  BandLink? _link;
  String myName = '';
  String get myId => _backend?.userId ?? '';

  bool _disposed = false;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // ── 로그인 ────────────────────────────────────────────────
  Future<void> attach(Backend backend, String name) async {
    if (_backend?.userId == backend.userId) return;
    detach();
    _backend = backend;
    rec.backend = backend;
    myName = name;
    loading = true;
    _changed();
    await _loadPrefs();
    await Future.wait([refreshBands(), _loadPractice(), _syncClock()]);
  }

  void detach() {
    _closeLink();
    _backend = null;
    rec.reset();
    myName = '';
    bands = const [];
    band = null;
    setupNeeded = false;
    loadError = null;
    loading = false;
    practiceSeconds = {};
    settings = SessionSettings();
    solo = null;
    soloBpm = 100;
    soloCountIn = 4;
    invitedIds.clear();
    _changed();
  }

  // ── 밴드 ─────────────────────────────────────────────────
  List<Band> bands = const [];
  Band? band;
  bool loading = false;

  /// DB 에 밴드 테이블이 아직 없음
  bool setupNeeded = false;
  String? loadError;

  /// 실시간 채널에 연결됐는지
  bool connected = false;

  Future<void> refreshBands({String? select}) async {
    final b = _backend;
    if (b == null) return;
    try {
      final list = await b.bands();
      if (_backend != b) return;
      bands = list;
      setupNeeded = false;
      loadError = null;
      final want = select ?? band?.id ?? _prefs?.getString(_key('band'));
      final next =
          list.where((x) => x.id == want).firstOrNull ?? list.firstOrNull;
      final changed = next?.id != band?.id;
      band = next;
      if (changed) {
        _openLink();
        if (next != null) unawaited(_prefs?.setString(_key('band'), next.id));
      }
    } on BackendNotReady {
      setupNeeded = true;
    } on BackendError catch (e) {
      loadError = e.message;
    }
    loading = false;
    _changed();
  }

  void selectBand(Band b) {
    if (b.id == band?.id) return;
    band = b;
    invitedIds.clear();
    unawaited(_prefs?.setString(_key('band'), b.id));
    _openLink();
    _changed();
  }

  /// 실패하면 안내문을, 성공하면 null 을 돌려준다.
  Future<String?> createBand(String name, String part) =>
      _bandAction((b) => b.createBand(name, part));
  Future<String?> joinBand(String code, String part) =>
      _bandAction((b) => b.joinBand(code, part));
  Future<String?> leaveBand(Band target) => _bandAction((b) async {
        await b.leaveBand(target);
        return null;
      });

  Future<String?> _bandAction(Future<String?> Function(Backend b) run) async {
    final b = _backend;
    if (b == null) return '먼저 로그인해 주세요';
    try {
      final id = await run(b);
      await refreshBands(select: id);
      return null;
    } on BackendNotReady {
      setupNeeded = true;
      _changed();
      return '서버에 밴드 기능이 아직 설정되지 않았어요';
    } on BackendError catch (e) {
      return e.message;
    }
  }

  /// 나를 뺀 밴드 멤버와 지금 상태
  List<Member> get members => [
        for (final m in band?.members ?? const <BandMember>[])
          if (m.id != myId)
            Member(
              id: m.id,
              name: m.name,
              part: m.part,
              online: _people.containsKey(m.id),
              status: _statusOf(m.id),
            ),
      ];

  /// 밴드에서 내가 맡은 파트
  String get myPart =>
      band?.members.where((m) => m.id == myId).firstOrNull?.part ?? '';

  int get bandSize => band?.members.length ?? 0;
  int get onlineCount => band == null
      ? 0
      : members.where((m) => m.online).length + (connected ? 1 : 0);

  // ── 실시간 채널 ────────────────────────────────────────────
  Map<String, List<Map<String, dynamic>>> _people = {};
  final Set<String> _reloadedFor = {};

  void _openLink() {
    _closeLink();
    final b = _backend, target = band;
    if (b == null || target == null) return;
    late final BandLink link;
    bool current() => identical(_link, link);
    link = b.openLink(
      target.id,
      onPresence: (p) {
        if (current()) _onPresence(p);
      },
      onMessage: (e, d) {
        if (current()) _onMessage(e, d);
      },
      onStatus: (ok) {
        if (!current()) return;
        connected = ok;
        if (ok) unawaited(_syncClock());
        _changed();
      },
    );
    _link = link;
    _track();
  }

  void _closeLink() {
    if (_hosting != null) endSession();
    if (joined != null) leaveSession();
    _link?.close();
    _link = null;
    connected = false;
    _people = {};
    _sessions.clear();
    _reloadedFor.clear();
    invite = null;
  }

  void _track() => _link?.track({
        'name': myName,
        'host': _hosting?.toJson(),
        'join': joined?.sid,
      });

  void _onPresence(Map<String, List<Map<String, dynamic>>> people) {
    _people = people;
    // 새로 들어온 멤버면 목록을 다시 받는다 (사람마다 한 번만).
    final known = {for (final m in band?.members ?? const <BandMember>[]) m.id};
    final unknown =
        people.keys.where((id) => !known.contains(id) && _reloadedFor.add(id));
    if (unknown.toList().isNotEmpty) unawaited(refreshBands());

    final hosting = <String>{};
    for (final e in people.entries) {
      for (final p in e.value) {
        final h = HostSession.fromJson(p['host']);
        if (h == null || h.leaderId != e.key) continue;
        hosting.add(h.leaderId);
        _applyHost(h);
      }
    }
    _sessions.removeWhere((leader, _) => !hosting.contains(leader));
    _watchLeader(hosting);
    _changed();
  }

  void _onMessage(String event, Map<String, dynamic> d) {
    switch (event) {
      case 'host':
        final h = HostSession.fromJson(d);
        if (h != null && h.leaderId != myId) _applyHost(h);
      case 'invite':
        final h = HostSession.fromJson(d['host']);
        final to = d['to'];
        if (h == null || to is! List || !to.contains(myId)) return;
        _applyHost(h);
        if (_hosting != null || joined != null) return;
        invite = Invite(h, _clock().add(inviteTimeout));
      case 'reply':
        final me = _hosting;
        if (me == null || d['sid'] != me.sid || d['uid'] is! String) return;
        _replies[d['uid'] as String] =
            d['accept'] == true ? InviteStatus.accepted : InviteStatus.declined;
      case 'ask':
        _onAsk(d);
      case 'end':
        final leader = d['leaderId'];
        if (leader is! String) return;
        _ended.add('${d['sid']}');
        _sessions.remove(leader);
        if (invite?.session.sid == d['sid']) invite = null;
        if (joined?.sid == d['sid']) _closeJoined('리더가 합주를 끝냈어요');
    }
    _changed();
  }

  // ── 서버 시계 ──────────────────────────────────────────────
  double _clockOffset = 0;
  DateTime? _clockAt;

  double get serverNowMs =>
      _clock().microsecondsSinceEpoch / 1000 + _clockOffset;

  /// 왕복이 가장 짧았던 측정값을 쓴다 (기존 웹과 같은 방식).
  Future<void> _syncClock() async {
    final b = _backend;
    if (b == null) return;
    final last = _clockAt;
    if (last != null && _clock().difference(last).inMinutes < 2) return;
    _clockAt = _clock();
    double? bestRtt;
    var offset = _clockOffset;
    for (var i = 0; i < 6; i++) {
      try {
        final t0 = _clock().microsecondsSinceEpoch / 1000;
        final s = await b.serverNow();
        final t1 = _clock().microsecondsSinceEpoch / 1000;
        if (bestRtt == null || t1 - t0 < bestRtt) {
          bestRtt = t1 - t0;
          offset = s - (t0 + t1) / 2;
        }
      } catch (_) {
        continue;
      }
    }
    if (bestRtt == null) {
      _clockAt = null;
    } else {
      _clockOffset = offset;
    }
  }

  // ── 합주: 리더 ─────────────────────────────────────────────
  SessionSettings settings = SessionSettings();
  final Set<String> invitedIds = {};

  HostSession? _hosting;
  HostSession? get hosting => _hosting;
  final Map<String, DateTime> _invitedAt = {};
  final Map<String, InviteStatus> _replies = {};
  Timer? _expireTimer;
  Timer? _hostDebounce;

  /// 멤버가 보낸 템포 변경 요청 (리더 화면에서 승인)
  ({String name, int bpm})? tempoRequest;

  void update(void Function(SessionSettings s) change) {
    change(settings);
    _publishSoon();
    _changed();
  }

  void setSong(Song? song) => update((s) {
        s.song = song;
        if (song == null) return;
        if (song.bpm != null) s.bpm = song.bpm!.clamp(30, 300);
        final beats = song.beats;
        if (beats != null && beats != s.timeSignature.beats) {
          s.timeSignature =
              TimeSignature.common.where((t) => t.beats == beats).firstOrNull ??
                  TimeSignature(beats.clamp(1, 16), 4);
        }
        s.startSec = song.startSec;
        s.loopStartSec = song.startSec;
        s.loopEndSec = song.endSec;
        s.loop = song.endSec > song.startSec;
      });

  /// 녹음하는 중에는 박자가 바뀌면 트랙끼리 어긋나므로 템포를 바꾸지 않는다.
  bool get takeRunning => (_hosting?.cue?.take ?? 0) > 0;

  void setBpm(int bpm) {
    if (takeRunning) return;
    settings.bpm = bpm.clamp(30, 300);
    _publishSoon(tempoChanged: true);
    _changed();
  }

  void toggleInvite(String memberId) {
    if (!invitedIds.remove(memberId)) invitedIds.add(memberId);
    _changed();
  }

  /// 초대할 사람 중 지금 접속해 있는 사람
  List<Member> get invitees =>
      members.where((m) => m.online && invitedIds.contains(m.id)).toList();

  /// 합주 설정 화면을 열 때: 접속한 사람을 모두 골라 둔다.
  void prepareInvites() {
    invitedIds
      ..clear()
      ..addAll(members.where((m) => m.online).map((m) => m.id));
    unawaited(_syncClock());
    _changed();
  }

  void sendInvites() {
    invite = null;
    final fresh = _hosting == null;
    _hosting ??= HostSession(
      sid: '$myId-${_clock().millisecondsSinceEpoch}',
      leaderId: myId,
      leaderName: myName,
      settings: settings,
      rev: 0,
    );
    _publish();
    _invite(invitees.map((m) => m.id));
    // 녹음은 켜진 채로 시작한다. 끄는 건 리더가 고른다.
    if (fresh) unawaited(_recordByDefault());
  }

  Future<void> _recordByDefault() async {
    final problem = await setRecording(true);
    if (problem != null) debugPrint('녹음을 켜지 못했습니다: $problem');
  }

  void reinvite() => _invite(members
      .where((m) => m.online && m.status != InviteStatus.accepted)
      .map((m) => m.id));

  void inviteOne(String id) => _invite([id]);

  void _invite(Iterable<String> ids) {
    final h = _hosting;
    final to = ids.toList();
    if (h == null || to.isEmpty) return;
    for (final id in to) {
      _replies.remove(id);
      _invitedAt[id] = _clock();
    }
    _link?.send('invite', {'host': h.toJson(), 'to': to});
    _expireTimer?.cancel();
    _expireTimer = Timer(inviteTimeout + const Duration(seconds: 3), _changed);
    _changed();
  }

  InviteStatus _statusOf(String id) {
    final h = _hosting;
    if (h == null) return InviteStatus.none;
    if ((_people[id] ?? const []).any((p) => p['join'] == h.sid)) {
      return InviteStatus.accepted;
    }
    final reply = _replies[id];
    if (reply == InviteStatus.declined) return InviteStatus.declined;
    final at = _invitedAt[id];
    if (at == null) return InviteStatus.none;
    // 수락은 했지만 접속 상태가 아직 안 온 잠깐은 대기로 본다.
    final waited = _clock().difference(at);
    return waited > inviteTimeout + const Duration(seconds: 2)
        ? InviteStatus.expired
        : InviteStatus.pending;
  }

  List<Member> get acceptedMembers =>
      members.where((m) => m.status == InviteStatus.accepted).toList();
  int get acceptedCount => acceptedMembers.length;
  int get invitedCount =>
      members.where((m) => m.status != InviteStatus.none).length;

  void _publish(
      {bool? live,
      PlayCue? cue,
      bool clearCue = false,
      double? posSec,
      RecRoom? room,
      bool? recording}) {
    final h = _hosting;
    if (h == null) return;
    _hostDebounce?.cancel();
    final next = HostSession(
      sid: h.sid,
      leaderId: h.leaderId,
      leaderName: h.leaderName,
      settings: settings,
      rev: h.rev + 1,
      live: live ?? h.live,
      cue: clearCue ? null : cue ?? h.cue,
      posSec: posSec ?? h.posSec,
      room: room ?? h.room,
      recording: recording ?? h.recording,
    );
    _hosting = next;
    _link?.send('host', next.toJson());
    _track();
  }

  void _publishSoon({bool tempoChanged = false}) {
    final h = _hosting;
    if (h == null) return;
    _hostDebounce?.cancel();
    _hostDebounce = Timer(const Duration(milliseconds: 350), () {
      // 메트로놈 합주 중에 템포가 바뀌면 모두 새 템포로 동시에 다시 시작한다.
      if (tempoChanged && _hosting?.cue != null && settings.song == null) {
        _publish(cue: _newCue(posSec: 0, countIn: 0));
      } else {
        _publish();
      }
      _changed();
    });
  }

  int _cueId = 0;
  PlayCue _newCue(
          {required double posSec, required int countIn, int take = 0}) =>
      PlayCue(
        id: _cueId = max(_cueId + 1, _clock().millisecondsSinceEpoch),
        startAtMs: serverNowMs + startLeadMs,
        posSec: posSec,
        countIn: countIn,
        take: take,
      );

  // ── 합주 녹음 ──────────────────────────────────────────────
  final Map<String, int> _takes = {};

  /// 리더: 다음 재생부터 녹음할지. 실패하면 안내문을 돌려준다.
  /// 켜면 녹음이 모일 방을 만들고, 멤버도 각자 녹음을 켤 수 있게 된다.
  Future<String?> setRecording(bool on) async {
    if (_hosting == null) return null;
    if (!on) {
      rec.setArmed(false);
      _publish(recording: false);
      _changed();
      return null;
    }
    if (!await rec.allowMic()) return '마이크 권한을 허용해야 녹음할 수 있어요';
    final problem = await _openRoom();
    if (problem != null || _hosting == null) return problem;
    rec.setArmed(true);
    _publish(recording: true);
    _changed();
    return null;
  }

  /// 지금 곡에 맞는 녹음 방을 준비한다.
  Future<String?> _openRoom() async {
    final b = _backend, h = _hosting;
    if (b == null || h == null) return null;
    final beats = settings.timeSignature.beats, vid = settings.song?.videoId;
    if (h.room?.fits(videoId: vid, bpm: settings.bpm, beats: beats) ?? false) {
      return null;
    }
    try {
      final room = await b.createRoom(RecRoom.draft(
        title: settings.title,
        videoId: vid,
        bpm: settings.bpm,
        beats: beats,
        startSec: vid == null ? 0 : settings.playFromSec.toDouble(),
      ));
      if (_hosting?.sid == h.sid) _publish(room: room);
      return null;
    } on BackendNotReady {
      return '서버에 녹음 기능이 아직 설정되지 않았어요';
    } on BackendError catch (e) {
      return e.message;
    }
  }

  /// 멤버: 내 연주를 녹음할지
  Future<String?> setMyRecording(bool on) async {
    if (on && !await rec.allowMic()) return '마이크 권한을 허용해야 녹음할 수 있어요';
    rec.setArmed(on && joined != null);
    return null;
  }

  final Set<String> _entered = {};

  /// 녹음하지 않는 멤버도 나중에 들을 수 있게 방에 들어가 둔다.
  Future<void> _enterRoom(RecRoom? room) async {
    final b = _backend;
    if (b == null || room == null || !_entered.add(room.id)) return;
    try {
      await b.joinRoom(room.code);
    } catch (e) {
      _entered.remove(room.id);
      debugPrint('녹음 방에 들어가지 못했습니다: $e');
    }
  }

  void startSession() {
    _publish(
        live: true, clearCue: true, posSec: settings.playFromSec.toDouble());
    _changed();
  }

  /// 모든 기기에서 같은 순간에 카운트를 시작한다.
  /// 녹음이 켜져 있는데 시작하지 못하면 안내문을 돌려준다.
  Future<String?> playAll({double? fromSec}) async {
    if (_hosting?.recording ?? false) {
      // 곡이 바뀌었으면 새 방에 모은다.
      final problem = await _openRoom();
      if (problem != null) return problem;
    }
    final h = _hosting;
    if (h == null) return null;
    final room = h.recording ? h.room : null;
    final from = fromSec ?? h.posSec;
    final take = room == null
        ? 0
        : _takes.update(room.id, (n) => n + 1, ifAbsent: () => 1);
    _publish(
        cue: _newCue(posSec: from, countIn: settings.countIn, take: take),
        posSec: from);
    _changed();
    return null;
  }

  void pauseAll({double? atSec}) {
    if (_hosting == null) return;
    _publish(clearCue: true, posSec: atSec);
    _changed();
  }

  void endSession() {
    final h = _hosting;
    if (h == null) return;
    _hostDebounce?.cancel();
    _expireTimer?.cancel();
    _link?.send('end', {'sid': h.sid, 'leaderId': h.leaderId});
    _hosting = null;
    rec.setArmed(false);
    tempoRequest = null;
    _invitedAt.clear();
    _replies.clear();
    _track();
    _changed();
  }

  void _onAsk(Map<String, dynamic> d) {
    final h = _hosting;
    if (h == null || d['sid'] != h.sid) return;
    if (d['kind'] == 'pause' && settings.allowMemberPause && h.cue != null) {
      final pos = d['posSec'];
      pauseAll(atSec: pos is num ? pos.toDouble() : null);
    }
    final bpm = d['bpm'];
    if (d['kind'] == 'tempo' && settings.allowTempoRequest && bpm is num) {
      tempoRequest = (
        name: d['name'] as String? ?? '멤버',
        bpm: bpm.round().clamp(30, 300),
      );
    }
  }

  void answerTempoRequest(bool accept) {
    final r = tempoRequest;
    tempoRequest = null;
    if (accept && r != null) setBpm(r.bpm);
    _changed();
  }

  // ── 합주: 멤버 ─────────────────────────────────────────────
  final Map<String, HostSession> _sessions = {};
  final Set<String> _ended = {};

  Invite? invite;
  HostSession? joined;

  /// 합주가 밖에서 끝났을 때 화면에 보여 줄 말
  String? closedReason;
  Timer? _leaderGone;

  /// 지금 들어갈 수 있는 합주 (초대를 놓쳤거나 늦게 접속했을 때)
  HostSession? get ongoing =>
      _hosting != null || joined != null ? null : _sessions.values.firstOrNull;

  void _applyHost(HostSession h) {
    if (h.leaderId == myId || _ended.contains(h.sid)) return;
    final mine = joined;
    if (mine != null && mine.sid == h.sid && mine.rev > h.rev) return;
    final old = _sessions[h.leaderId];
    if (old != null && old.sid == h.sid && old.rev >= h.rev) return;
    _sessions[h.leaderId] = h;
    if (joined?.sid == h.sid) {
      joined = h;
      unawaited(_enterRoom(h.room));
    }
  }

  /// 리더의 연결이 끊기면 잠깐 기다렸다가 닫는다.
  void _watchLeader(Set<String> hosting) {
    final j = joined;
    if (j == null || hosting.contains(j.leaderId)) {
      _leaderGone?.cancel();
      _leaderGone = null;
      return;
    }
    _leaderGone ??= Timer(const Duration(seconds: 12), () {
      _leaderGone = null;
      _closeJoined('리더와 연결이 끊겼어요');
      _changed();
    });
  }

  void acceptInvite() {
    final i = invite;
    invite = null;
    if (i != null) joinSession(_sessions[i.session.leaderId] ?? i.session);
  }

  void declineInvite() {
    final i = invite;
    invite = null;
    if (i != null) {
      _link
          ?.send('reply', {'sid': i.session.sid, 'uid': myId, 'accept': false});
    }
    _changed();
  }

  /// 시간이 지나 저절로 닫힘
  void expireInvite() {
    invite = null;
    _changed();
  }

  void joinSession(HostSession s) {
    joined = s;
    closedReason = null;
    unawaited(_syncClock());
    unawaited(_enterRoom(s.room));
    // 내 녹음도 켜 둔다. 리더가 녹음을 켜 둔 동안에만 실제로 녹음한다.
    unawaited(setMyRecording(true));
    _link?.send('reply', {'sid': s.sid, 'uid': myId, 'accept': true});
    _track();
    _changed();
  }

  void leaveSession() {
    joined = null;
    rec.setArmed(false);
    closedReason = null;
    _leaderGone?.cancel();
    _leaderGone = null;
    _track();
    _changed();
  }

  void _closeJoined(String reason) {
    leaveSession();
    closedReason = reason;
  }

  void askPause(double? posSec) => _ask({'kind': 'pause', 'posSec': posSec});
  void askTempo(int bpm) => _ask({'kind': 'tempo', 'bpm': bpm, 'name': myName});
  void _ask(Map<String, dynamic> d) {
    final j = joined;
    if (j != null) _link?.send('ask', {...d, 'sid': j.sid});
  }

  // ── TAP ───────────────────────────────────────────────────
  final List<DateTime> _taps = [];

  void tapTempo() {
    final bpm = _tapBpm();
    if (bpm != null) setBpm(bpm);
  }

  void tapSoloTempo() {
    final bpm = _tapBpm();
    if (bpm != null) setSoloBpm(bpm);
  }

  /// 최근 4번 두드린 간격의 평균으로 BPM 을 계산한다. 아직 모자라면 null.
  int? _tapBpm() {
    final now = _clock();
    if (_taps.isNotEmpty && now.difference(_taps.last).inMilliseconds > 2000) {
      _taps.clear();
    }
    _taps.add(now);
    if (_taps.length > 5) _taps.removeAt(0);
    if (_taps.length < 2) return null;
    final total = _taps.last.difference(_taps.first).inMilliseconds;
    if (total <= 0) return null;
    return (60000 * (_taps.length - 1) / total).round();
  }

  // ── 개인 연습 ──────────────────────────────────────────────
  Song? solo;
  int soloBpm = 100;
  int soloCountIn = 4;

  void setSoloSong(Song song) {
    solo = song;
    if (song.bpm != null) soloBpm = song.bpm!.clamp(30, 300);
    _saveSolo();
    _changed();
  }

  void setSoloBpm(int bpm) {
    soloBpm = bpm.clamp(30, 300);
    _saveSolo();
    _changed();
  }

  void setSoloCountIn(int v) {
    soloCountIn = v;
    _saveSolo();
    _changed();
  }

  /// 기존 웹에 저장한 '내 노래'
  Future<List<Song>> librarySongs() async =>
      await _backend?.librarySongs() ?? const [];

  /// 날짜별 연습 시간(초). 하루 1분 이상이면 연습한 날로 센다.
  Map<DateTime, int> practiceSeconds = {};
  static const practiceMinimum = 60;

  int get streakDays => streakOf({
        for (final e in practiceSeconds.entries)
          if (e.value >= practiceMinimum) e.key,
      }, _clock());

  bool get practicedToday {
    final n = _clock();
    return (practiceSeconds[DateTime(n.year, n.month, n.day)] ?? 0) >=
        practiceMinimum;
  }

  Future<void> _loadPractice() async {
    final b = _backend;
    if (b == null) return;
    try {
      final days = await b.practiceDays();
      if (_backend != b) return;
      practiceSeconds = {
        for (final e in days.entries)
          DateTime(e.key.year, e.key.month, e.key.day): e.value,
      };
      _changed();
    } on BackendNotReady {
      setupNeeded = true;
    } on BackendError {
      return;
    }
  }

  Future<void> addPractice(int seconds) async {
    if (seconds < 1) return;
    final n = _clock();
    final day = DateTime(n.year, n.month, n.day);
    practiceSeconds[day] = (practiceSeconds[day] ?? 0) + seconds;
    _changed();
    try {
      await _backend?.addPractice(day, seconds);
    } catch (e) {
      debugPrint('연습 기록을 저장하지 못했습니다: $e');
    }
  }

  // ── 이 기기에 저장 ──────────────────────────────────────────
  SharedPreferences? _prefs;
  String _key(String name) => 'hapju.$myId.$name';

  Future<void> _loadPrefs() async {
    try {
      final p = _prefs ??= await SharedPreferences.getInstance();
      rec.setLatency(
          p.getInt(_recLatencyKey) ?? RecordingStore.defaultLatencyMs);
      BeatEngine.screenAdjustMs = p.getInt('hapju.screenAdjust') ?? 0;
      final raw = p.getString(_key('solo'));
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      solo = Song.fromJson(j['song']);
      soloBpm = ((j['bpm'] as num?)?.round() ?? 100).clamp(30, 300);
      soloCountIn = (j['countIn'] as num?)?.round() ?? 4;
    } catch (e) {
      debugPrint('저장한 값을 읽지 못했습니다: $e');
    }
  }

  // 녹음 보정이 출력 지연을 뺀 나머지만 뜻하게 바뀌어, 예전 값과 섞이지 않게 키를 바꿨다.
  static const _recLatencyKey = 'hapju.recLatency2';

  void setRecLatency(int ms) {
    rec.setLatency(ms);
    unawaited(_prefs?.setInt(_recLatencyKey, rec.latencyMs));
  }

  /// 화면 박자를 소리보다 더 늦출 값(ms). 블루투스 이어폰처럼 소리가 늦을 때.
  int get screenAdjustMs => BeatEngine.screenAdjustMs;
  void setScreenAdjust(int ms) {
    BeatEngine.screenAdjustMs = ms.clamp(-300, 600);
    unawaited(_prefs?.setInt('hapju.screenAdjust', BeatEngine.screenAdjustMs));
    _changed();
  }

  void _saveSolo() {
    unawaited(_prefs?.setString(
        _key('solo'),
        jsonEncode({
          'song': solo?.toJson(),
          'bpm': soloBpm,
          'countIn': soloCountIn,
        })));
  }

  @override
  void dispose() {
    _closeLink();
    _disposed = true;
    _expireTimer?.cancel();
    _hostDebounce?.cancel();
    _leaderGone?.cancel();
    rec.dispose();
    super.dispose();
  }
}

/// 위젯 트리 어디서나 AppState 를 꺼내 쓰기 위한 InheritedNotifier.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 가 위젯 트리에 없습니다');
    return scope!.notifier!;
  }

  /// 다시 그리지 않고 값만 읽을 때 (버튼 콜백 등)
  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    return scope!.notifier!;
  }
}
