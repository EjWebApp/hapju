import { describe, expect, it } from 'vitest';
import { barStart, canon, clamp, fmtTime, isVid, parseTime } from '../src/lib/util';

describe('parseTime', () => {
  it.each([
    ['', 0],
    ['90', 90],
    ['12.5', 12.5],
    ['1:30', 90],
    ['1:02:03', 3723],
    ['1m30s', 90],
    ['2h', 7200],
    ['45s', 45],
  ])('%s → %d초', (input, sec) => {
    expect(parseTime(input)).toBe(sec);
  });
});

describe('fmtTime', () => {
  it('분:초로 표시', () => {
    expect(fmtTime(0)).toBe('0:00');
    expect(fmtTime(65.4)).toBe('1:05');
    expect(fmtTime(600)).toBe('10:00');
  });
});

describe('clamp / isVid', () => {
  it('범위 안으로', () => {
    expect(clamp(5, 0, 3)).toBe(3);
    expect(clamp(-1, 0, 3)).toBe(0);
  });
  it('유튜브 영상 ID는 11자', () => {
    expect(isVid('dQw4w9WgXcQ')).toBe(true);
    expect(isVid('short')).toBe(false);
    expect(isVid(null)).toBe(false);
  });
});

describe('canon', () => {
  it('키 순서와 상관없이 같은 문자열', () => {
    expect(canon({ b: 1, a: [{ y: 2, x: 1 }] })).toBe(canon({ a: [{ x: 1, y: 2 }], b: 1 }));
  });
  it('undefined 값은 빠짐', () => {
    expect(canon({ a: 1, b: undefined })).toBe(canon({ a: 1 }));
  });
});

describe('barStart', () => {
  // 120 BPM(박 0.5초) · 4박 → 한 마디 2초
  it('멈춘 위치가 속한 마디의 첫 박', () => {
    expect(barStart(0, 0.5, 4)).toBe(0);
    expect(barStart(1.9, 0.5, 4)).toBe(0);
    expect(barStart(2, 0.5, 4)).toBe(2);
    expect(barStart(7.3, 0.5, 4)).toBe(6);
  });
  it('음수는 0', () => {
    expect(barStart(-1, 0.5, 4)).toBe(0);
  });
});
