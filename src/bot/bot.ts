// ================================================================
// 합주 테스트 봇 (개발용 — bot.html 에서만 쓰고, 배포 빌드에는 들어가지 않습니다)
// 혼자서 합주방을 시험할 수 있게 '가짜 참여자' 노릇을 합니다.
//   1) 익명 계정으로 로그인해 방 코드로 참여 (Supabase 대시보드에서 익명 로그인을 켜야 함)
//   2) 실시간 합주(rtc/live.ts)와 같은 방식으로 연결해, 테이크 중 박자마다 "뚱" 소리를 보냄
//   3) 테이크가 끝나면 같은 소리를 WAV 트랙으로 올림 (song_start 포함) → 믹서 · 싱크 시험
// 앱 본체와 로그인 저장소를 따로 써서, 같은 브라우저의 다른 탭에서 띄워도 내 로그인을 건드리지 않습니다.
// ================================================================
import { createClient, type RealtimeChannel } from '@supabase/supabase-js';
import { CLOUD_ENABLED, SUPABASE_ANON_KEY, SUPABASE_URL } from '../config';
import { clamp, errText } from '../lib/util';
import { encodeWav } from '../lib/wav';
import { tuneOpus } from '../rtc/latency';
import type { RtcMsg } from '../rtc/talk';
import { bestClockSample } from '../session/align';
import type { Presence } from '../session/state';
import type { NewTrack, SessionRow } from '../types';

const RTC_CFG: RTCConfiguration = { iceServers: [{ urls: ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302'] }] };
/** 한 테이크에서 연주(녹음)하는 최대 길이(초) — WAV 가 50MB 를 넘지 않게 */
const MAX_SEC = 300;

const params = new URLSearchParams(location.search);
/** 봇 번호: bot.html?n=2 로 열면 두 번째 봇 (계정이 따로 생김) */
const botNo = clamp(parseInt(params.get('n') || '1', 10) || 1, 1, 9);
const NAME = '테스트 봇' + (botNo > 1 ? ' ' + botNo : '');
const INST = '삑삑이';

const $ = <T extends HTMLElement = HTMLElement>(id: string): T => document.getElementById(id) as T;
const num = (id: string): number => parseFloat($<HTMLInputElement>(id).value) || 0;
const checked = (id: string): boolean => $<HTMLInputElement>(id).checked;

function log(msg: string): void {
  const box = $('log');
  box.textContent += new Date().toLocaleTimeString('ko-KR', { hour12: false }) + '  ' + msg + '\n';
  box.scrollTop = box.scrollHeight;
}
const one = <T>(row: T | T[]): T => (Array.isArray(row) ? row[0] : row);
const q = <T>(p: PromiseLike<{ data: unknown; error: unknown }>): Promise<T> =>
  Promise.resolve(p).then((r) => {
    if (r.error) throw r.error;
    return r.data as T;
  });

const sb = createClient(SUPABASE_URL || 'http://localhost', SUPABASE_ANON_KEY || 'none', {
  auth: { storageKey: 'hapju-bot-' + botNo, persistSession: true, autoRefreshToken: true, detectSessionInUrl: false },
});

interface Peer {
  pc: RTCPeerConnection;
  cand: RTCIceCandidateInit[];
}
interface Take {
  take: number;
  /** 연주를 시작하는 오디오 시각 · 그때의 곡 시간(초) */
  tStart: number;
  songStart: number;
  /** 한 마디 소리 (끝날 때 이어 붙여 트랙을 만듦) */
  bar: Float32Array;
  src: AudioBufferSourceNode;
  timer: number;
}

const B = {
  uid: '',
  row: null as SessionRow | null,
  ch: null as RealtimeChannel | null,
  online: {} as Record<string, Presence[]>,
  clockOff: 0,
  handledTake: 0,
  status: '대기',
  ctx: null as AudioContext | null,
  out: null as GainNode | null,
  dest: null as MediaStreamAudioDestinationNode | null,
  idleGain: null as GainNode | null,
  peers: new Map<string, Peer>(),
  take: null as Take | null,
};

// ----- 소리 -----
/** "뚱" 한 번을 pcm 의 at 번째 샘플부터 더함 */
function blip(pcm: Float32Array, at: number, sr: number, accent: boolean): void {
  const f = accent ? 660 : 440,
    len = Math.min(Math.round(sr * 0.18), pcm.length - at);
  for (let i = 0; i < len; i++) {
    const t = i / sr;
    pcm[at + i] += 0.6 * Math.min(1, t / 0.004) * Math.exp(-t / 0.045) * Math.sin(2 * Math.PI * f * t);
  }
}
/** 한 마디: 박마다 한 번씩 (첫 박은 높은 음) */
function barPcm(bpm: number, beats: number, sr: number): Float32Array {
  const iv = 60 / bpm,
    pcm = new Float32Array(Math.max(1, Math.round(beats * iv * sr)));
  for (let i = 0; i < beats; i++) blip(pcm, Math.round(i * iv * sr), sr, i === 0);
  return pcm;
}
function loopSource(pcm: Float32Array, to: AudioNode): AudioBufferSourceNode {
  const ctx = B.ctx!,
    buf = ctx.createBuffer(1, pcm.length, ctx.sampleRate);
  buf.getChannelData(0).set(pcm);
  const src = ctx.createBufferSource();
  src.buffer = buf;
  src.loop = true;
  src.connect(to);
  return src;
}
/** 버튼을 누를 때 불러야 소리가 납니다 */
function audioInit(): AudioContext {
  if (!B.ctx) {
    const ctx = (B.ctx = new AudioContext());
    B.out = ctx.createGain();
    B.dest = ctx.createMediaStreamDestination();
    B.out.connect(B.dest);
    // 대기 중 확인용: 1초마다 한 번
    B.idleGain = ctx.createGain();
    B.idleGain.connect(B.out);
    const sec = new Float32Array(ctx.sampleRate);
    blip(sec, 0, ctx.sampleRate, false);
    loopSource(sec, B.idleGain).start();
    applyOptions();
  }
  if (B.ctx.state === 'suspended') B.ctx.resume();
  return B.ctx;
}
let monitoring = false;
function applyOptions(): void {
  if (!B.ctx || !B.out || !B.idleGain) return;
  B.idleGain.gain.value = checked('idle') && !B.take ? 1 : 0;
  if (checked('monitor') !== monitoring) {
    monitoring = !monitoring;
    if (monitoring) B.out.connect(B.ctx.destination);
    else B.out.disconnect(B.ctx.destination);
  }
}

// ----- 화면 -----
function render(): void {
  const r = B.row;
  $('join').hidden = !!r;
  $('leave').hidden = !r;
  $<HTMLInputElement>('code').disabled = !!r;
  if (!r) {
    $('state').textContent = '대기';
    return;
  }
  let live = 0;
  B.peers.forEach((p) => {
    if (p.pc.connectionState === 'connected') live++;
  });
  $('state').textContent =
    '방 ' + r.code + ' · ' + (r.vid ? '유튜브' : '메트로놈') + ' · ' + Math.round(r.bpm) + ' BPM ' + r.beats + '박 · 실시간 연결 ' + live + '명 · ' + B.status;
}
function setStatus(s: string): void {
  B.status = s;
  presenceTrack();
  render();
}
function presenceTrack(): void {
  if (!B.ch) return;
  const me: Presence = {
    name: NAME,
    inst: INST,
    mic: true,
    talk: false,
    status: B.status,
    live: true,
    ord: clamp(num('ord'), 1, 4),
    shift: num('shift'),
    lin: 1,
  };
  B.ch.track(me).catch(() => {});
}

// ----- 로그인 · 방 -----
async function signIn(): Promise<string> {
  const s = (await sb.auth.getSession()).data.session;
  if (s) return s.user.id;
  const r = await sb.auth.signInAnonymously({ options: { data: { name: NAME } } });
  if (r.error || !r.data.user) {
    if (/anonymous/i.test(errText(r.error)))
      throw new Error('익명 로그인이 꺼져 있습니다 — Supabase 대시보드 → Authentication → Sign In / Providers → "Allow anonymous sign-ins" 를 켜세요.');
    throw r.error || new Error('로그인 실패');
  }
  return r.data.user.id;
}
async function syncClock(): Promise<void> {
  const samples: { rtt: number; off: number }[] = [];
  for (let i = 0; i < 6; i++) {
    const t0 = Date.now();
    try {
      const s = await q<number>(sb.rpc('server_now'));
      const t1 = Date.now();
      samples.push({ rtt: t1 - t0, off: Number(s) - (t0 + t1) / 2 });
    } catch {}
  }
  const best = bestClockSample(samples);
  if (best) B.clockOff = best.off;
  log(best ? '서버 시계 맞춤 (차이 ' + Math.round(best.off) + 'ms · 왕복 ' + best.rtt + 'ms)' : '서버 시계를 맞추지 못했습니다');
}

async function join(): Promise<void> {
  const code = $<HTMLInputElement>('code').value.trim().toUpperCase();
  if (!/^[0-9A-Z]{6}$/.test(code)) return log('방 코드는 6자리예요.');
  if (!CLOUD_ENABLED) return log('.env.local 에 Supabase 설정이 없습니다.');
  audioInit();
  $<HTMLButtonElement>('join').disabled = true;
  try {
    B.uid = await signIn();
    const row = one(await q<SessionRow | SessionRow[]>(sb.rpc('join_session', { p_code: code })));
    await q(sb.from('session_members').update({ name: NAME, instrument: INST }).eq('session_id', row.id).eq('user_id', B.uid));
    B.row = row;
    B.handledTake = row.take;
    B.status = '마이크 준비';
    log('방 ' + row.code + ' 에 들어갔습니다 (' + NAME + ').');
    subscribe(row.id);
    await syncClock();
  } catch (e) {
    log('참여 실패: ' + errText(e));
  }
  $<HTMLButtonElement>('join').disabled = false;
  render();
}
async function leave(gone?: boolean): Promise<void> {
  const row = B.row;
  if (!row) return;
  takeEnd(false);
  [...B.peers.keys()].forEach(peerClose);
  if (B.ch) await sb.removeChannel(B.ch).catch(() => {});
  B.ch = null;
  B.row = null;
  B.online = {};
  // 참여자 목록에서도 빠짐 (올린 트랙은 남음)
  if (!gone) await q(sb.from('session_members').delete().eq('session_id', row.id).eq('user_id', B.uid)).catch(() => {});
  log(gone ? '방이 삭제되었습니다.' : '방에서 나왔습니다.');
  render();
}

function subscribe(sid: string): void {
  let first = true;
  B.ch = sb
    .channel('room-' + sid, { config: { presence: { key: B.uid }, broadcast: { self: false } } })
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'sessions', filter: 'id=eq.' + sid }, (p) => onRow(p.new as SessionRow))
    .on('postgres_changes', { event: 'DELETE', schema: 'public', table: 'sessions' }, (p) => {
      if (p.old && p.old.id === sid) leave(true);
    })
    .on('broadcast', { event: 'take' }, (m) => onTake(m.payload.take, m.payload.start_at))
    .on('broadcast', { event: 'stop' }, () => onStop())
    .on('broadcast', { event: 'live' }, (m) => {
      onLiveRtc(m.payload as RtcMsg);
    })
    .on('presence', { event: 'sync' }, () => {
      if (!B.ch) return;
      B.online = B.ch.presenceState() as unknown as Record<string, Presence[]>;
      liveSync();
    })
    .subscribe((st) => {
      if (st !== 'SUBSCRIBED' || !B.row || B.row.id !== sid) return;
      presenceTrack();
      if (!first)
        q<SessionRow | null>(sb.from('sessions').select('*').eq('id', sid).maybeSingle())
          .then((row) => (row ? onRow(row) : leave(true)))
          .catch(() => {});
      first = false;
    });
}
function onRow(row: SessionRow): void {
  const prev = B.row;
  if (!prev || row.id !== prev.id) return;
  B.row = row;
  if (prev.bpm !== row.bpm || prev.beats !== row.beats || prev.vid !== row.vid) log('방 설정이 바뀜: ' + Math.round(row.bpm) + ' BPM ' + row.beats + '박');
  if (row.state === 'recording' && row.take > B.handledTake && row.start_at) onTake(row.take, row.start_at);
  if (row.state === 'lobby' && prev.state === 'recording') onStop();
  render();
}

// ----- 테이크 -----
function onTake(take: number, startAt: string | null | undefined): void {
  const row = B.row,
    ctx = B.ctx;
  if (!row || !ctx || !(take > B.handledTake)) return;
  B.handledTake = take;
  takeEnd(false);
  const shift = num('shift') / 1000,
    sloppy = num('sloppy') / 1000;
  // 사람과 같은 계산: 서버가 정한 시각(+ 늦게 시작)에 카운트 첫 박, 한 마디 센 뒤 연주 시작
  const lead = (Date.parse(startAt || '') - B.clockOff - Date.now()) / 1000 + shift;
  if (!(lead >= 0.25)) return log('시작 신호가 늦게 도착해 테이크 ' + take + '는 건너뜁니다.');
  const iv = 60 / row.bpm,
    tStart = ctx.currentTime + lead + row.beats * iv + sloppy,
    bar = barPcm(row.bpm, row.beats, ctx.sampleRate),
    src = loopSource(bar, B.out!);
  src.start(tStart);
  B.take = {
    take,
    tStart,
    // 방의 곡 시간으로: 유튜브 방은 시작 위치부터, 메트로놈 방은 0초부터
    songStart: (row.vid ? row.start_sec : 0) + sloppy,
    bar,
    src,
    timer: window.setTimeout(() => onStop(), (tStart - ctx.currentTime + MAX_SEC) * 1000),
  };
  applyOptions();
  setStatus('녹음 중');
  log('테이크 ' + take + ' — ' + lead.toFixed(1) + '초 뒤 카운트, ' + (lead + row.beats * iv + sloppy).toFixed(1) + '초 뒤 연주 시작');
}
function onStop(): void {
  takeEnd(checked('upload'));
}
/** 연주를 멈추고, save 면 지금까지 연주한 만큼을 트랙으로 올림 */
function takeEnd(save: boolean): void {
  const t = B.take,
    ctx = B.ctx,
    row = B.row;
  if (!t || !ctx) return;
  B.take = null;
  clearTimeout(t.timer);
  try {
    t.src.stop();
  } catch {}
  applyOptions();
  const sr = ctx.sampleRate,
    n = Math.floor(clamp(ctx.currentTime - t.tStart, 0, MAX_SEC) * sr);
  if (!save || !row || n < sr) {
    if (row) setStatus('마이크 준비');
    if (save) log('테이크 ' + t.take + ' — 연주가 1초도 안 돼 올리지 않았습니다.');
    return;
  }
  const pcm = new Float32Array(n);
  for (let o = 0; o < n; o += t.bar.length) pcm.set(o + t.bar.length <= n ? t.bar : t.bar.subarray(0, n - o), o);
  upload(row, t, pcm, sr).catch((e) => {
    log('업로드 실패: ' + errText(e));
    setStatus('업로드 실패');
  });
}
async function upload(row: SessionRow, t: Take, pcm: Float32Array, sr: number): Promise<void> {
  setStatus('업로드 중');
  const id = crypto.randomUUID(),
    blob = encodeWav(pcm, sr);
  const track: NewTrack = {
    id,
    session_id: row.id,
    take: t.take,
    name: NAME,
    instrument: INST,
    duration: pcm.length / sr,
    sample_rate: sr,
    song_start: t.songStart,
    path: row.id + '/' + B.uid + '/' + id + '.wav',
  };
  await q(sb.storage.from('recordings').upload(track.path, blob, { contentType: 'audio/wav', upsert: true }));
  await q(sb.from('tracks').insert(track));
  log('테이크 ' + t.take + ' 트랙을 올렸습니다 (' + track.duration.toFixed(1) + '초 · ' + (blob.size / 1048576).toFixed(1) + 'MB).');
  if (B.row) setStatus('업로드 완료');
}

// ----- 실시간 합주 연결 (rtc/live.ts 와 같은 약속: 아이디가 작은 쪽이 먼저 제안) -----
const send = (to: string, msg: Omit<RtcMsg, 'from' | 'to'>): void => {
  if (B.ch) B.ch.send({ type: 'broadcast', event: 'live', payload: Object.assign({ from: B.uid, to }, msg) });
};
const micTrack = (): MediaStreamTrack | null => (B.dest && B.dest.stream.getAudioTracks()[0]) || null;

function peerClose(id: string): void {
  const p = B.peers.get(id);
  if (!p) return;
  B.peers.delete(id);
  try {
    p.pc.close();
  } catch {}
}
function peerMake(id: string): Peer {
  peerClose(id);
  const pc = new RTCPeerConnection(RTC_CFG),
    p: Peer = { pc, cand: [] };
  B.peers.set(id, p);
  pc.onicecandidate = (e) => {
    if (e.candidate) send(id, { type: 'cand', cand: e.candidate.toJSON() });
  };
  pc.onconnectionstatechange = () => {
    if (B.peers.get(id) !== p) return;
    log('실시간 연결 ' + id.slice(0, 8) + ': ' + pc.connectionState);
    if (pc.connectionState === 'failed') {
      peerClose(id);
      setTimeout(liveSync, 2000);
    }
    render();
  };
  return p;
}
function liveSync(): void {
  if (!B.row) return;
  const want = new Set<string>();
  Object.keys(B.online).forEach((id) => {
    if (id !== B.uid && (B.online[id] || []).some((m) => m.live)) want.add(id);
  });
  [...B.peers.keys()].forEach((id) => {
    if (!want.has(id)) peerClose(id);
  });
  want.forEach((id) => {
    if (B.peers.has(id) || !(B.uid < id)) return;
    const p = peerMake(id);
    const tx = p.pc.addTransceiver('audio', { direction: 'sendrecv' });
    tx.sender
      .replaceTrack(micTrack())
      .then(() => p.pc.createOffer())
      .then((o) => p.pc.setLocalDescription(o))
      .then(() => send(id, { type: 'offer', sdp: tuneOpus(p.pc.localDescription!.sdp) }))
      .catch(() => peerClose(id));
  });
  render();
}
async function onLiveRtc(m: RtcMsg | null): Promise<void> {
  if (!m || m.to !== B.uid) return;
  try {
    if (m.type === 'offer') {
      const p = peerMake(m.from);
      await p.pc.setRemoteDescription({ type: 'offer', sdp: m.sdp });
      const tx = p.pc.getTransceivers()[0];
      if (tx) {
        tx.direction = 'sendrecv';
        await tx.sender.replaceTrack(micTrack());
      }
      await p.pc.setLocalDescription(await p.pc.createAnswer());
      send(m.from, { type: 'answer', sdp: tuneOpus(p.pc.localDescription!.sdp) });
      return;
    }
    const p = B.peers.get(m.from);
    if (!p) return;
    if (m.type === 'answer') {
      await p.pc.setRemoteDescription({ type: 'answer', sdp: m.sdp });
      for (const c of p.cand.splice(0)) await p.pc.addIceCandidate(c).catch(() => {});
    } else if (m.type === 'cand' && m.cand) {
      if (p.pc.remoteDescription) await p.pc.addIceCandidate(m.cand).catch(() => {});
      else p.cand.push(m.cand);
    }
  } catch (e) {
    log('실시간 연결 오류: ' + errText(e));
  }
}

// ----- 시작 -----
document.title = NAME;
$<HTMLInputElement>('code').value = (params.get('room') || '').trim().toUpperCase();
$('join').addEventListener('click', () => {
  join();
});
$('leave').addEventListener('click', () => {
  leave();
});
['idle', 'monitor'].forEach((id) => $(id).addEventListener('change', applyOptions));
['ord', 'shift'].forEach((id) => $(id).addEventListener('change', presenceTrack));
// 2분마다 서버 시계 다시 맞추기 (연주 중에는 건너뜀)
setInterval(() => {
  if (B.row && !B.take) syncClock();
}, 120000);
render();
log(NAME + ' 준비됨 — 방 코드를 넣고 [봇 들여보내기]를 누르세요. (버튼을 눌러야 소리를 낼 수 있어요)');
