// 실시간 합주의 지연 계산 (순수 함수 — tests/latency.test.ts)
//
// 내 소리가 상대 귀에 닿기까지 d ms 걸린다면, 서로를 '동시에' 들을 수는 없습니다.
// 대신 반주(유튜브)를 사람마다 다른 시각에 시작하면 지연을 한쪽으로 몰 수 있습니다.
//   내 반주를 s 만큼 늦게 틀면: 앞사람은 (d − s) 늦게, 나는 앞사람에게 (d + s) 늦게 들림 → 합은 항상 2d
//   s = d 로 두면 나는 앞사람을 반주에 정확히 맞게 듣습니다 (앞사람은 나를 2d 늦게 들음).

/** Opus 한 패킷(10ms) + 코덱 미리보기(약 5ms) */
export const PACKET_MS = 15;

export interface LatencyParts {
  /** 보내는 쪽 마이크 입력 지연 */
  capture: number;
  /** 네트워크 왕복 시간 */
  rtt: number;
  /** 받는 쪽 지터 버퍼 */
  jitter: number;
  /** 받는 쪽 소리 출력 지연 */
  output: number;
}
/** 상대의 연주가 내 귀에 닿기까지 걸리는 시간(ms) 추정 */
export const oneWayMs = (p: LatencyParts): number => p.capture + PACKET_MS + p.rtt / 2 + p.jitter + p.output;

/** 다른 참여자: 연주 순서 · 그 사람이 반주를 늦춘 양(ms) · 그 사람 → 나 지연(ms, 모르면 음수) */
export interface PeerTiming {
  ord: number;
  shift: number;
  d: number;
}

/**
 * 내 반주를 얼마나 늦게 틀어야 나보다 순서가 앞인 사람 모두를 박자에 맞게(또는 그보다 이르게) 듣는지.
 * 앞사람이 없으면 0.
 */
export function chainShift(myOrd: number, peers: PeerTiming[]): number {
  let s = 0;
  for (const p of peers) if (p.ord < myOrd && p.d >= 0) s = Math.max(s, p.shift + p.d);
  return s;
}

/** 앞사람의 소리가 내 반주보다 이르게 도착하는 양(ms) — 이만큼 더 기다렸다 틀면 정확히 맞습니다. */
export const slackMs = (autoShift: number, p: PeerTiming): number => (p.d < 0 ? 0 : Math.max(0, autoShift - p.shift - p.d));

/** 그 사람의 연주가 내 반주보다 얼마나 늦게 들리는지(ms). 0 이하면 맞게 들림 */
export const lateMs = (myShift: number, p: PeerTiming): number => p.shift + p.d - myShift;

/**
 * 상대에게 보내는 SDP 를 악기 연주용으로 고칩니다: 10ms 패킷, 무음 생략(DTX) 끔, 모노, 높은 비트레이트.
 * (내가 보내는 SDP 의 값은 '상대가 나에게 보낼 때' 쓰는 설정입니다.)
 */
export function tuneOpus(sdp: string): string {
  const m = /a=rtpmap:(\d+) opus\/48000[^\r\n]*/i.exec(sdp);
  if (!m) return sdp;
  const pt = m[1];
  const want: Record<string, string> = { minptime: '10', ptime: '10', useinbandfec: '1', usedtx: '0', stereo: '0', maxaveragebitrate: '128000' };
  const fmtp = new RegExp('a=fmtp:' + pt + ' ([^\\r\\n]*)');
  const build = (cur: string): string => {
    const kv = new Map<string, string>();
    cur
      .split(';')
      .map((x) => x.trim())
      .filter(Boolean)
      .forEach((x) => {
        const i = x.indexOf('=');
        kv.set(i < 0 ? x : x.slice(0, i), i < 0 ? '' : x.slice(i + 1));
      });
    Object.keys(want).forEach((k) => kv.set(k, want[k]));
    return [...kv].map(([k, v]) => (v === '' ? k : k + '=' + v)).join(';');
  };
  let out = sdp.replace(/a=ptime:\d+\r?\n/g, '');
  if (fmtp.test(out)) out = out.replace(fmtp, (_, cur: string) => 'a=fmtp:' + pt + ' ' + build(cur) + '\r\na=ptime:10');
  else out = out.replace(m[0], m[0] + '\r\na=fmtp:' + pt + ' ' + build('') + '\r\na=ptime:10');
  return out;
}
