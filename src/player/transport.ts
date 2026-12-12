// ---------- 재생 기준: 유튜브 영상 또는 메트로놈 (합주방·믹서가 둘을 구분하지 않고 쓰도록) ----------
import { app, yt } from '../state';
import { metroPlaying, metroRewind, metroStop, metroTime } from './metro';
import { getStart } from './settings';
import { isPlaying } from './youtube';

/** 재생할 준비가 됐는지 */
export const tpReady = (): boolean => app.metro || yt.ready;
/** 재생 중인지 (영상은 버퍼링 포함) */
export const tpPlaying = (): boolean => (app.metro ? metroPlaying() : isPlaying());

/** 소리가 실제로 나가고 있을 때의 곡 시간(초). 멈춤·버퍼링이면 NaN */
export function tpTime(): number {
  if (app.metro) return metroPlaying() ? metroTime() : NaN;
  try {
    return yt.player!.getPlayerState() === 1 ? yt.player!.getCurrentTime() : NaN;
  } catch {
    return NaN;
  }
}
export function tpPause(): void {
  if (app.metro) return metroStop();
  yt.expectPlay = false;
  try {
    yt.player!.pauseVideo();
  } catch {}
}
/** 시작 위치로 (메트로놈은 0초) */
export function tpSeekStart(): void {
  if (app.metro) return metroRewind();
  try {
    yt.player!.pauseVideo();
    yt.player!.seekTo(getStart(), true);
  } catch {}
}
