import { describe, expect, it } from 'vitest';
import { anchorIndex, measureAt, type Measure } from '../src/score/timeline';

// 못갖춘마디(0번, 1박) + 4/4 세 마디
const M: Measure[] = [
  { num: 0, beats: 1, start: 0, box: null },
  { num: 1, beats: 4, start: 1, box: null },
  { num: 2, beats: 4, start: 5, box: null },
  { num: 3, beats: 4, start: 9, box: null },
];

describe('measureAt', () => {
  it.each([
    [-3, 0],
    [0, 0],
    [0.9, 0],
    [1, 1],
    [4.99, 1],
    [5, 2],
    [100, 3],
  ])('%d박 → %d번째 마디', (beat, idx) => {
    expect(measureAt(M, beat)).toBe(idx);
  });
});

describe('anchorIndex', () => {
  it('마디 번호로 찾음', () => {
    expect(anchorIndex(M, 2)).toBe(2);
    expect(anchorIndex(M, 0)).toBe(0);
  });
  it('없는 번호는 범위 안으로', () => {
    expect(anchorIndex(M, 99)).toBe(3);
  });
  it('1번부터 시작하는 악보', () => {
    const m = M.slice(1);
    expect(anchorIndex(m, 1)).toBe(0);
    expect(anchorIndex(m, 50)).toBe(2);
  });
});
