import { describe, expect, it } from 'vitest';
import { mixdown, toMono } from '../src/session/mixdown';

const SR = 1000; // 계산하기 쉽게 1kHz
const part = (start: number, n: number, v: number, gain = 1) => ({ pcm: new Float32Array(n).fill(v), start, gain });

describe('mixdown', () => {
  it('합칠 트랙이 없으면 null', () => {
    expect(mixdown([], SR)).toBeNull();
    expect(mixdown([part(0, 100, 0.5, 0)], SR)).toBeNull();
  });

  it('영상 시간에 맞춰 겹치는 부분만 더함', () => {
    // A: 10.0~11.0초, B: 10.5~12.0초
    const r = mixdown([part(10, 1000, 0.2), part(10.5, 1500, 0.3)], SR)!;
    expect(r.start).toBe(10);
    expect(r.pcm.length).toBe(2000);
    expect(r.pcm[0]).toBeCloseTo(0.2);
    expect(r.pcm[499]).toBeCloseTo(0.2);
    expect(r.pcm[500]).toBeCloseTo(0.5);
    expect(r.pcm[999]).toBeCloseTo(0.5);
    expect(r.pcm[1000]).toBeCloseTo(0.3);
    expect(r.pcm[1999]).toBeCloseTo(0.3);
    expect(r.scale).toBe(1);
  });

  it('볼륨을 반영', () => {
    const r = mixdown([part(0, 10, 0.4, 0.5), part(0, 10, 0.4, 1.5)], SR)!;
    expect(r.pcm[0]).toBeCloseTo(0.8);
  });

  it('넘치면 전체를 줄임', () => {
    const r = mixdown([part(0, 10, 0.8), part(0, 10, 0.8)], SR)!;
    expect(r.scale).toBeCloseTo(0.98 / 1.6);
    expect(r.pcm[0]).toBeCloseTo(0.98);
  });
});

describe('toMono', () => {
  it('채널 평균', () => {
    const m = toMono([new Float32Array([1, 0]), new Float32Array([0, 0.5])]);
    expect(m[0]).toBeCloseTo(0.5);
    expect(m[1]).toBeCloseTo(0.25);
  });
});
