// ----- 서버 시계 맞추기: 왕복 시간이 가장 짧은 측정값 사용 -----
import { q } from '../cloud/client';
import { sb } from '../cloud/state';
import { emit } from '../lib/bus';
import { bestClockSample } from './align';
import { S } from './state';

export async function syncClock(): Promise<void> {
  const samples: { rtt: number; off: number }[] = [];
  for (let i = 0; i < 6; i++) {
    const t0 = Date.now();
    let s: unknown;
    try {
      s = await q(sb().rpc('server_now'));
    } catch {
      continue;
    }
    const t1 = Date.now();
    samples.push({ rtt: t1 - t0, off: Number(s) - (t0 + t1) / 2 });
  }
  const best = bestClockSample(samples);
  if (best) {
    S.clockOff = best.off;
    S.clockRtt = best.rtt;
    S.clockT = Date.now();
    if (S.sid) emit('sess:render');
  }
}
