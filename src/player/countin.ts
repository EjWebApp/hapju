// ---------- 카운트인 ----------
import { el } from '../lib/dom';
import { emit } from '../lib/bus';
import { app, cnt, yt } from '../state';
import { lamp, log, setGo, setStatus, showUnmute } from '../ui/status';
import { audio, click } from './audio';
import { drawBeats } from './beats';
import { metroStart, metroStop } from './metro';
import { getBeats, getBpm, getEffBpm, getOffset, getRate } from './settings';

export function cancelCount(): void {
  yt.expectPlay = false;
  if (!cnt.counting) return;
  cnt.counting = false;
  emit('count:cancel');
  cnt.timers.forEach(clearTimeout);
  cnt.timers = [];
  cnt.oscs.forEach((o) => {
    try {
      o.stop();
    } catch {}
  });
  cnt.oscs = [];
  if (app.metro) metroStop();
  el.overlay.classList.remove('on');
  drawBeats(0);
  setGo(false);
  lamp(app.metro || yt.ready ? 'ready' : 'standby');
  setStatus('취소됨');
}

/**
 * 카운트를 세고 영상을 재생합니다 (메트로놈 모드에서는 메트로놈이 이어서 울립니다).
 * @param leadSec 첫 박까지 기다릴 시간(초)
 * @param opt.rate1 재생 속도 1배 기준(합주방)
 * @returns 첫 박(t0)과 영상이 시작하는 박(tDown)의 AudioContext 시간
 */
export function startCount(leadSec?: number, opt?: { rate1?: boolean }): { t0: number; tDown: number } | null {
  if (!(app.metro || yt.ready) || cnt.counting) return null;
  const metro = app.metro;
  const rate1 = !!(opt && opt.rate1);
  yt.expectPlay = false;
  showUnmute(false);
  if (metro) metroStop();
  else
    try {
      yt.player!.pauseVideo();
    } catch {}
  const a = audio();
  emit('count:start');
  const n = getBeats(),
    eff = rate1 ? getBpm() : getEffBpm(),
    iv = 60 / eff,
    lead = leadSec != null ? leadSec : 0.12;
  const t0 = a.currentTime + lead;
  cnt.counting = true;
  setGo(true);
  lamp('counting');
  setStatus(
    (lead > 0.5 ? '곧 카운트 시작… (' : '카운트 중… (') +
      Math.round(eff) +
      ' BPM' +
      (!rate1 && Math.abs(getRate() - 1) > 0.001 ? ', ' + getRate() + '배속' : '') +
      ')',
  );
  drawBeats(0);

  for (let i = 0; i < n; i++) {
    cnt.oscs.push(click(t0 + i * iv, i === 0));
    cnt.timers.push(
      window.setTimeout(
        function () {
          el.overlay.classList.add('on');
          el.count.textContent = String(i + 1);
          el.count.classList.toggle('first', i === 0);
          el.count.classList.remove('pop');
          void el.count.offsetWidth;
          el.count.classList.add('pop');
          drawBeats(i + 1);
        },
        (lead + i * iv) * 1000,
      ),
    );
  }
  // n박이 끝난 다음 박(= 다음 마디 첫 박)에 영상 시작. 메트로놈은 오디오 시계에 바로 예약
  const playAt = Math.max(0, (lead + n * iv) * 1000 + getOffset());
  if (metro) metroStart(t0 + n * iv);
  else
    cnt.timers.push(
      window.setTimeout(function () {
        yt.expectPlay = true;
        yt.playT = Date.now();
        yt.retries = 0;
        log('playVideo 호출');
        try {
          yt.player!.unMute();
          yt.player!.playVideo();
        } catch {}
      }, playAt),
    );
  cnt.timers.push(
    window.setTimeout(
      function () {
        cnt.counting = false;
        cnt.timers = [];
        cnt.oscs = [];
        el.overlay.classList.remove('on');
        drawBeats(0);
        setGo(false);
        setStatus(metro ? '메트로놈 재생 중' : '재생 중');
      },
      (lead + n * iv) * 1000,
    ),
  );
  return { t0, tDown: t0 + n * iv };
}
