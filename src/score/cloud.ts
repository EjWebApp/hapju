// 악보 파일 클라우드 동기화 (Supabase scores 테이블: user_id, vid, name, kind, gz, b64, updated_at)
import { onCloudErr, q } from '../cloud/client';
import { cloud } from '../cloud/state';
import { emit } from '../lib/bus';
import { packScore, unpackScore } from '../lib/bytes';
import { errText, isPermErr, isVid } from '../lib/util';
import type { ScoreEntry } from '../types';
import { setStatus } from '../ui/status';
import { scoreAll, scoreDelLocal, scorePutLocal } from './db';

const MAX_SCORE_B64 = 4000000;

function cloudScoreUp(v: ScoreEntry): void {
  if (!cloud.user) return;
  const uid = cloud.user.id;
  cloud.scoreUp.add(v.vid);
  packScore(v.data)
    .then((p) => {
      if (p.b64.length > MAX_SCORE_B64) {
        setStatus('악보 파일이 너무 커서 클라우드에는 저장하지 못했습니다 (이 기기에만 저장됨).');
        return;
      }
      return q(
        cloud
          .sb!.from('scores')
          .upsert({ user_id: uid, vid: v.vid, name: String(v.name || '악보'), kind: p.kind, gz: p.gz, b64: p.b64, updated_at: v.updatedAt || Date.now() }),
      ).then(() => {
        cloud.scoreUnsynced.delete(v.vid);
      });
    })
    .catch((e) => {
      cloud.scoreUnsynced.add(v.vid);
      setStatus('악보 클라우드 저장 실패: ' + errText(e));
    })
    .finally(() => cloud.scoreUp.delete(v.vid));
}
function cloudScoreDel(vid: string): void {
  if (!cloud.user) return;
  cloud.scoreUnsynced.delete(vid);
  q(cloud.sb!.from('scores').delete().eq('user_id', cloud.user.id).eq('vid', vid)).catch((e) => setStatus('악보 클라우드 삭제 실패: ' + errText(e)));
}

// 이 기기에 저장 + 로그인 중이면 클라우드에도 반영
export const scorePut = (entry: ScoreEntry): Promise<void> => {
  const v = Object.assign({}, entry, { updatedAt: Date.now() });
  return scorePutLocal(v).then(() => {
    cloudScoreUp(v);
  });
};
export const scoreDel = (vid: string): Promise<void> =>
  scoreDelLocal(vid).then(() => {
    cloudScoreDel(vid);
  });

// 악보는 크기가 커서 실시간 알림 대신 목록(vid, updated_at)만 비교해 필요한 것만 받습니다.
async function syncScores(first: boolean): Promise<void> {
  if (!cloud.user || !window.indexedDB) return;
  const uid = cloud.user.id,
    same = () => !!cloud.user && cloud.user.id === uid;
  const rows = await q<{ vid: string; updated_at: number }[]>(cloud.sb!.from('scores').select('vid,updated_at').eq('user_id', uid));
  if (!same()) return;
  const remote = new Map((rows || []).map((r) => [r.vid, +r.updated_at || 0]));
  const local = (await scoreAll().catch(() => [] as ScoreEntry[])) || [];
  const byVid = new Map(local.map((v) => [v.vid, v]));
  const changed: string[] = [];
  for (const [vid, ts] of remote) {
    if (!isVid(vid)) continue;
    const l = byVid.get(vid);
    if (l && (l.updatedAt || 0) > ts) {
      cloudScoreUp(l);
      continue;
    }
    if (l && (l.updatedAt || 0) === ts) continue;
    try {
      const d = await q(cloud.sb!.from('scores').select('name,kind,gz,b64,updated_at').eq('user_id', uid).eq('vid', vid).maybeSingle());
      if (!d || !same()) continue;
      const data = await unpackScore(d);
      if (!same()) return;
      await scorePutLocal({ vid, name: String(d.name || '악보'), data, updatedAt: +d.updated_at || 0 });
      changed.push(vid);
    } catch {}
  }
  for (const v of local) {
    if (remote.has(v.vid)) continue;
    if (first || cloud.scoreUnsynced.has(v.vid))
      cloudScoreUp(v); // 이 기기에만 있는 악보 올리기
    else if (!cloud.scoreUp.has(v.vid) && same()) {
      await scoreDelLocal(v.vid).catch(() => {}); // 다른 기기에서 지움
      changed.push(v.vid);
    }
  }
  if (changed.length) emit('scores:changed', changed);
}
export function syncScoresSoon(first: boolean): void {
  syncScores(first).catch((e) => {
    if (isPermErr(e)) onCloudErr(e);
  });
}
