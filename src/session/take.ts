// ----- 테이크 시작 / 정지 -----
import { q } from '../cloud/client';
import { sb } from '../cloud/state';
import { $button, $input } from '../lib/dom';
import { errText } from '../lib/util';
import { au, audio } from '../player/audio';
import { cancelCount, startCount } from '../player/countin';
import { getStart } from '../player/settings';
import { isPlaying } from '../player/youtube';
import { cnt, yt } from '../state';
import type { SessionRow } from '../types';
import { liveShiftSec } from '../rtc/live';
import { syncClock } from './clock';
import { mixHalt } from './mixer';
import { recAbort, recBegin, recStop } from './recorder';
import { M, R, S, sessMsg, setMyStatus } from './state';

export interface TakeSignal {
  take: number;
  start_at?: string | null;
}
const one = <T>(row: T | T[]): T => (Array.isArray(row) ? row[0] : row);

/** 방장: 모두 함께 시작 */
export async function hostStart(): Promise<void> {
  if (!S.isHost) return;
  audio();
  if (!yt.ready) return sessMsg('영상이 준비되면 시작할 수 있어요.');
  if (R.rec) return sessMsg('녹음 중입니다. 먼저 정지하세요.');
  $button('sessStart').disabled = true;
  try {
    if (S.clockRtt < 0 || Date.now() - S.clockT > 60000) await syncClock();
    const r = one(await q<SessionRow | SessionRow[]>(sb().rpc('start_take', { sid: S.sid, lead_ms: 4000 })));
    if (S.ch) S.ch.send({ type: 'broadcast', event: 'take', payload: { take: r.take, start_at: r.start_at } });
    S.row = r;
    onTake({ take: r.take, start_at: r.start_at });
  } catch (e) {
    sessMsg('시작하지 못했습니다: ' + errText(e));
  } finally {
    $button('sessStart').disabled = false;
  }
}
/** 방장: 모두 정지 / 참여자: 내 녹음 정지 */
export async function hostOrSelfStop(): Promise<void> {
  if (S.isHost && S.row && S.row.state === 'recording') {
    try {
      const r = one(await q<SessionRow | SessionRow[]>(sb().rpc('stop_take', { sid: S.sid })));
      S.row = r;
      if (S.ch) S.ch.send({ type: 'broadcast', event: 'stop', payload: { take: r.take } });
    } catch (e) {
      sessMsg('정지 신호를 보내지 못했습니다: ' + errText(e));
    }
  }
  onStopSignal(null);
}
/** 시작 신호를 받음 (실시간 방송 또는 방 정보 변경으로 — 한 테이크는 한 번만 처리) */
export function onTake(p: TakeSignal | null): void {
  if (!S.sid || !p || !(p.take > S.handledTake)) return;
  S.handledTake = p.take;
  // 실시간 합주에서 순서가 뒤인 사람은 앞사람의 소리가 도착하는 만큼 늦게 시작
  runTake(p.take, (Date.parse(p.start_at || '') - S.clockOff - Date.now()) / 1000 + liveShiftSec(), false);
}
// solo: 혼자 쌓기 녹음 (다른 사람과 동시에 시작하지 않음)
function runTake(take: number, lead: number, solo: boolean): void {
  if (!yt.ready) {
    sessMsg('영상이 준비되지 않아 테이크 ' + take + '에 못 들어갔어요.');
    return;
  }
  if (lead < 0.25) {
    sessMsg('시작 신호가 늦게 도착해 테이크 ' + take + '는 건너뜁니다 (네트워크 확인).');
    return;
  }
  if (R.rec) recAbort();
  if (cnt.counting) cancelCount();
  mixHalt();
  try {
    yt.player!.setPlaybackRate(1);
  } catch {}
  try {
    yt.player!.pauseVideo();
    yt.player!.seekTo(getStart(), true);
  } catch {}
  const recWant = $input('recWant').checked;
  const recOn = (solo || recWant) && !!R.node;
  if (recOn) recBegin(take);
  const t = startCount(lead, { rate1: true });
  if (!t) {
    if (R.rec) recAbort();
    return;
  }
  if (R.rec) {
    R.rec.t0 = t.t0;
    R.rec.tDown = t.tDown;
  }
  if (au.ctx && au.ctx.state !== 'running') sessMsg('소리가 꺼져 있어요 — 화면을 한 번 누르세요.');
  else
    sessMsg(
      (solo ? '혼자 쌓기 녹음' : '테이크 ' + take) +
        ' — ' +
        lead.toFixed(1) +
        '초 뒤 카운트 시작' +
        (recOn ? ' · 녹음 중' : recWant ? ' · 마이크가 꺼져 있어 녹음 안 함' : '') +
        (M.on && M.buf.size ? ' · 기존 트랙 ' + M.buf.size + '개 함께 들림' : ''),
    );
  setMyStatus(recOn ? '녹음 중' : '함께 재생');
}
/** 먼저 녹음된 트랙을 들으며 나 혼자 한 트랙 더 녹음 */
export function soloTake(): void {
  audio();
  if (!R.node) return sessMsg('먼저 마이크를 켜세요.');
  if (R.rec || cnt.counting) return sessMsg('이미 진행 중입니다.');
  if (S.row!.state === 'recording') return sessMsg('방 전체 테이크가 진행 중이에요.');
  runTake(Math.max(1, S.row!.take), 1.0, true);
}
export function onStopSignal(p: TakeSignal | null): void {
  if (R.rec && (!p || R.rec.take <= p.take)) recStop();
  if (cnt.counting) cancelCount();
  try {
    if (isPlaying()) yt.player!.pauseVideo();
  } catch {}
}
