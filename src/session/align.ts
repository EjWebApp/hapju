// 녹음을 영상 시간에 맞추는 계산 (순수 함수 — tests/align.test.ts)

/** 워클릿이 보내 주는 녹음 조각: f = 첫 샘플의 프레임 번호(AudioContext 기준) */
export interface Chunk {
  f: number;
  d: Float32Array;
}

/**
 * 조각들을 하나로 이어 붙입니다. 카운트 시작 0.3초 전부터만 남깁니다 (못갖춘마디 대비).
 * @param t0 카운트 첫 박의 AudioContext 시간 (모르면 null → 전부 남김)
 * @returns pcm 과 첫 샘플의 프레임 번호(cut). 조각이 없으면 null
 */
export function joinChunks(chunks: Chunk[], sr: number, t0: number | null): { pcm: Float32Array; cut: number } | null {
  if (!chunks.length) return null;
  const f0 = chunks[0].f,
    last = chunks[chunks.length - 1],
    f1 = last.f + last.d.length;
  const cut = t0 != null ? Math.max(f0, Math.round((t0 - 0.3) * sr)) : f0;
  const n = Math.max(0, f1 - cut);
  const pcm = new Float32Array(n);
  for (const c of chunks) {
    const off = c.f - cut;
    if (off + c.d.length <= 0 || off >= n) continue;
    if (off < 0) pcm.set(c.d.subarray(-off, Math.min(c.d.length, n - off)), 0);
    else pcm.set(c.d.subarray(0, Math.min(c.d.length, n - off)), off);
  }
  return { pcm, cut };
}

/**
 * 영상 시간 ≈ c + AudioContext 시간 의 c 를 구합니다.
 * 재생 중 모은 (AudioContext 시간, 영상 시간) 짝이 충분하면 그 값을, 아니면 계획값(nominal)을 씁니다.
 * 영상 쪽 값은 늦게 전달되는 일이 많아 위쪽(75%) 값을 씁니다.
 */
export function videoClockOffset(nominal: number, vt: [number, number][]): number {
  if (vt.length < 10) return nominal;
  const d = vt.map((p) => p[1] - p[0]).sort((a, b) => a - b);
  const est = d[Math.floor(d.length * 0.75)];
  return Math.abs(est - nominal) < 3 ? est : nominal;
}

/**
 * 녹음 첫 샘플이 영상의 몇 초 지점인지.
 * @param p.start 영상 시작 위치(초) · p.tDown 영상이 시작한 AudioContext 시간(모르면 null) · p.offsetMs 내 싱크 보정
 * @param p.T0 녹음 첫 샘플의 AudioContext 시간 · p.lat 입출력 지연(초) · p.manual 손으로 넣은 보정(초)
 */
export function songStartOf(p: {
  start: number;
  tDown: number | null;
  offsetMs: number;
  T0: number;
  vt: [number, number][];
  lat: number;
  manual: number;
}): number {
  const nominal = p.start - ((p.tDown != null ? p.tDown : p.T0) + p.offsetMs / 1000);
  return videoClockOffset(nominal, p.vt) + p.T0 - p.lat - p.manual;
}

/** 서버 시계 측정값 중 왕복 시간이 가장 짧은 것을 고릅니다. */
export function bestClockSample(samples: { rtt: number; off: number }[]): { rtt: number; off: number } | null {
  let best: { rtt: number; off: number } | null = null;
  for (const s of samples) if (Number.isFinite(s.off) && (!best || s.rtt < best.rtt)) best = s;
  return best;
}
