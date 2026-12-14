// ---------- 설정 칸 (BPM · 박 수 · 시작 위치 · 싱크 …) 읽기 / 저장 ----------
import { $, el } from '../lib/dom';
import { emit } from '../lib/bus';
import { clamp, parseTime } from '../lib/util';
import { app, yt } from '../state';
import type { Section, SongSettings } from '../types';

const KEY = 'countin-player-v1';

/** 지금 곡에 저장해 둔 구간들 */
export const secs = { list: [] as Section[] };
const FIELDS = ['url', 'bpm', 'beatsN', 'start', 'end', 'offset', 'vol', 'scoreUrl', 'bar'] as const;

export function save(): void {
  try {
    localStorage.setItem(
      KEY,
      JSON.stringify({
        url: el.url.value,
        bpm: el.bpm.value,
        beatsN: el.beatsN.value,
        start: el.start.value,
        end: el.end.value,
        loop: el.loop.checked,
        sections: secs.list,
        offset: el.offset.value,
        vol: el.vol.value,
        scoreUrl: el.scoreUrl.value,
        bar: el.bar.value,
      }),
    );
  } catch {}
}
function restore(): void {
  try {
    const s = JSON.parse(localStorage.getItem(KEY) || 'null');
    if (!s) return;
    for (const k of FIELDS) if (s[k] != null) el[k].value = s[k];
    el.loop.checked = !!s.loop;
    if (Array.isArray(s.sections)) secs.list = s.sections;
  } catch {}
}

// ---------- 값 읽기 ----------
export const getBpm = (): number => clamp(parseFloat(el.bpm.value) || 100, 30, 300);
/** 유튜브 재생 속도 */
export function getRate(): number {
  if (app.metro) return 1;
  try {
    const p = yt.player;
    return (p && p.getPlaybackRate && p.getPlaybackRate()) || 1;
  } catch {
    return 1;
  }
}
/** 유튜브 재생 속도에 맞춘 실제 카운트 템포 (원곡 BPM × 재생 속도) */
export const getEffBpm = (): number => clamp(getBpm() * getRate(), 10, 600);
export function updateEff(): void {
  const r = getRate();
  $('effBpm').textContent = Math.abs(r - 1) > 0.001 ? '→ 카운트 ' + Math.round(getBpm() * r) + ' BPM (' + r + '배속)' : '';
}
export const getBeats = (): number => clamp(parseInt(el.beatsN.value, 10) || 4, 1, 16);
export const getOffset = (): number => clamp(parseFloat(el.offset.value) || 0, -1000, 1000);
export const getStart = (): number => Math.max(0, parseTime(el.start.value));
/** 구간반복 끝 위치(초). 비었거나 시작 위치보다 앞이면 0 (= 끝까지) */
export function getEnd(): number {
  const e = parseTime(el.end.value);
  return e > getStart() ? e : 0;
}
export const getBar = (): number => {
  const v = parseInt(el.bar.value, 10);
  return Number.isFinite(v) ? clamp(v, 0, 9999) : 1;
};

export const curSettings = (): SongSettings => ({
  bpm: getBpm(),
  beats: getBeats(),
  start: getStart(),
  end: getEnd(),
  sections: secs.list.slice(),
  offset: getOffset(),
  score: el.scoreUrl.value.trim(),
  bar: getBar(),
});

/** 설정이 바뀌었을 때: 저장 → 저장한 곡에도 반영 → 표시 갱신 */
export function onSettings(): void {
  save();
  emit('settings:change');
  updateEff();
}

export function initSettings(): void {
  restore();
  // 칸을 벗어날 때(change)는 바로, 입력하는 중(input)에는 잠깐 멈추면 저장
  let timer = 0;
  const now = (): void => {
    clearTimeout(timer);
    onSettings();
  };
  const soon = (): void => {
    clearTimeout(timer);
    timer = window.setTimeout(onSettings, 400);
  };
  (['bpm', 'beatsN', 'start', 'end', 'loop', 'offset', 'vol', 'scoreUrl', 'bar'] as const).forEach((k) => el[k].addEventListener('change', now));
  (['bpm', 'start', 'end', 'offset', 'vol', 'scoreUrl', 'bar'] as const).forEach((k) => el[k].addEventListener('input', soon));
  el.bpm.addEventListener('input', updateEff);
}
