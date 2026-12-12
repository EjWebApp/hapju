import { $, el } from '../lib/dom';
import { app } from '../state';

export const setStatus = (msg: string): void => {
  el.status.textContent = msg;
};

const LAMP: Record<string, string> = { standby: 'STANDBY', loading: 'LOADING', ready: 'READY', counting: 'COUNTING', playing: 'PLAYING', error: 'ERROR' };
/** 상태 표시등 */
export function lamp(s: string): void {
  $('lamp').dataset.s = s;
  $('lampText').textContent = LAMP[s] || s.toUpperCase();
}

export function setGo(cancel: boolean): void {
  el.go.innerHTML = cancel ? '<span class="sq"></span>취소' : '<span class="tri"></span>' + (app.metro ? '카운트 후 시작' : '카운트 후 재생');
  el.go.classList.toggle('cancel', cancel);
}

/** 재생 버튼들 켜기/끄기 (메트로놈 모드에서는 항상 켬) */
export function enable(on: boolean): void {
  on = on || app.metro;
  el.go.disabled = !on;
  el.pause.disabled = !on;
  el.rewind.disabled = !on;
}

export function showUnmute(on: boolean): void {
  $('unmuteBtn').style.display = on ? '' : 'none';
}

// ---------- 재생 로그 ----------
const logLines: string[] = [];
export function log(msg: string): void {
  const d = new Date(),
    z = (n: number, w = 2) => String(n).padStart(w, '0');
  logLines.push(z(d.getMinutes()) + ':' + z(d.getSeconds()) + '.' + z(d.getMilliseconds(), 3) + ' ' + msg);
  if (logLines.length > 40) logLines.shift();
  $('log').textContent = logLines.join('\n');
}

export function initStatus(): void {
  if (location.protocol === 'file:') $('fileWarn').style.display = 'block';
  // 재생 로그 열기/닫기
  $('logBtn').addEventListener('click', function () {
    const on = $('log').classList.toggle('on');
    this.setAttribute('aria-expanded', String(on));
  });
}
