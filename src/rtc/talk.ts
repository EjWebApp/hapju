// ----- 대화(토크백): 테이크 사이에 서로 말하고 듣기 (WebRTC, 1:1 연결을 사람 수만큼) -----
// 지연이 있어 연주용이 아니라 대화용. 카운트·녹음·합주 재생 중에는 자동으로 잠시 꺼집니다.
import { $ } from '../lib/dom';
import { errText } from '../lib/util';
import { tpPlaying } from '../player/transport';
import { listMics } from '../session/mic';
import { myId, presenceTrack, R, S, sessMsg, T, type Peer } from '../session/state';
import { cnt } from '../state';
import { log } from '../ui/status';

const RTC_CFG: RTCConfiguration = { iceServers: [{ urls: ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302'] }] };

/** 실시간 채널로 주고받는 연결 신호 */
export interface RtcMsg {
  from: string;
  to: string;
  type: 'offer' | 'answer' | 'cand';
  sdp?: string;
  cand?: RTCIceCandidateInit;
}

function rtcSend(to: string, msg: Omit<RtcMsg, 'from' | 'to'>): void {
  if (S.ch) S.ch.send({ type: 'broadcast', event: 'rtc', payload: Object.assign({ from: myId(), to }, msg) });
}
function peerClose(id: string): void {
  const p = T.peers.get(id);
  if (!p) return;
  T.peers.delete(id);
  try {
    p.pc.close();
  } catch {}
  if (p.el) {
    p.el.srcObject = null;
    p.el.remove();
  }
}
function peerMake(id: string): Peer {
  peerClose(id);
  const pc = new RTCPeerConnection(RTC_CFG),
    p: Peer = { pc, el: null, cand: [] };
  T.peers.set(id, p);
  const stream = T.stream!;
  stream.getTracks().forEach((t) => pc.addTrack(t, stream));
  pc.onicecandidate = (e) => {
    if (e.candidate) rtcSend(id, { type: 'cand', cand: e.candidate.toJSON ? e.candidate.toJSON() : e.candidate });
  };
  pc.ontrack = (e) => {
    if (!p.el) {
      p.el = document.createElement('audio');
      p.el.autoplay = true;
      p.el.style.display = 'none';
      document.body.appendChild(p.el);
    }
    p.el.srcObject = e.streams[0];
    p.el.muted = T.hold;
    p.el.play().catch(() => {});
  };
  pc.onconnectionstatechange = () => {
    if (T.peers.get(id) !== p) return;
    if (pc.connectionState === 'failed') {
      peerClose(id);
      setTimeout(talkSync, 2000);
      sessMsg('대화 연결이 끊겨 다시 시도합니다 (일부 네트워크에서는 연결이 안 될 수 있어요).');
    }
    renderTalk();
  };
  return p;
}

/** 대화를 켠 사람들과 연결을 맞춥니다. 아이디가 작은 쪽이 먼저 연결을 제안 */
export function talkSync(): void {
  if (!T.on || !S.sid) return;
  const me = myId()!,
    want = new Set<string>();
  Object.keys(S.online).forEach((id) => {
    if (id !== me && (S.online[id] || []).some((m) => m.talk)) want.add(id);
  });
  [...T.peers.keys()].forEach((id) => {
    if (!want.has(id)) peerClose(id);
  });
  want.forEach((id) => {
    if (T.peers.has(id) || !(me < id)) return;
    const p = peerMake(id);
    p.pc
      .createOffer()
      .then((o) => p.pc.setLocalDescription(o))
      .then(() => rtcSend(id, { type: 'offer', sdp: p.pc.localDescription!.sdp }))
      .catch(() => peerClose(id));
  });
  renderTalk();
}

/** 상대가 보낸 연결 신호 처리 */
export async function onRtc(m: RtcMsg | null): Promise<void> {
  if (!m || m.to !== myId() || !T.on || !T.stream) return;
  try {
    if (m.type === 'offer') {
      const p = peerMake(m.from);
      await p.pc.setRemoteDescription({ type: 'offer', sdp: m.sdp });
      await p.pc.setLocalDescription(await p.pc.createAnswer());
      rtcSend(m.from, { type: 'answer', sdp: p.pc.localDescription!.sdp });
      return;
    }
    const p = T.peers.get(m.from);
    if (!p) return;
    if (m.type === 'answer') {
      await p.pc.setRemoteDescription({ type: 'answer', sdp: m.sdp });
      for (const c of p.cand.splice(0)) await p.pc.addIceCandidate(c).catch(() => {});
    } else if (m.type === 'cand' && m.cand) {
      if (p.pc.remoteDescription) await p.pc.addIceCandidate(m.cand).catch(() => {});
      else p.cand.push(m.cand);
    }
  } catch (e) {
    log('rtc ' + errText(e));
  }
}

function renderTalk(): void {
  const n = [...T.peers.values()].filter((p) => p.pc.connectionState === 'connected').length;
  $('talkState').textContent = !T.on ? '' : T.hold ? '연주 중 — 대화 잠시 꺼짐' : n ? n + '명과 연결됨' : '상대가 [대화 켜기]를 누르면 연결돼요';
}

export async function talkOn(): Promise<void> {
  if (!window.RTCPeerConnection || !navigator.mediaDevices) throw new Error('이 브라우저는 대화를 지원하지 않습니다');
  // 대화용 마이크: 녹음용과 달리 에코 제거·잡음 제거를 켬
  T.stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true } });
  T.on = true;
  talkHoldSet(T.hold);
  presenceTrack();
  talkSync();
  listMics();
}
export function talkOff(): void {
  if (!T.on && !T.stream) return;
  T.on = false;
  [...T.peers.keys()].forEach(peerClose);
  try {
    if (T.stream) T.stream.getTracks().forEach((t) => t.stop());
  } catch {}
  T.stream = null;
  presenceTrack();
  renderTalk();
}
function talkHoldSet(h: boolean): void {
  T.hold = h;
  if (T.stream)
    T.stream.getAudioTracks().forEach((t) => {
      t.enabled = !h;
    });
  T.peers.forEach((p) => {
    if (p.el) p.el.muted = h;
  });
  renderTalk();
}

export function initTalk(): void {
  // 카운트·녹음·합주 재생 중에는 대화를 잠시 끕니다.
  setInterval(function () {
    if (!T.on) return;
    const h = cnt.counting || !!R.rec || !!(S.row && S.row.state === 'recording' && tpPlaying());
    if (h !== T.hold) talkHoldSet(h);
  }, 250);
}
