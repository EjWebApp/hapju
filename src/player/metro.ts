// ---------- 메트로놈 모드: 유튜브 영상 없이 클릭만 들으며 재생·합주 ----------
// 곡 시간 0초 = 첫 마디 첫 박. 클릭은 오디오 시계에 미리 예약해서 정확한 간격으로 울립니다.
import { emit, on } from '../lib/bus';
import { $, el } from '../lib/dom';
import { barStart, fmtTime } from '../lib/util';
import { app, yt } from '../state';
import { enable, lamp, setGo, setStatus, showUnmute } from '../ui/status';
import { au, click } from './audio';
import { drawBeats } from './beats';
import { cancelCount } from './countin';
import { getBeats, getBpm, updateEff } from './settings';

const KEY = 'hapju-metro';

export const met = {
  on: false,
  /** 재생을 시작하는 오디오 시각 · 그때의 곡 시간(초) · 그때가 몇 번째 박인지 */
  tDown: 0,
  pos0: 0,
  beat0: 0,
  /** 멈춰 있을 때의 곡 시간(초) */
  pos: 0,
  /** 재생을 시작할 때 고정한 박 간격(초) · 한 마디 박 수 */
  iv: 0.6,
  n: 4,
  /** 다음에 예약할 박 (재생 시작부터 센 번호) */
  k: 0,
  shown: -1,
  started: false,
  timer: 0,
  oscs: [] as OscillatorNode[],
};

export const metroPlaying = (): boolean => met.on && !!au.ctx && au.ctx.currentTime >= met.tDown;
/** 지금 곡 시간(초) */
export const metroTime = (): number => (metroPlaying() ? met.pos0 + au.ctx!.currentTime - met.tDown : met.pos);

function tick(): void {
  const ctx = au.ctx;
  if (!met.on || !ctx) return;
  // 화면이 가려지면 타이머가 느려지므로 더 멀리 예약
  const ahead = document.hidden ? 1.5 : 0.2;
  while (met.tDown + met.k * met.iv < ctx.currentTime + ahead) {
    const at = met.tDown + met.k * met.iv;
    if (at >= ctx.currentTime - 0.01) met.oscs.push(click(at, (met.beat0 + met.k) % met.n === 0));
    met.k++;
  }
  if (met.oscs.length > 16) met.oscs.splice(0, met.oscs.length - 16);
  const t = ctx.currentTime - met.tDown;
  if (t < 0) return;
  if (!met.started) {
    met.started = true;
    lamp('playing');
    emit('video:state', 1);
  }
  const b = met.beat0 + Math.floor(t / met.iv);
  if (b !== met.shown) {
    met.shown = b;
    drawBeats((b % met.n) + 1);
    // 첫 박이면 메트로놈 화면 전체를 잠깐 번쩍
    const face = $('metroFace');
    face.classList.toggle('downbeat', b % met.n === 0 && met.n > 1);
    if (b % met.n === 0) window.setTimeout(() => face.classList.remove('downbeat'), Math.min(150, met.iv * 500));
    $('metroInfo').textContent = '마디 ' + (Math.floor(b / met.n) + 1) + ' · ' + fmtTime(Math.floor(met.pos0 + t));
  }
}

/** tDown(오디오 시각)부터 메트로놈 재생. 멈춘 위치가 속한 마디의 첫 박부터 이어집니다. */
export function metroStart(tDown: number): void {
  metroStop();
  met.iv = 60 / getBpm();
  met.n = getBeats();
  met.pos0 = barStart(met.pos, met.iv, met.n);
  met.beat0 = Math.round(met.pos0 / met.iv);
  met.tDown = tDown;
  met.k = 0;
  met.shown = -1;
  met.started = false;
  met.on = true;
  met.timer = window.setInterval(tick, 25);
  tick();
}

export function metroStop(): void {
  if (!met.on) return;
  const was = metroPlaying();
  if (was) met.pos = metroTime();
  met.on = false;
  clearInterval(met.timer);
  met.oscs.forEach((o) => {
    try {
      o.stop();
    } catch {}
  });
  met.oscs = [];
  $('metroFace').classList.remove('downbeat');
  if (was) {
    drawBeats(0);
    lamp('ready');
    renderMetro();
    emit('video:state', 2);
  }
}

/** 처음(0초)으로 */
export function metroRewind(): void {
  metroStop();
  met.pos = 0;
  renderMetro();
}

export function renderMetro(): void {
  $('metroFace').hidden = !app.metro;
  $('metroBtn').setAttribute('aria-selected', String(app.metro));
  $('ytTab').setAttribute('aria-selected', String(!app.metro));
  $('loadForm').hidden = app.metro;
  // 내 노래(유튜브 곡 저장)는 유튜브 영상 탭에서만
  $('libCard').hidden = app.metro;
  document.body.classList.toggle('metro', app.metro);
  if (!metroPlaying())
    $('metroInfo').textContent = Math.round(getBpm()) + ' BPM · ' + getBeats() + '박' + (met.pos > 0.05 ? ' · ' + fmtTime(met.pos) + ' 에서 멈춤' : '');
}

/** 메트로놈 모드 켜기/끄기 */
export function setMetro(want: boolean): void {
  if (app.metro === want) return;
  cancelCount();
  if (want) {
    yt.expectPlay = false;
    try {
      yt.player!.pauseVideo();
    } catch {}
    showUnmute(false);
  } else metroStop();
  app.metro = want;
  met.pos = 0;
  try {
    localStorage.setItem(KEY, want ? '1' : '');
  } catch {}
  renderMetro();
  enable(yt.ready);
  setGo(false);
  lamp(want || yt.ready ? 'ready' : 'standby');
  updateEff();
  setStatus('');
  emit('sess:render');
}

export function initMetro(): void {
  on('settings:change', renderMetro);
  el.bpm.addEventListener('input', renderMetro);
  let saved = false;
  try {
    saved = localStorage.getItem(KEY) === '1';
  } catch {}
  if (saved) setMetro(true);
  else renderMetro();
}
