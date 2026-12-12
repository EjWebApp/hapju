// ================================================================
// 합주방: 같은 순간에 카운트인 → 각자 녹음 → 트랙 믹서
// 1) 방장이 [모두 함께 시작]을 누르면 서버 시계 기준 '지금 + 4초'에 모든 사람이 동시에 카운트인 → 영상 재생 (메트로놈 방은 메트로놈)
// 2) 각자 자기 마이크를 녹음 (헤드폰 필수. [실시간 합주]를 켜면 서로의 연주도 들림 — rtc/live.ts)
// 3) 끝나면 WAV를 올리고, 녹음 첫 샘플이 영상의 몇 초인지(song_start)를 함께 저장
// 4) 믹서는 영상 재생 위치에 맞춰 모든 트랙을 함께 들려줌 (볼륨/음소거/솔로/싱크 ms)
// ================================================================
import type { RealtimeChannel } from '@supabase/supabase-js';
import { userName } from '../cloud/client';
import { cloud } from '../cloud/state';
import { $, $input } from '../lib/dom';
import type { MemberRow, NewTrack, SessionRow, TrackRow } from '../types';
import type { Chunk } from './align';

/** 실시간 채널에 올리는 내 상태 */
export interface Presence {
  name?: string;
  inst?: string;
  mic?: boolean;
  talk?: boolean;
  status?: string;
  /** 실시간 합주: 켬 · 연주 순서 · 반주를 늦춘 양(ms) · 마이크 입력 지연(ms) */
  live?: boolean;
  ord?: number;
  shift?: number;
  lin?: number;
}
/** 진행 중인 녹음 */
export interface Recording {
  take: number;
  chunks: Chunk[];
  /** 카운트 첫 박 / 영상이 시작하는 박의 AudioContext 시간 */
  t0: number | null;
  tDown: number | null;
  sr: number;
  /** (AudioContext 시간, 영상 시간) 짝 */
  vt: [number, number][];
  played: boolean;
  playAt: number;
  stopping: boolean;
  /** 소리 출력 + 입력 지연(초) */
  lat: number;
  /** 메트로놈으로 녹음했는지 · 재생을 시작한 곡 시간(초) */
  metro: boolean;
  start: number;
}
export interface Peer {
  pc: RTCPeerConnection;
  el: HTMLAudioElement | null;
  cand: RTCIceCandidateInit[];
}

/** 실시간 합주로 연결된 상대 */
export interface LivePeer {
  pc: RTCPeerConnection;
  el: HTMLAudioElement | null;
  cand: RTCIceCandidateInit[];
  /** 네트워크 왕복(ms) · 지터 버퍼(ms) · 상대 → 나 지연(ms). 아직 모르면 음수 */
  rtt: number;
  jb: number;
  d: number;
  jbPrev: { d: number; n: number } | null;
}

/** 방 */
export const S = {
  sid: null as string | null,
  row: null as SessionRow | null,
  ch: null as RealtimeChannel | null,
  // 서버 시계와의 차이(ms) · 측정 왕복 시간 · 측정한 때
  clockOff: 0,
  clockRtt: -1,
  clockT: 0,
  clockTimer: 0,
  members: [] as MemberRow[],
  online: {} as Record<string, Presence[]>,
  tracks: [] as TrackRow[],
  handledTake: 0,
  isHost: false,
  status: '대기',
  pendingUpload: null as { blob: Blob; row: NewTrack } | null,
  armed: null as string | null,
  rooms: [] as SessionRow[],
  /** 로그인하면 들어갈 방 코드 */
  wantCode: '',
};

/** 녹음 (마이크) */
export const R = {
  mod: false,
  stream: null as MediaStream | null,
  src: null as MediaStreamAudioSourceNode | null,
  node: null as AudioWorkletNode | null,
  sink: null as GainNode | null,
  an: null as AnalyserNode | null,
  raf: 0,
  rec: null as Recording | null,
  vtTimer: 0,
};

/** 트랙 믹서 */
export const M = {
  on: false,
  /** 사용자가 직접 켜고 끈 적이 있는지 (없으면 트랙이 생길 때 자동으로 켬) */
  userSet: false,
  buf: new Map<string, AudioBuffer>(),
  loading: new Set<string>(),
  gains: new Map<string, GainNode>(),
  srcs: [] as AudioBufferSourceNode[],
  running: false,
  vt0: 0,
  ct0: 0,
  sig: '',
  bad: 0,
  master: null as GainNode | null,
  solo: new Set<string>(),
  saveT: {} as Record<string, number>,
};

/** 대화(토크백) */
export const T = {
  on: false,
  stream: null as MediaStream | null,
  peers: new Map<string, Peer>(),
  /** 연주 중이라 잠시 꺼 둠 */
  hold: false,
};

/** 실시간 합주 (테이크 중에도 서로의 연주를 들음) */
export const L = {
  on: false,
  peers: new Map<string, LivePeer>(),
  /** 연주 순서: 숫자가 작은 사람이 먼저(리드). 같으면 서로 지연만큼 늦게 들림 */
  ord: 1,
  /** 내 반주를 늦추는 양(ms) — 다른 사람에게 알린 값 */
  shift: 0,
  /** 앞사람들을 맞게 듣기 위해 필요한 양(ms, 손 보정 제외) */
  auto: 0,
  /** 손 보정(ms) */
  trim: 0,
  vol: 1,
  /** 내 마이크 입력 지연(ms) */
  lin: 0,
  pubT: 0,
  taking: false,
};

export const myId = (): string | null => cloud.user && cloud.user.id;

export const sessMsg = (msg?: string): void => {
  $('sessMsg').textContent = msg || '';
};

export function presenceTrack(): void {
  if (!S.ch || !cloud.user) return;
  const me: Presence = { name: userName(cloud.user), inst: $input('sessInst').value.trim(), mic: !!R.node, talk: T.on, status: S.status };
  if (L.on) Object.assign(me, { live: true, ord: L.ord, shift: L.shift, lin: L.lin });
  S.ch.track(me).catch(() => {});
}
export function setMyStatus(s: string): void {
  S.status = s;
  presenceTrack();
}
