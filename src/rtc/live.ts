// ----- 실시간 합주: 테이크 중에도 서로의 연주를 듣기 (WebRTC, 지연을 최대한 줄인 설정) -----
// 대화(talk.ts)와 달리 악기 마이크를 가공 없이 보내고, 연주 중에도 끄지 않습니다.
// 지연은 없앨 수 없어서, '연주 순서'가 뒤인 사람의 반주를 그만큼 늦게 틀어 앞사람을 박자에 맞게 듣게 합니다 (latency.ts).
import { $, $input, $select } from '../lib/dom';
import { clamp, errText } from '../lib/util';
import { au, audio } from '../player/audio';
import { tpPlaying } from '../player/transport';
import { L, myId, presenceTrack, R, S, sessMsg, type LivePeer, type Presence } from '../session/state';
import { cnt } from '../state';
import { log } from '../ui/status';
import { chainShift, lateMs, oneWayMs, slackMs, tuneOpus, type PeerTiming } from './latency';
import type { RtcMsg } from './talk';

const RTC_CFG: RTCConfiguration = { iceServers: [{ urls: ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302'] }] };
const KEY = 'hapju-live';
type Receiver = RTCRtpReceiver & { jitterBufferTarget?: number | null; playoutDelayHint?: number | null };

const send = (to: string, msg: Omit<RtcMsg, 'from' | 'to'>): void => {
  if (S.ch) S.ch.send({ type: 'broadcast', event: 'live', payload: Object.assign({ from: myId(), to }, msg) });
};
const micTrack = (): MediaStreamTrack | null => (R.stream && R.stream.getAudioTracks()[0]) || null;
const presenceOf = (id: string): Presence | undefined => (S.online[id] || [])[0];
const nameOf = (id: string): string => {
  const p = presenceOf(id),
    m = S.members.find((x) => x.user_id === id);
  return (p && p.name) || (m && m.name) || '참여자';
};

function peerClose(id: string): void {
  const p = L.peers.get(id);
  if (!p) return;
  L.peers.delete(id);
  try {
    p.pc.close();
  } catch {}
  if (p.el) {
    p.el.srcObject = null;
    p.el.remove();
  }
}
/** 받는 쪽 버퍼를 ms 만큼 유지 (0 = 가능한 한 짧게) */
function setBuffer(p: LivePeer, ms: number): void {
  const r = p.pc.getReceivers()[0] as Receiver | undefined;
  if (!r) return;
  try {
    if (r.jitterBufferTarget !== undefined) r.jitterBufferTarget = ms;
    else r.playoutDelayHint = ms / 1000; // 예전 브라우저
  } catch {}
}
function peerMake(id: string): LivePeer {
  peerClose(id);
  const pc = new RTCPeerConnection(RTC_CFG),
    p: LivePeer = { pc, el: null, cand: [], rtt: -1, jb: -1, d: -1, jbPrev: null };
  L.peers.set(id, p);
  pc.onicecandidate = (e) => {
    if (e.candidate) send(id, { type: 'cand', cand: e.candidate.toJSON ? e.candidate.toJSON() : e.candidate });
  };
  pc.ontrack = (e) => {
    if (!p.el) {
      p.el = document.createElement('audio');
      p.el.autoplay = true;
      p.el.style.display = 'none';
      document.body.appendChild(p.el);
    }
    p.el.srcObject = new MediaStream([e.track]);
    p.el.volume = L.vol;
    p.el.play().catch(() => {});
    setBuffer(p, 0);
  };
  pc.onconnectionstatechange = () => {
    if (L.peers.get(id) !== p) return;
    if (pc.connectionState === 'connected') {
      // 음악용 비트레이트 · 다른 트래픽보다 먼저 보내기
      const s = pc.getSenders()[0];
      try {
        const prm = s.getParameters();
        if (prm.encodings && prm.encodings[0]) {
          Object.assign(prm.encodings[0], { maxBitrate: 128000, priority: 'high', networkPriority: 'high' });
          s.setParameters(prm).catch(() => {});
        }
      } catch {}
    } else if (pc.connectionState === 'failed') {
      peerClose(id);
      setTimeout(liveSync, 2000);
      sessMsg('실시간 연결이 끊겨 다시 시도합니다 (일부 네트워크에서는 연결이 안 될 수 있어요).');
    }
    render();
  };
  return p;
}

/** 실시간 합주를 켠 사람들과 연결을 맞춥니다. 아이디가 작은 쪽이 먼저 연결을 제안 */
export function liveSync(): void {
  if (!L.on || !S.sid) return;
  const me = myId()!,
    want = new Set<string>();
  Object.keys(S.online).forEach((id) => {
    if (id !== me && (S.online[id] || []).some((m) => m.live)) want.add(id);
  });
  [...L.peers.keys()].forEach((id) => {
    if (!want.has(id)) peerClose(id);
  });
  want.forEach((id) => {
    if (L.peers.has(id) || !(me < id)) return;
    const p = peerMake(id);
    // 마이크가 없어도 듣기는 하도록 항상 주고받는 통로를 엽니다 (마이크는 나중에 끼워 넣음)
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

/** 상대가 보낸 연결 신호 처리 */
export async function onLiveRtc(m: RtcMsg | null): Promise<void> {
  if (!m || m.to !== myId() || !L.on) return;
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
    const p = L.peers.get(m.from);
    if (!p) return;
    if (m.type === 'answer') {
      await p.pc.setRemoteDescription({ type: 'answer', sdp: m.sdp });
      for (const c of p.cand.splice(0)) await p.pc.addIceCandidate(c).catch(() => {});
    } else if (m.type === 'cand' && m.cand) {
      if (p.pc.remoteDescription) await p.pc.addIceCandidate(m.cand).catch(() => {});
      else p.cand.push(m.cand);
    }
  } catch (e) {
    log('live ' + errText(e));
  }
}

// ----- 지연 측정 -----
function captureMs(): number {
  let l = 0;
  try {
    l = Number((micTrack()!.getSettings() as MediaTrackSettings & { latency?: number }).latency) || 0;
  } catch {}
  return Math.round(l * 1000) || 10;
}
function outputMs(): number {
  const c = au.ctx;
  return (c && Math.round(((c.baseLatency || 0) + (c.outputLatency || 0)) * 1000)) || 20;
}
async function measure(p: LivePeer, id: string): Promise<void> {
  let rtt = -1,
    jd = -1,
    jn = 0;
  const st = await p.pc.getStats();
  st.forEach((r) => {
    if (r.type === 'candidate-pair' && r.nominated && r.state === 'succeeded' && r.currentRoundTripTime != null) rtt = r.currentRoundTripTime * 1000;
    if (r.type === 'inbound-rtp' && r.kind === 'audio' && r.jitterBufferDelay != null) {
      jd = r.jitterBufferDelay;
      jn = r.jitterBufferEmittedCount || 0;
    }
  });
  if (rtt >= 0) p.rtt = p.rtt < 0 ? rtt : p.rtt * 0.7 + rtt * 0.3;
  if (jd >= 0) {
    if (p.jbPrev && jn > p.jbPrev.n) {
      const jb = ((jd - p.jbPrev.d) / (jn - p.jbPrev.n)) * 1000;
      p.jb = p.jb < 0 ? jb : p.jb * 0.7 + jb * 0.3;
    }
    p.jbPrev = { d: jd, n: jn };
  }
  const pr = presenceOf(id);
  if (p.rtt >= 0 && p.jb >= 0) p.d = oneWayMs({ capture: (pr && pr.lin) || 10, rtt: p.rtt, jitter: p.jb, output: outputMs() });
}
const timingOf = (id: string, p: LivePeer): PeerTiming => {
  const pr = presenceOf(id);
  return { ord: (pr && pr.ord) || 1, shift: (pr && pr.shift) || 0, d: p.d };
};

/** 테이크를 시작할 때 내 카운트·반주를 늦출 시간(초) */
export const liveShiftSec = (): number => (L.on ? L.shift / 1000 : 0);

async function tick(): Promise<void> {
  if (!L.on || !S.sid) return;
  const taking = cnt.counting || !!R.rec || !!(S.row && S.row.state === 'recording' && tpPlaying());
  // 마이크를 켜고 끄면 보내는 소리도 바꿈
  const mic = micTrack();
  L.peers.forEach((p) => {
    const s = p.pc.getSenders()[0];
    if (s && s.track !== mic && p.pc.signalingState === 'stable') s.replaceTrack(mic).catch(() => {});
  });
  if (taking !== L.taking) {
    L.taking = taking;
    // 연주 중: 내 반주보다 이르게 도착하는 앞사람 소리는 그만큼 붙잡아 두었다가 틉니다. 끝나면 다시 최소로.
    L.peers.forEach((p, id) => {
      const slack = taking && p.jb >= 0 ? slackMs(L.auto, timingOf(id, p)) : 0;
      setBuffer(p, slack > 5 ? clamp(Math.round(p.jb + slack), 0, 4000) : 0);
    });
  }
  if (!taking) {
    // 연주 중에는 값을 고정 (버퍼를 일부러 늘린 상태라 측정이 달라짐)
    for (const [id, p] of L.peers) {
      if (p.pc.connectionState === 'connected') await measure(p, id).catch(() => {});
    }
    const peers = [...L.peers].map(([id, p]) => timingOf(id, p));
    L.auto = Math.round(chainShift(L.ord, peers));
    const shift = clamp(L.auto + L.trim, -500, 3000),
      lin = mic ? captureMs() : 0;
    if ((Math.abs(shift - L.shift) >= 3 || lin !== L.lin) && Date.now() - L.pubT > 2000) {
      L.shift = shift;
      L.lin = lin;
      L.pubT = Date.now();
      presenceTrack();
    }
  }
  render();
}

function render(): void {
  $('liveBtn').textContent = L.on ? '🎧 실시간 합주 끄기' : '🎧 실시간 합주 켜기';
  $('liveOpts').hidden = !L.on;
  const out = $('liveState');
  if (!L.on) {
    out.textContent = '';
    return;
  }
  const lines: string[] = [];
  let worst = 0;
  L.peers.forEach((p, id) => {
    if (p.pc.connectionState !== 'connected') return lines.push(nameOf(id) + ' — 연결 중…');
    if (p.d < 0) return lines.push(nameOf(id) + ' — 지연 재는 중…');
    const late = Math.round(lateMs(L.shift, timingOf(id, p)));
    worst = Math.max(worst, late);
    lines.push(
      nameOf(id) +
        ' → 나 약 ' +
        Math.round(p.d) +
        'ms (망 ' +
        Math.round(p.rtt / 2) +
        ' · 버퍼 ' +
        Math.round(p.jb) +
        ') · ' +
        (late <= 5 ? '박자에 맞게 들림' : late + 'ms 늦게 들림'),
    );
  });
  if (!lines.length) lines.push('상대가 [실시간 합주 켜기]를 누르면 연결돼요.');
  if (L.shift) lines.push('내 반주를 ' + L.shift + 'ms 늦게 시작');
  if (!micTrack()) lines.push('마이크가 꺼져 있어 듣기만 합니다.');
  if (worst > 45 && L.ord === 1) lines.push('지연이 커요 — 한 사람이 순서를 2로 바꾸면 그 사람은 앞사람을 박자에 맞게 들어요.');
  out.textContent = lines.join('\n');
}

export function liveOn(): void {
  if (!window.RTCPeerConnection) return sessMsg('이 브라우저는 실시간 합주를 지원하지 않습니다.');
  audio();
  L.on = true;
  L.lin = micTrack() ? captureMs() : 0;
  L.shift = clamp(L.trim, -500, 3000);
  L.auto = 0;
  presenceTrack();
  liveSync();
  sessMsg('실시간 합주 켬 — 꼭 유선 헤드폰을 쓰세요 (스피커는 소리가 되돌아가고, 블루투스는 0.2초쯤 늦어요).');
}
export function liveOff(): void {
  if (!L.on) return;
  L.on = false;
  L.taking = false;
  L.shift = L.auto = 0;
  [...L.peers.keys()].forEach(peerClose);
  presenceTrack();
  render();
}

function persist(): void {
  try {
    localStorage.setItem(KEY, JSON.stringify({ trim: L.trim, vol: L.vol }));
  } catch {}
}

export function initLive(): void {
  try {
    const s = JSON.parse(localStorage.getItem(KEY) || 'null');
    if (s) {
      L.trim = clamp(+s.trim || 0, -500, 500);
      L.vol = clamp(Number.isFinite(+s.vol) ? +s.vol : 1, 0, 1);
    }
  } catch {}
  const trim = $input('liveTrim'),
    vol = $input('liveVol'),
    ord = $select('liveOrd');
  trim.value = String(L.trim);
  vol.value = String(L.vol);
  $('liveBtn').addEventListener('click', () => {
    if (L.on) liveOff();
    else liveOn();
    render();
  });
  ord.addEventListener('change', () => {
    L.ord = clamp(parseInt(ord.value, 10) || 1, 1, 4);
    L.pubT = 0;
    presenceTrack();
  });
  trim.addEventListener('change', () => {
    L.trim = clamp(parseFloat(trim.value) || 0, -500, 500);
    trim.value = String(L.trim);
    L.pubT = 0;
    persist();
  });
  vol.addEventListener('input', () => {
    L.vol = clamp(parseFloat(vol.value), 0, 1);
    L.peers.forEach((p) => {
      if (p.el) p.el.volume = L.vol;
    });
    persist();
  });
  setInterval(() => {
    tick().catch(() => {});
  }, 1000);
  render();
}
