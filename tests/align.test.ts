import { describe, expect, it } from 'vitest';
import { bestClockSample, joinChunks, songStartOf, videoClockOffset, type Chunk } from '../src/session/align';

const SR = 1000; // 계산하기 쉽게 1kHz
const chunk = (f: number, n: number, v = 1): Chunk => ({ f, d: new Float32Array(n).fill(v) });

describe('joinChunks', () => {
  it('조각이 없으면 null', () => {
    expect(joinChunks([], SR, null)).toBeNull();
  });

  it('카운트 0.3초 전부터만 남김', () => {
    // 프레임 0~2999 녹음, 카운트 첫 박 = 1.0초 → 0.7초(700프레임)부터
    const r = joinChunks([chunk(0, 1000, 1), chunk(1000, 1000, 2), chunk(2000, 1000, 3)], SR, 1.0)!;
    expect(r.cut).toBe(700);
    expect(r.pcm.length).toBe(2300);
    expect(r.pcm[0]).toBe(1);
    expect(r.pcm[299]).toBe(1);
    expect(r.pcm[300]).toBe(2);
    expect(r.pcm[2299]).toBe(3);
  });

  it('녹음이 카운트보다 늦게 시작했으면 처음부터', () => {
    const r = joinChunks([chunk(500, 100)], SR, 0.1)!;
    expect(r.cut).toBe(500);
    expect(r.pcm.length).toBe(100);
  });

  it('t0 를 모르면 전부', () => {
    expect(joinChunks([chunk(10, 50)], SR, null)!.cut).toBe(10);
  });
});

describe('videoClockOffset', () => {
  it('측정이 10개 미만이면 계획값', () => {
    expect(videoClockOffset(5, [[1, 6.2]])).toBe(5);
  });

  it('충분하면 위쪽(75%) 값', () => {
    // 영상 시간 - AudioContext 시간 = 5.0 ~ 5.09
    const vt = Array.from({ length: 10 }, (_, i): [number, number] => [i, i + 5 + i / 100]);
    expect(videoClockOffset(5, vt)).toBeCloseTo(5.07);
  });

  it('계획값과 3초 이상 차이 나면 측정값을 버림', () => {
    const vt = Array.from({ length: 20 }, (_, i): [number, number] => [i, i + 10]);
    expect(videoClockOffset(5, vt)).toBe(5);
  });
});

describe('songStartOf', () => {
  it('계획대로: 영상은 tDown 에 시작 위치(start)에서 재생', () => {
    // 영상 30초 지점부터, AudioContext 12초에 재생 시작. 녹음 첫 샘플 = AudioContext 10초 → 영상 28초
    expect(songStartOf({ start: 30, tDown: 12, offsetMs: 0, T0: 10, vt: [], lat: 0, manual: 0 })).toBeCloseTo(28);
  });

  it('싱크 보정 · 입출력 지연 · 수동 보정을 뺌', () => {
    // 싱크 +100ms → 영상이 0.1초 늦게 시작 → 27.9 / 지연 0.02 / 수동 0.05
    expect(songStartOf({ start: 30, tDown: 12, offsetMs: 100, T0: 10, vt: [], lat: 0.02, manual: 0.05 })).toBeCloseTo(27.83);
  });

  it('실제 측정한 영상 시간이 있으면 그것을 씀', () => {
    const vt = Array.from({ length: 20 }, (_, i): [number, number] => [12 + i, 30.25 + i]); // 계획보다 0.25초 늦음
    expect(songStartOf({ start: 30, tDown: 12, offsetMs: 0, T0: 10, vt, lat: 0, manual: 0 })).toBeCloseTo(28.25);
  });
});

describe('bestClockSample', () => {
  it('왕복 시간이 가장 짧은 측정값', () => {
    expect(
      bestClockSample([
        { rtt: 80, off: 10 },
        { rtt: 30, off: 12 },
        { rtt: 50, off: NaN },
        { rtt: 20, off: NaN },
      ]),
    ).toEqual({ rtt: 30, off: 12 });
    expect(bestClockSample([])).toBeNull();
  });
});
