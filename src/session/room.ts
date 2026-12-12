// ----- 방 만들기 / 참여 / 나가기 · 실시간 채널 -----
import { q } from '../cloud/client';
import { cloud, sb } from '../cloud/state';
import { emit } from '../lib/bus';
import { $, $input, el } from '../lib/dom';
import { errText } from '../lib/util';
import { renderLib, showNow } from '../library/view';
import { audio } from '../player/audio';
import { drawBeats } from '../player/beats';
import { getBar, getBeats, getBpm, getStart, save, updateEff } from '../player/settings';
import { metroRewind, setMetro } from '../player/metro';
import { tpPlaying } from '../player/transport';
import { isPlaying, loadVideo } from '../player/youtube';
import { liveOff, liveSync, onLiveRtc } from '../rtc/live';
import { onRtc, talkOff, talkSync, type RtcMsg } from '../rtc/talk';
import { invalidateSheet } from '../score/sheet';
import { app, cnt, yt } from '../state';
import type { MemberRow, SessionRow, TrackRow } from '../types';
import { syncClock } from './clock';
import { loadTracks, loadTracksSoon, mixHalt, onTrackRow } from './mixer';
import { recAbort } from './recorder';
import { M, presenceTrack, R, S, sessMsg, type Presence } from './state';
import { onStopSignal, onTake, type TakeSignal } from './take';

export const roomCodeFromUrl = (): string => {
  try {
    return (new URLSearchParams(location.search).get('room') || '').trim().toUpperCase();
  } catch {
    return '';
  }
};
function setRoomParam(code: string): void {
  try {
    const u = new URL(location.href);
    if (code) u.searchParams.set('room', code);
    else u.searchParams.delete('room');
    history.replaceState(null, '', u.pathname + u.search + u.hash);
  } catch {}
}
export function inviteLink(): string {
  const u = new URL(location.href);
  u.hash = '';
  u.search = '';
  u.searchParams.set('room', S.row!.code);
  return u.href;
}

/** 최근에 들어갔던 방 목록 */
export function loadRooms(): void {
  if (!cloud.user) {
    S.rooms = [];
    return;
  }
  q<{ sessions: SessionRow | null }[]>(
    sb()
      .from('session_members')
      .select('joined_at, sessions(id,code,title,vid,bpm,host_id,take,created_at)')
      .eq('user_id', cloud.user.id)
      .order('joined_at', { ascending: false })
      .limit(8),
  )
    .then((rows) => {
      S.rooms = (rows || []).map((r) => r.sessions).filter((r): r is SessionRow => !!r);
      if (!S.sid) emit('sess:rooms');
    })
    .catch(() => {});
}

export async function createRoom(): Promise<void> {
  if (!cloud.user) return sessMsg('먼저 로그인하세요.');
  if (!app.metro && (!app.curVid || !yt.ready)) return sessMsg('먼저 유튜브 곡을 불러오거나 [메트로놈]을 켜세요. 지금 곡과 설정으로 방이 만들어져요.');
  audio();
  let row: SessionRow | null = null;
  for (let i = 0; i < 3 && !row; i++) {
    try {
      row = await q<SessionRow>(
        sb()
          .from('sessions')
          .insert({
            vid: app.metro ? null : app.curVid,
            title: app.metro ? '' : app.curTitle || '',
            bpm: getBpm(),
            beats: getBeats(),
            start_sec: getStart(),
            bar: getBar(),
          })
          .select()
          .single(),
      );
    } catch (e) {
      // 방 코드가 겹치면(23505) 다시 시도
      if ((e as { code?: string }).code !== '23505' || i === 2) {
        sessMsg('방을 만들지 못했습니다: ' + errText(e));
        return;
      }
    }
  }
  await enterRoom(row);
  sessMsg('방을 만들었어요. [초대 링크 복사]로 함께할 사람에게 보내세요.');
}
export async function joinByCode(input: string): Promise<void> {
  const code = String(input || '')
    .trim()
    .toUpperCase();
  if (!/^[0-9A-Z]{6}$/.test(code)) return sessMsg('방 코드는 6자리예요.');
  if (!cloud.user) {
    S.wantCode = code;
    emit('sess:render');
    return;
  }
  try {
    const row = await q<SessionRow | SessionRow[]>(sb().rpc('join_session', { p_code: code }));
    await enterRoom(Array.isArray(row) ? row[0] : row);
  } catch (e) {
    sessMsg(/not found/.test(errText(e)) ? '방 ' + code + ' 을 찾지 못했습니다.' : '참여 실패: ' + errText(e));
    setRoomParam('');
  }
}
async function enterRoom(row: SessionRow | null): Promise<void> {
  if (!row) return;
  if (S.sid) await leaveRoom(true);
  S.sid = row.id;
  S.row = row;
  S.isHost = row.host_id === cloud.user!.id;
  S.handledTake = row.take;
  S.members = [];
  S.online = {};
  S.tracks = [];
  S.status = R.node ? '마이크 준비' : '대기';
  S.wantCode = '';
  S.clockRtt = -1;
  setRoomParam(row.code);
  applyRoomSong(row, null);
  emit('sess:render');
  subscribeRoom();
  syncClock();
  loadMembers();
  loadTracks();
  clearInterval(S.clockTimer);
  S.clockTimer = window.setInterval(() => {
    if (S.sid && !cnt.counting && !R.rec) syncClock();
  }, 120000);
}
export async function leaveRoom(quiet?: boolean): Promise<void> {
  if (R.rec) recAbort();
  mixHalt();
  clearInterval(S.clockTimer);
  if (S.ch) {
    try {
      await sb().removeChannel(S.ch);
    } catch {}
  }
  S.ch = null;
  S.sid = null;
  S.row = null;
  S.members = [];
  S.tracks = [];
  S.online = {};
  S.pendingUpload = null;
  S.armed = null;
  M.buf.clear();
  M.gains.clear();
  M.solo.clear();
  M.loading.clear();
  M.on = false;
  M.userSet = false;
  $input('mixOn').checked = false;
  talkOff();
  liveOff();
  setRoomParam('');
  if (!quiet) {
    emit('sess:render');
    sessMsg('');
    loadRooms();
  }
}
function roomGone(): void {
  if (!S.sid) return;
  leaveRoom().then(() => sessMsg('방장이 방을 삭제했습니다.'));
}

// 방의 곡/설정 적용 (내 싱크 보정 ms 는 기기마다 달라서 그대로 둠)
function applyRoomSong(row: SessionRow, prev: SessionRow | null): void {
  const songChanged = !prev || (['bpm', 'beats', 'start_sec', 'bar'] as const).some((k) => prev[k] !== row[k]);
  if (prev && prev.vid === row.vid && !songChanged) return;
  el.bpm.value = String(Math.round(row.bpm * 100) / 100);
  el.beatsN.value = String(row.beats);
  el.start.value = String(row.start_sec);
  el.bar.value = String(row.bar);
  drawBeats(0);
  updateEff();
  save();
  invalidateSheet();
  if (!row.vid) {
    // 메트로놈 방
    setMetro(true);
    if (!cnt.counting && !tpPlaying()) metroRewind();
    return;
  }
  setMetro(false);
  if (row.vid !== app.curVid) {
    el.url.value = 'https://youtu.be/' + row.vid;
    app.curSongId = null;
    app.landing = false;
    save();
    loadVideo(row.vid, row.start_sec);
    app.curTitle = row.title || '';
    showNow();
    renderLib();
  } else if (yt.ready && !cnt.counting && !isPlaying()) {
    try {
      yt.player!.seekTo(getStart(), true);
    } catch {}
  }
}

// ----- 실시간 채널 -----
/** 멤버 목록을 한 번이라도 받았는지 · 접속 정보만 보고 목록을 다시 받아 본 사람 (같은 사람으로 반복 조회하지 않게) */
let membersLoaded = false;
/** 방장이 나를 내보냈다는 알림을 받음 (나갈 때 안내 문구용) */
let kickedMe = false;
const askedFor = new Set<string>();
function subscribeRoom(): void {
  const sid = S.sid!;
  membersLoaded = false;
  kickedMe = false;
  askedFor.clear();
  let first = true;
  S.ch = sb()
    .channel('room-' + sid, { config: { presence: { key: cloud.user!.id }, broadcast: { self: false } } })
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'sessions', filter: 'id=eq.' + sid }, (p) => onRoomRow(p.new as SessionRow))
    .on('postgres_changes', { event: 'DELETE', schema: 'public', table: 'sessions' }, (p) => {
      if (p.old && p.old.id === sid) roomGone();
    })
    .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'tracks', filter: 'session_id=eq.' + sid }, loadTracksSoon)
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'tracks', filter: 'session_id=eq.' + sid }, (p) => onTrackRow(p.new as TrackRow))
    .on('postgres_changes', { event: 'DELETE', schema: 'public', table: 'tracks' }, (p) => {
      if (p.old && S.tracks.some((t) => t.id === p.old.id)) loadTracksSoon();
    })
    .on('postgres_changes', { event: '*', schema: 'public', table: 'session_members', filter: 'session_id=eq.' + sid }, () => loadMembers())
    .on('broadcast', { event: 'take' }, (m) => onTake(m.payload as TakeSignal))
    .on('broadcast', { event: 'stop' }, (m) => onStopSignal(m.payload as TakeSignal))
    // 방장이 누군가를 내보냄 — 누가 보냈든 DB 멤버 목록으로 확인한다 (목록에 없으면 loadMembers 가 방에서 나감)
    .on('broadcast', { event: 'kick' }, (m) => {
      if ((m.payload as { uid?: string }).uid === cloud.user!.id) kickedMe = true;
      loadMembers();
    })
    .on('broadcast', { event: 'rtc' }, (m) => {
      onRtc(m.payload as RtcMsg);
    })
    .on('broadcast', { event: 'live' }, (m) => {
      onLiveRtc(m.payload as RtcMsg);
    })
    .on('presence', { event: 'sync' }, () => {
      if (S.ch) {
        S.online = S.ch.presenceState() as unknown as Record<string, Presence[]>;
        // 접속해 있는데 멤버 목록에 없는 사람 = 방금 들어온 사람. DB 변경 알림을 못 받았어도 목록을 다시 받는다
        const fresh = Object.keys(S.online).filter((id) => !S.members.some((m) => m.user_id === id) && !askedFor.has(id));
        if (fresh.length && membersLoaded) {
          fresh.forEach((id) => askedFor.add(id));
          loadMembers();
        }
        emit('sess:members');
        talkSync();
        liveSync();
      }
    })
    .subscribe((st) => {
      if (st !== 'SUBSCRIBED' || S.sid !== sid) return;
      presenceTrack();
      if (!first) {
        // 다시 연결: 그 사이 바뀐 것 받기
        refreshRoom();
        loadMembers();
        loadTracks();
      }
      first = false;
    });
}
function refreshRoom(): void {
  const sid = S.sid;
  q<SessionRow | null>(sb().from('sessions').select('*').eq('id', sid).maybeSingle())
    .then((row) => {
      if (S.sid !== sid) return;
      if (!row) roomGone();
      else onRoomRow(row);
    })
    .catch(() => {});
}
function onRoomRow(row: SessionRow | null): void {
  if (!row || row.id !== S.sid) return;
  const prev = S.row;
  S.row = row;
  if (!S.isHost) applyRoomSong(row, prev);
  if (row.state === 'recording' && row.take > S.handledTake && row.start_at) onTake({ take: row.take, start_at: row.start_at });
  if (row.state === 'lobby' && prev && prev.state === 'recording') onStopSignal({ take: row.take });
  emit('sess:render');
}
/** 방장: 멤버 내보내기. 그 사람의 녹음 트랙은 남겨 둔다 (지우려면 믹서에서 삭제) */
export async function kickMember(uid: string): Promise<void> {
  const sid = S.sid;
  if (!sid || !S.isHost || uid === cloud.user!.id) return;
  const name = S.members.find((m) => m.user_id === uid)?.name || '참여자';
  try {
    await q(sb().from('session_members').delete().eq('session_id', sid).eq('user_id', uid));
  } catch (e) {
    sessMsg('내보내지 못했습니다: ' + errText(e));
    return;
  }
  // DELETE 변경 알림은 필터가 안 걸려 못 받을 수 있어서 채널로도 알린다
  S.ch?.send({ type: 'broadcast', event: 'kick', payload: { uid } }).catch(() => {});
  if (S.sid !== sid) return;
  S.members = S.members.filter((m) => m.user_id !== uid);
  emit('sess:members');
  sessMsg(name + ' 님을 방에서 내보냈습니다.');
}
function loadMembers(): void {
  const sid = S.sid;
  if (!sid) return;
  q<MemberRow[]>(sb().from('session_members').select('user_id,name,instrument,joined_at').eq('session_id', sid).order('joined_at'))
    .then((rows) => {
      if (S.sid !== sid) return;
      S.members = rows || [];
      membersLoaded = true;
      // 목록을 받기 전에 이미 접속해 있던 사람이 빠져 있으면 한 번 더 받는다
      const missing = Object.keys(S.online).filter((id) => !S.members.some((m) => m.user_id === id) && !askedFor.has(id));
      if (missing.length) {
        missing.forEach((id) => askedFor.add(id));
        loadMembers();
      }
      const me = S.members.find((m) => m.user_id === cloud.user!.id);
      if (me && document.activeElement !== $('sessInst')) $input('sessInst').value = me.instrument || '';
      if (!me) {
        const msg = kickedMe ? '방장이 방에서 내보냈습니다.' : '방에서 나가졌습니다.';
        kickedMe = false;
        leaveRoom().then(() => sessMsg(msg));
        return;
      }
      emit('sess:members');
    })
    .catch(() => {});
}
