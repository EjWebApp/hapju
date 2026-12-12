// ---------- 유튜브 플레이어 ----------
import { $, el } from '../lib/dom';
import { emit } from '../lib/bus';
import { app, cnt, yt } from '../state';
import { enable, lamp, log, setStatus, showUnmute } from '../ui/status';
import { cancelCount } from './countin';
import { getRate, getStart, updateEff } from './settings';

const STATE: Record<string, string> = { '-1': 'UNSTARTED', '0': 'ENDED', '1': 'PLAYING', '2': 'PAUSED', '3': 'BUFFERING', '5': 'CUED' };

function finishPrime(): void {
  if (!yt.priming) return;
  yt.priming = false;
  clearTimeout(yt.primeTimer);
  try {
    yt.player!.pauseVideo();
    yt.player!.seekTo(getStart(), true);
    yt.player!.unMute();
  } catch {}
  yt.ready = true;
  enable(true);
  lamp('ready');
  try {
    app.curTitle = ((yt.player as unknown as { getVideoData(): { title?: string } | null }).getVideoData() || {}).title || '';
  } catch {
    app.curTitle = '';
  }
  emit('video:ready');
  updateEff();
  setStatus('준비 완료 — [카운트 후 재생]을 누르세요.');
}

// 미리 음소거로 잠깐 재생해 버퍼를 채워 두면, 카운트 직후 지연 없이 시작됩니다.
function prime(): void {
  yt.priming = true;
  setStatus('영상 준비 중…');
  try {
    yt.player!.mute();
    yt.player!.playVideo();
  } catch {}
  yt.primeTimer = window.setTimeout(finishPrime, 4000);
}

// 재생을 시작한 직후 영상이 스스로 멈추면(자동재생 정책/버퍼링 등) 몇 번 다시 재생을 시도합니다.
function onState(e: YT.OnStateChangeEvent): void {
  const st = e.data as number;
  log('state ' + (STATE[st] || st));
  if (!app.metro) emit('video:state', st); // 메트로놈 모드에서는 가려진 영상의 상태를 알리지 않음
  if (yt.ready && !yt.priming && !cnt.counting) {
    if (st === 1 || st === 3) lamp('playing');
    else if (st === 0 || st === 2 || st === 5) lamp('ready');
  }
  if (yt.priming && st === YT.PlayerState.PLAYING) finishPrime();
  if (!yt.expectPlay) return;
  if (st === 0) {
    yt.expectPlay = false;
    return;
  }
  if ((st === 2 || st === -1 || st === 5) && Date.now() - yt.playT < 6000 && yt.retries < 3) {
    yt.retries++;
    log('멈춤 감지 → 재시도 ' + yt.retries);
    setTimeout(function () {
      if (!yt.expectPlay) return;
      try {
        if (yt.retries >= 2) {
          yt.player!.mute();
          showUnmute(true);
          setStatus('소리 재생이 막혀 음소거로 재생합니다. [소리 켜기]를 누르세요.');
        }
        yt.player!.playVideo();
      } catch {}
    }, 200);
  }
}
function onAutoplayBlocked(): void {
  log('autoplay blocked');
  try {
    yt.player!.mute();
    yt.player!.playVideo();
  } catch {}
  showUnmute(true);
  setStatus('브라우저가 소리 재생을 막아 음소거로 재생합니다. [소리 켜기]를 누르세요.');
}
function onError(e: YT.OnErrorEvent): void {
  log('error ' + e.data);
  const map: Record<number, string> = {
    2: '링크가 올바르지 않습니다.',
    5: '이 영상은 재생할 수 없습니다.',
    100: '영상을 찾을 수 없습니다(삭제/비공개).',
    101: '소유자가 외부 재생을 막아 둔 영상입니다.',
    150: '소유자가 외부 재생을 막아 둔 영상입니다.',
    153: '유튜브가 재생을 거부했습니다(오류 153). file:// 대신 http(s) 주소로 열어 주세요.',
  };
  yt.priming = false;
  clearTimeout(yt.primeTimer);
  yt.ready = false;
  enable(false);
  lamp('error');
  setStatus(map[e.data] || '재생 오류 (코드 ' + e.data + ')');
}

export function loadVideo(id: string, start: number): void {
  cancelCount();
  yt.ready = false;
  enable(false);
  lamp('loading');
  const vidChanged = id !== app.curVid;
  app.curVid = id;
  app.curTitle = '';
  emit('video:load', id, vidChanged);
  $<HTMLButtonElement>('saveSong').disabled = false;
  el.placeholder.style.display = 'none';
  if (!yt.apiReady) {
    yt.pendingLoad = { id, start };
    setStatus('유튜브 API 로딩 중…');
    return;
  }
  if (yt.player && yt.player.cueVideoById) {
    yt.player.cueVideoById({ videoId: id, startSeconds: start });
    setTimeout(prime, 300);
    return;
  }
  yt.player = new YT.Player('player', {
    videoId: id,
    width: '100%',
    height: '100%',
    playerVars: { start: Math.floor(start), playsinline: 1, rel: 0, origin: location.origin },
    // onAutoplayBlocked 는 타입 정의에 아직 없음
    events: { onReady: prime, onPlaybackRateChange: updateEff, onStateChange: onState, onError: onError, onAutoplayBlocked: onAutoplayBlocked } as YT.Events,
  });
}

export function isPlaying(): boolean {
  try {
    const st = yt.player!.getPlayerState() as number;
    return st === 1 || st === 3;
  } catch {
    return false;
  }
}

// 유튜브 getCurrentTime()은 띄엄띄엄 갱신되므로 재생 중에는 그 사이를 보간합니다.
let tRaw = -1,
  tBase = 0,
  tAt = 0;
export function videoTime(): number | null {
  let raw: number;
  try {
    raw = yt.player!.getCurrentTime();
  } catch {
    return null;
  }
  if (!Number.isFinite(raw)) return null;
  const now = performance.now();
  if (raw !== tRaw) {
    tRaw = raw;
    tBase = raw;
    tAt = now;
  }
  if (!isPlaying()) return raw;
  return tBase + Math.min(1, (now - tAt) / 1000) * getRate();
}

export function initYouTube(): void {
  (window as unknown as { onYouTubeIframeAPIReady: () => void }).onYouTubeIframeAPIReady = function () {
    yt.apiReady = true;
    if (yt.pendingLoad) {
      const p = yt.pendingLoad;
      yt.pendingLoad = null;
      loadVideo(p.id, p.start);
    }
  };
  const s = document.createElement('script');
  s.src = 'https://www.youtube.com/iframe_api';
  s.onerror = () => setStatus('유튜브 API를 불러오지 못했습니다. 네트워크/광고 차단 설정을 확인하세요.');
  document.head.appendChild(s);

  $('unmuteBtn').addEventListener('click', function () {
    try {
      yt.player!.unMute();
    } catch {}
    showUnmute(false);
    setStatus('소리 켬');
  });
}
