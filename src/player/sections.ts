// ---------- 구간 저장: 곡마다 시작~끝 구간을 여러 개 저장해 두고 눌러서 바로 불러오기 ----------
import { $, el } from '../lib/dom';
import { on } from '../lib/bus';
import { setStatus } from '../ui/status';
import { getBeats, getBpm, getEnd, getStart, onSettings, secs } from './settings';

/** 초 → '분:초' (소수점 한 자리까지) */
function fmt(sec: number): string {
  const t = Math.round(sec * 10) / 10;
  const m = Math.floor(t / 60),
    s = Math.round((t - m * 60) * 10) / 10;
  return m + ':' + (s < 10 ? '0' : '') + (Number.isInteger(s) ? String(s) : s.toFixed(1));
}
const same = (a: number, b: number): boolean => Math.abs(a - b) < 0.05;

// ---------- 마디 단위: 한 마디 = 박 수 × (60 / 원곡 BPM) 초 ----------
const barSec = (): number => (getBeats() * 60) / getBpm();
const r3 = (x: number): number => Math.round(x * 1000) / 1000;
/** 지금 구간이 몇 마디인지 (마디로 딱 나눠지지 않으면 0) */
function curBars(): number {
  const e = getEnd();
  if (!e) return 0;
  const n = (e - getStart()) / barSec();
  return Math.abs(n - Math.round(n)) < 0.02 ? Math.round(n) : 0;
}
function setRange(s: number, e: number): void {
  el.start.value = String(r3(s));
  el.end.value = String(r3(e));
  onSettings();
  setStatus('구간 ' + fmt(s) + ' ~ ' + fmt(e) + (curBars() ? ' (' + curBars() + '마디)' : ''));
}
/** 같은 길이만큼 앞(-1) / 뒤(+1) 구간으로 */
function move(dir: number): void {
  const s = getStart(),
    len = getEnd() ? getEnd() - s : barSec();
  const ns = Math.max(0, s + dir * len);
  if (dir < 0 && s <= 0.001) return setStatus('이미 처음 구간입니다.');
  setRange(ns, ns + len);
}
function renderBars(): void {
  const n = curBars();
  [...$('barPick').children].forEach((b) => b.setAttribute('aria-pressed', String(+(b as HTMLElement).dataset.n! === n)));
  $('barLen').textContent = '1마디 ≈ ' + barSec().toFixed(2) + '초' + (getEnd() && !n ? ' · 지금 구간은 마디가 딱 맞지 않음' : '');
}

export function renderSections(): void {
  renderBars();
  const box = $('secList');
  box.textContent = '';
  const s0 = getStart(),
    e0 = getEnd();
  secs.list.forEach((x, i) => {
    const item = document.createElement('span');
    item.className = 'sec';
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'chip';
    b.textContent = fmt(x.s) + ' ~ ' + fmt(x.e);
    b.setAttribute('aria-pressed', String(same(x.s, s0) && same(x.e, e0)));
    b.title = '이 구간으로';
    b.addEventListener('click', function () {
      el.start.value = String(x.s);
      el.end.value = String(x.e);
      onSettings();
      setStatus('구간 ' + fmt(x.s) + ' ~ ' + fmt(x.e));
    });
    const del = document.createElement('button');
    del.type = 'button';
    del.className = 'sec-del';
    del.textContent = '×';
    del.title = '구간 지우기';
    del.addEventListener('click', function () {
      secs.list.splice(i, 1);
      onSettings();
    });
    item.append(b, del);
    box.appendChild(item);
  });
}

export function initSections(): void {
  $('secAdd').addEventListener('click', function () {
    const s = getStart(),
      e = getEnd();
    if (!e) {
      setStatus(el.end.value.trim() ? '끝 위치(END)가 시작 위치(START)보다 뒤여야 합니다.' : '끝 위치(END)를 넣고 저장하세요.');
      return;
    }
    if (secs.list.some((x) => same(x.s, s) && same(x.e, e))) {
      setStatus('이미 저장된 구간입니다.');
      return;
    }
    secs.list.push({ s, e });
    secs.list.sort((a, b) => a.s - b.s || a.e - b.e);
    onSettings();
    setStatus('구간 저장: ' + fmt(s) + ' ~ ' + fmt(e));
  });
  [...$('barPick').children].forEach((b) =>
    b.addEventListener('click', function () {
      const s = getStart();
      setRange(s, s + +(b as HTMLElement).dataset.n! * barSec());
    }),
  );
  $('secPrev').addEventListener('click', () => move(-1));
  $('secNext').addEventListener('click', () => move(1));
  on('settings:change', renderSections);
  renderSections();
}
