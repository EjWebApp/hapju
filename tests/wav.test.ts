import { describe, expect, it } from 'vitest';
import { wavBytes } from '../src/lib/wav';

describe('wavBytes', () => {
  const pcm = new Float32Array([0, 0.5, -0.5, 1, -1, 2]);
  const v = new DataView(wavBytes(pcm, 48000));
  const str = (o: number, n: number) => String.fromCharCode(...Array.from({ length: n }, (_, i) => v.getUint8(o + i)));

  it('WAV 헤더 (모노 16bit)', () => {
    expect(str(0, 4)).toBe('RIFF');
    expect(str(8, 4)).toBe('WAVE');
    expect(str(36, 4)).toBe('data');
    expect(v.getUint16(22, true)).toBe(1); // 채널
    expect(v.getUint32(24, true)).toBe(48000);
    expect(v.getUint16(34, true)).toBe(16);
    expect(v.getUint32(40, true)).toBe(pcm.length * 2);
    expect(v.byteLength).toBe(44 + pcm.length * 2);
  });

  it('샘플 값 (범위 밖은 잘림)', () => {
    const s = (i: number) => v.getInt16(44 + i * 2, true);
    expect(s(0)).toBe(0);
    expect(s(1)).toBe(Math.trunc(0.5 * 0x7fff));
    expect(s(2)).toBe(-0x4000);
    expect(s(3)).toBe(0x7fff);
    expect(s(4)).toBe(-0x8000);
    expect(s(5)).toBe(0x7fff);
  });
});
