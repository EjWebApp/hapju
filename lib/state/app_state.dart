import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/beat_engine.dart';
import '../backend/backend.dart';
import '../models/models.dart';
import '../models/recording.dart';
import 'recording_store.dart';

/// 앱 전체 상태.
///
/// 합주는 각자 집에서 한다. 밴드의 합주방은 DB 에 남고(리더가 지울 때까지),
/// 멤버는 아무 때나 방에 들어가 각자 연습하고 녹음을 쌓는다.
/// 밴드 실시간 채널은 두 가지만 한다.
/// - 접속 상태(presence): 누가 접속했고 어느 방에 있는지
/// - 메시지 rooms: 방이 생기거나 바뀌거나 지워졌으니 목록을 다시 받으라는 알림
class AppState extends ChangeNotifier {
  AppState({DateTime Function()? now, RecordingStore? rec})
      : _clock = now ?? DateTime.now,
        rec = rec ?? RecordingStore();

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
    await Future.wait([refreshBands(), _loadPractice()]);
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
    _clearRooms();
    practiceSeconds = {};
    solo = null;
    soloBpm = 100;
    soloCountIn = 4;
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

  /// 밴드를 만든 사람이 리더다. 리더는 한 명이고 넘겨주지 않는다.
  bool get isLeader => band != null && band!.ownerId == myId;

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
        _clearRooms();
        _openLink();
        if (next != null) unawaited(_prefs?.setString(_key('band'), next.id));
      }
      if (next != null) unawaited(refreshRooms());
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
    _clearRooms();
    unawaited(_prefs?.setString(_key('band'), b.id));
    _openLink();
    unawaited(refreshRooms());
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

  /// 나를 뺀 밴드 멤버와 지금 접속했는지
  List<Member> get members => [
        for (final m in band?.members ?? const <BandMember>[])
          if (m.id != myId)
            Member(
              id: m.id,
              name: m.name,
              part: m.part,
              online: _people.containsKey(m.id),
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
        _changed();
      },
    );
    _link = link;
    _track();
  }

  void _closeLink() {
    _link?.close();
    _link = null;
    connected = false;
    _people = {};
    _reloadedFor.clear();
  }

  void _track() => _link?.track({'name': myName, 'room': _currentRoom});

  void _onPresence(Map<String, List<Map<String, dynamic>>> people) {
    _people = people;
    // 새로 들어온 멤버면 목록을 다시 받는다 (사람마다 한 번만).
    final known = {for (final m in band?.members ?? const <BandMember>[]) m.id};
    final unknown =
        people.keys.where((id) => !known.contains(id) && _reloadedFor.add(id));
    if (unknown.toList().isNotEmpty) unawaited(refreshBands());
    _changed();
  }

  void _onMessage(String event, Map<String, dynamic> d) {
    if (event == 'rooms') unawaited(refreshRooms());
  }

  // ── 합주방 ─────────────────────────────────────────────────
  List<BandRoom> rooms = const [];
  bool roomsLoaded = false;
  String? roomsError;

  /// 지금 들어가 있는 방
  String? _currentRoom;
  final Set<String> _entered = {};

  void _clearRooms() {
    rooms = const [];
    roomsLoaded = false;
    roomsError = null;
    _currentRoom = null;
    _entered.clear();
  }

  Future<void> refreshRooms() async {
    final b = _backend, target = band;
    if (b == null || target == null) return;
    String? error;
    try {
      final list = await b.bandRooms(target.id);
      if (_backend != b || band?.id != target.id) return;
      rooms = list;
      roomsLoaded = true;
    } on BackendNotReady {
      error = '서버에 합주방 기능이 아직 설정되지 않았어요';
    } on BackendError catch (e) {
      error = e.message;
    }
    if (_backend != b || band?.id != target.id) return;
    roomsError = error;
    _changed();
  }

  BandRoom? roomById(String id) => rooms.where((r) => r.id == id).firstOrNull;

  /// 그 방에 지금 들어와 있는 사람 이름 (나 빼고)
  List<String> peopleIn(String roomId) => [
        for (final m in members)
          if ((_people[m.id] ?? const []).any((p) => p['room'] == roomId))
            m.name,
      ];

  /// 방에 들어가거나(id) 나올 때(null) 부른다. 다른 멤버에게 보인다.
  void setCurrentRoom(String? id) {
    if (_currentRoom == id) return;
    _currentRoom = id;
    _track();
    _changed();
  }

  /// 방 멤버가 되어 트랙을 읽고 올릴 수 있게 한다. 실패하면 안내문.
  Future<String?> enterRoom(BandRoom room) async {
    final b = _backend;
    if (b == null) return '먼저 로그인해 주세요';
    if (_entered.contains(room.id) || room.room.hostId == myId) return null;
    return _roomAction(() async {
      await b.enterBandRoom(room);
      _entered.add(room.id);
    }, refresh: false);
  }

  /// 리더: 방을 만든다. 만든 방을 돌려주고, 실패하면 안내문을 돌려준다.
  Future<({BandRoom? room, String? problem})> createRoom(
      RoomSettings settings) async {
    final b = _backend, target = band;
    if (b == null || target == null) {
      return (room: null, problem: '먼저 밴드를 골라 주세요');
    }
    BandRoom? made;
    final problem = await _roomAction(() async {
      made = await b.createBandRoom(target.id, settings);
    });
    return (room: made, problem: problem);
  }

  /// 리더: 방 설정을 바꾼다. 이미 쌓인 녹음은 그대로 둔다.
  Future<String?> updateRoom(BandRoom room, RoomSettings settings) async {
    final b = _backend;
    if (b == null) return '먼저 로그인해 주세요';
    return _roomAction(() => b.updateBandRoom(room, settings));
  }

  /// 리더: 방과 그 방의 녹음을 모두 지운다.
  Future<String?> deleteRoom(BandRoom room) async {
    final b = _backend;
    if (b == null) return '먼저 로그인해 주세요';
    return _roomAction(() => b.deleteRoom(room.room));
  }

  Future<String?> _roomAction(Future<void> Function() run,
      {bool refresh = true}) async {
    try {
      await run();
    } on BackendNotReady {
      return '서버에 합주방 기능이 아직 설정되지 않았어요';
    } on BackendError catch (e) {
      return e.message;
    }
    if (refresh) {
      _link?.send('rooms', const {});
      await refreshRooms();
    }
    return null;
  }

  // ── TAP ───────────────────────────────────────────────────
  final List<DateTime> _taps = [];

  void tapSoloTempo() {
    final bpm = tapBpm();
    if (bpm != null) setSoloBpm(bpm);
  }

  /// 최근 4번 두드린 간격의 평균으로 BPM 을 계산한다. 아직 모자라면 null.
  int? tapBpm() {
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
