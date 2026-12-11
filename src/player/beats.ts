// ---------- 박자 표시 (LED) · 카운트 박 수 고르기 · BPM ± · 클릭음 크기 ----------
import { $, el } from '../lib/dom';
import { clamp } from '../lib/util';
import { getBeats, getBpm, onSettings } from './settings';

const PICKS = [1, 2, 3, 4, 8];

export function drawBeats(active: number): void {
  const n = getBeats();
  if (el.beats.children.length !== n) {
    el.beats.innerHTML = '';
    for (let i = 0; i < n; i++) {
      const d = document.createElement('i');
      d.textContent = String(i + 1).padStart(2, '0');
      if (i === 0) d.classList.add('first');
      el.beats.appendChild(d);
    }
  }
  [...el.beats.children].forEach((d, i) => d.classList.toggle('on', i === active - 1));
  [...$('pick').children].forEach((b) => b.setAttribute('aria-pressed', String(+(b as HTMLElement).dataset.n! === n)));
}

function stepBpm(d: number): void {
  el.bpm.value = String(clamp(Math.round(getBpm()) + d, 30, 300));
  onSettings();
}

export function initBeats(): void {
  PICKS.forEach((n) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = String(n);
    b.dataset.n = String(n);
    b.addEventListener('click', () => {
      el.beatsN.value = String(n);
      drawBeats(0);
      onSettings();
    });
    $('pick').appendChild(b);
  });
  drawBeats(0);

  $('bpmDown').addEventListener('click', () => stepBpm(-1));
  $('bpmUp').addEventListener('click', () => stepBpm(1));
  const showVol = () => {
    $('volV').textContent = String(Math.round(parseFloat(el.vol.value) * 100));
  };
  el.vol.addEventListener('input', showVol);
  showVol();
}
