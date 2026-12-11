// 악보의 마디 시간표: 영상 시간을 (시작 위치 = '시작 마디'의 첫 박) 기준으로 BPM·박자표를 써서 몇 번째 마디인지 계산합니다.
import { clamp } from '../lib/util';

export interface Measure {
  /** 악보에 적힌 마디 번호 */
  num: number;
  /** 이 마디의 박 수 (못갖춘마디는 짧음) */
  beats: number;
  /** 곡 처음부터의 시작 박 */
  start: number;
  /** 잘라 보일 영역 (SVG viewBox) */
  box: string | null;
}

/** beat(곡 처음부터의 박)가 속한 마디의 인덱스 */
export function measureAt(m: Measure[], beat: number): number {
  if (beat <= 0) return 0;
  let lo = 0,
    hi = m.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (m[mid].start <= beat) lo = mid;
    else hi = mid - 1;
  }
  return lo;
}

/** '시작 위치의 마디 번호'(want)에 해당하는 마디의 인덱스 */
export function anchorIndex(m: Measure[], want: number): number {
  const idx = m.findIndex((x) => x.num === want);
  return idx >= 0 ? idx : clamp(want - (m[0].num === 0 ? 0 : 1), 0, m.length - 1);
}

/* eslint-disable @typescript-eslint/no-explicit-any -- OSMD 내부 그래픽 구조를 직접 읽습니다 */
/** OSMD가 그린 악보에서 마디마다 { 마디 번호, 박 수, 시작 박, 잘라 보일 영역 } 을 만듭니다. */
export function buildTimeline(osmd: any): Measure[] {
  const src: any[] = osmd.Sheet.SourceMeasures,
    ml: any[][] = osmd.GraphicSheet.MeasureList,
    U = 10 * (osmd.zoom || 1);
  // 줄(system)마다 세로 영역: 위아래 줄과의 중간까지 (가사·코드 포함되도록)
  const systems: any[] = [];
  (osmd.GraphicSheet.MusicPages || []).forEach((pg: any) => (pg.MusicSystems || []).forEach((sy: any) => systems.push(sy)));
  const sysTop = (sy: any): number => sy.StaffLines[0].PositionAndShape.AbsolutePosition.y;
  const sysBot = (sy: any): number => sy.StaffLines[sy.StaffLines.length - 1].PositionAndShape.AbsolutePosition.y + 4;
  function band(sy: any): [number, number] | null {
    const k = systems.indexOf(sy);
    if (k < 0 || !sy.StaffLines || !sy.StaffLines.length) return null;
    let top = k > 0 ? (sysBot(systems[k - 1]) + sysTop(sy)) / 2 : sysTop(sy) - 5;
    let bot = k < systems.length - 1 ? (sysBot(sy) + sysTop(systems[k + 1])) / 2 : sysBot(sy) + 6;
    if (k === 0 || k === systems.length - 1)
      sy.StaffLines.forEach((sl: any) => {
        const p = sl.PositionAndShape,
          y = p.AbsolutePosition.y;
        if (k === 0) top = Math.min(top, y + p.BorderMarginTop - 1);
        if (k === systems.length - 1) bot = Math.max(bot, y + p.BorderMarginBottom + 1);
      });
    return [top, bot];
  }
  let acc = 0,
    lastBox: string | null = null;
  return src.map((m, i) => {
    const ts = m.ActiveTimeSignature,
      den = ts ? ts.Denominator : 4,
      num = ts ? ts.Numerator : 4;
    let beats: number = m.Duration && m.Duration.RealValue > 0 ? m.Duration.RealValue * den : num; // 못갖춘마디는 짧게
    if (!(beats > 0)) beats = 4;
    let x0 = Infinity,
      x1 = -Infinity,
      y0 = Infinity,
      y1 = -Infinity;
    (ml[i] || []).forEach((gm) => {
      if (!gm || !gm.PositionAndShape) return;
      const p = gm.PositionAndShape,
        a = p.AbsolutePosition;
      x0 = Math.min(x0, a.x + p.BorderLeft);
      x1 = Math.max(x1, a.x + p.BorderRight);
      const sy = gm.ParentStaffLine && gm.ParentStaffLine.ParentMusicSystem;
      const b = sy && band(sy);
      if (b) {
        y0 = Math.min(y0, b[0]);
        y1 = Math.max(y1, b[1]);
      } else {
        y0 = Math.min(y0, a.y - 5);
        y1 = Math.max(y1, a.y + 9);
      }
    });
    let box: string | null = null;
    if ([x0, x1, y0, y1].every(Number.isFinite) && x1 > x0 && y1 > y0) {
      box = [(x0 - 1) * U, y0 * U, (x1 - x0 + 2) * U, (y1 - y0) * U].map((v) => Math.round(v * 10) / 10).join(' ');
      lastBox = box;
    }
    const o: Measure = { num: m.MeasureNumber, beats, start: acc, box: box || lastBox };
    acc += beats;
    return o;
  });
}
