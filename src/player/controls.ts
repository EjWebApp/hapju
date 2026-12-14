// ---------- 재생 버튼 · 링크 불러오기 · 탭 템포 · 단축키 ----------
import { el, isTextField } from '../lib/dom';
import { clamp, fmtTime } from '../lib/util';
import { parseYouTube } from '../lib/youtube-url';
import { renderLib } from '../library/view';
import { app, cnt, yt } from '../state';
import { setStatus } from '../ui/status';
import { cancelCount, startCount } from './countin';
import { setMetro } from './metro';
import { tpPause, tpPlaying, tpReady, tpSeekStart } from './transport';
import { R, S } from '../session/state';
import { renderSections } from './sections';
import { getEnd, getRate, getStart, onSettings, save, secs } from './settings';
import { isPlaying, loadVideo, videoTime } from './youtube';

export function rewind(): void {
  if (!tpReady()) return;
  cancelCount();
  tpSeekStart();
  setStatus('시작 위치로 이동');
}

// 스페이스: 1번 시작(카운트 후 재생) → 2번 정지 → 3번 재시작(멈춘 위치에서 카운트 후 재생)
// 빠르게 두 번 연속(따따): 시작 위치로 돌아가 1번 상태로 대기
let lastSpace = -1000;
function spaceAction(): void {
  if (!tpReady()) return;
  const now = performance.now();
  if (now - lastSpace < 350) {
    lastSpace = -1000;
    rewind();
    setStatus('시작 위치로 — 스페이스를 누르면 처음부터 시작');
    return;
  }
  lastSpace = now;
  if (cnt.counting) {
    cancelCount();
    return;
  }
  if (tpPlaying()) {
    tpPause();
    setStatus('정지 — 스페이스: 이어서 카운트 후 재생 · 빠르게 두 번: 처음으로');
    return;
  }
  startCount();
}

export function initControls(): void {
  // 링크 불러오기
  el.form.addEventListener('submit', function (ev) {
    ev.preventDefault();
    const p = parseYouTube(el.url.value);
    if (!p) {
      setStatus('유튜브 링크를 인식하지 못했습니다.');
      return;
    }
    if (p.t != null) el.start.value = String(p.t);
    save();
    app.curSongId = null;
    app.landing = false;
    setMetro(false);
    if (p.id !== app.curVid) {
      el.scoreUrl.value = '';
      el.bar.value = '1';
      el.end.value = '';
      secs.list = [];
      renderSections();
      save();
    }
    loadVideo(p.id, getStart());
    renderLib();
  });

  // 카운트 후 재생: 항상 시작 위치로 돌아가서 카운트
  el.go.addEventListener('click', function () {
    if (cnt.counting) return cancelCount();
    if (!tpReady()) return;
    tpSeekStart();
    startCount();
  });
  el.pause.addEventListener('click', function () {
    cancelCount();
    tpPause();
    setStatus('일시정지 — 스페이스: 이어서 카운트 후 재생 · 카운트 후 재생 버튼: 시작 위치부터');
  });
  el.useNow.addEventListener('click', function () {
    if (!yt.player || !yt.player.getCurrentTime) return;
    el.start.value = (Math.round(yt.player.getCurrentTime() * 10) / 10).toString();
    onSettings();
  });
  el.useNowEnd.addEventListener('click', function () {
    if (!yt.player || !yt.player.getCurrentTime) return;
    el.end.value = (Math.round(yt.player.getCurrentTime() * 10) / 10).toString();
    onSettings();
  });

  // 구간반복을 켰는데 끝 위치가 비었거나 시작 위치보다 앞이면 알려 줌
  function checkLoop(): void {
    if (!el.loop.checked || app.metro) return;
    if (!el.end.value.trim()) setStatus('구간반복: 끝 위치(END)를 넣어 주세요.');
    else if (!getEnd()) setStatus('구간반복: 끝 위치(END)가 시작 위치(START)보다 뒤여야 합니다.');
    else setStatus('구간반복: ' + fmtTime(getStart()) + ' ~ ' + fmtTime(getEnd()));
  }
  (['loop', 'start', 'end'] as const).forEach((k) => el[k].addEventListener('change', checkLoop));
  el.useNowEnd.addEventListener('click', checkLoop);

  // ---------- 구간반복: 끝 위치에 닿으면 시작 위치로 돌아가 카운트 후 다시 ----------
  // 합주방에 있어도 혼자 연습할 때는 반복. 녹음 중·방 전체 테이크 중·참여자 화면에서는 시간이 어긋나므로 쓰지 않음
  setInterval(function () {
    if (!el.loop.checked || app.metro || !yt.ready || cnt.counting || !isPlaying()) return;
    if (R.rec || (S.row && S.row.state === 'recording') || document.body.classList.contains('guest')) return;
    const end = getEnd();
    if (!end) return;
    const t = videoTime();
    if (t == null || t < end) return;
    tpSeekStart();
    startCount();
  }, 30);

  // ---------- 탭 템포 ----------
  let taps: number[] = [];
  el.tap.addEventListener('click', function () {
    const now = performance.now();
    if (taps.length && now - taps[taps.length - 1] > 2500) taps = [];
    taps.push(now);
    if (taps.length > 8) taps.shift();
    if (taps.length >= 2) {
      const avg = (taps[taps.length - 1] - taps[0]) / (taps.length - 1);
      // 탭한 박자는 지금 들리는 속도 기준이므로 재생 속도로 나눠 원곡 BPM으로 저장
      el.bpm.value = String(clamp(Math.round(60000 / avg / getRate()), 30, 300));
      onSettings();
    }
  });
}

export function initKeyboard(): void {
  document.addEventListener('keydown', function (e) {
    // 초대받은 참여자는 방장이 재생을 정하므로 단축키를 쓰지 않습니다.
    if (document.body.classList.contains('guest')) return;
    if ((e.code === 'KeyR' || e.code === 'Home') && !e.ctrlKey && !e.metaKey && !e.altKey) {
      if (isTextField(e.target)) return;
      e.preventDefault();
      if (!e.repeat) rewind();
      return;
    }
    if (e.code !== 'Space') return;
    if (e.repeat) {
      e.preventDefault();
      return;
    }
    // 글자를 입력하는 칸에서만 스페이스를 그대로 둡니다.
    if (isTextField(e.target)) return;
    e.preventDefault();
    const t = e.target as HTMLElement,
      tag = (t.tagName || '').toLowerCase();
    if (tag === 'button' || tag === 'select') t.blur();
    spaceAction();
  });
  // 버튼에 포커스가 있을 때 스페이스를 떼면 그 버튼이 눌리는 것을 막습니다.
  document.addEventListener('keyup', function (e) {
    if (e.code === 'Space' && ((e.target as HTMLElement).tagName || '').toLowerCase() === 'button') e.preventDefault();
  });
  // 유튜브 영상을 클릭하면 키 입력이 영상 쪽으로 넘어가므로, 포커스를 페이지로 되돌립니다.
  window.addEventListener('blur', function () {
    setTimeout(function () {
      const a = document.activeElement as HTMLElement | null;
      if (a && a.tagName === 'IFRAME') {
        a.blur();
        window.focus();
      }
    }, 0);
  });
}
