// 여러 녹음 트랙을 한 트랙으로 합치는 계산 (순수 함수 — tests/mixdown.test.ts)

/** 합칠 트랙 하나: start = 첫 샘플이 영상의 몇 초 지점인지 (싱크 ms 반영) */
export interface MixPart {
  pcm: Float32Array;
  start: number;
  gain: number;
}

/**
 * 트랙들을 영상 시간에 맞춰 한 줄로 더합니다. 모두 같은 샘플레이트(sr)여야 합니다.
 * 더한 소리가 넘치면(클리핑) 전체를 줄여서 맞춥니다.
 * @returns pcm · start(첫 샘플의 영상 시간) · scale(넘쳐서 줄인 비율, 1이면 그대로). 합칠 게 없으면 null
 */
export function mixdown(parts: MixPart[], sr: number): { pcm: Float32Array; start: number; scale: number } | null {
  const use = parts.filter((p) => p.pcm.length && p.gain > 0);
  if (!use.length) return null;
  const start = Math.min(...use.map((p) => p.start));
  const offs = use.map((p) => Math.round((p.start - start) * sr));
  const n = Math.max(...use.map((p, i) => offs[i] + p.pcm.length));
  const pcm = new Float32Array(n);
  use.forEach((p, i) => {
    const o = offs[i],
      d = p.pcm,
      g = p.gain;
    for (let j = 0; j < d.length; j++) pcm[o + j] += d[j] * g;
  });
  let peak = 0;
  for (let i = 0; i < n; i++) {
    const a = Math.abs(pcm[i]);
    if (a > peak) peak = a;
  }
  const scale = peak > 0.98 ? 0.98 / peak : 1;
  if (scale !== 1) for (let i = 0; i < n; i++) pcm[i] *= scale;
  return { pcm, start, scale };
}

/** 여러 채널을 모노 한 줄로 (평균) */
export function toMono(channels: Float32Array[]): Float32Array {
  if (channels.length === 1) return channels[0];
  const n = channels[0] ? channels[0].length : 0;
  const out = new Float32Array(n);
  for (const c of channels) for (let i = 0; i < n; i++) out[i] += c[i] / channels.length;
  return out;
}
