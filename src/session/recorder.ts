// ----- 녹음: 워클릿이 보내는 조각을 모아 WAV로 올림 -----
import { q, userName } from '../cloud/client';
import { cloud, sb } from '../cloud/state';
import { $, $input, downloadBlob } from '../lib/dom';
import { emit, on } from '../lib/bus';
import { errText, fmtTime } from '../lib/util';
import { encodeWav } from '../lib/wav';
import { au } from '../player/audio';
import { getOffset, getStart } from '../player/settings';
import { metroPlaying } from '../player/metro';
import { app, yt } from '../state';
import type { NewTrack } from '../types';
import { joinChunks, songStartOf, type Chunk } from './align';
import { loadTracks } from './mixer';
import { R, S, sessMsg, setMyStatus, type Recording } from './state';

// 소리 출력 + 입력 지연(초). 들은 박자에 맞춰 연주한 소리는 이만큼 늦게 녹음됩니다.
function latencyEstimate(): number {
  const ctx = au.ctx!;
  let inLat = 0;
  try {
    const s = R.stream!.getAudioTracks()[0].getSettings() as MediaTrackSettings & { latency?: number };
    inLat = Number(s.latency) || 0;
  } catch {}
  return (ctx.baseLatency || 0) + (ctx.outputLatency || 0) + inLat;
}

export function recBegin(take: number): void {
  const ctx = au.ctx!;
  R.rec = {
    take,
    chunks: [],
    t0: null,
    tDown: null,
    sr: ctx.sampleRate,
    vt: [],
    played: false,
    playAt: 0,
    stopping: false,
    lat: latencyEstimate(),
    metro: app.metro,
    start: app.metro ? 0 : getStart(),
  };
  R.node!.port.postMessage('start');
  clearInterval(R.vtTimer);
  // 녹음하는 동안 (AudioContext 시간, 영상 시간) 짝을 모아 둠 → 녹음과 영상의 정확한 관계 계산
  R.vtTimer = window.setInterval(() => {
    const r = R.rec,
      player = yt.player;
    if (!r || r.stopping) return;
    if (r.metro) {
      // 메트로놈은 같은 오디오 시계라 따로 맞출 필요가 없음
      if (metroPlaying()) r.played = true;
      return;
    }
    if (!player) return;
    let st: number;
    try {
      st = player.getPlayerState();
    } catch {
      return;
    }
    if (st !== 1) return;
    if (!r.played) {
      r.played = true;
      r.playAt = performance.now();
      return;
    }
    if (performance.now() - r.playAt < 700) return; // 재생 직후 흔들림은 버림
    let v: number;
    try {
      v = player.getCurrentTime();
    } catch {
      return;
    }
    if (Number.isFinite(v)) r.vt.push([ctx.currentTime, v]);
    if (r.vt.length > 6000) r.vt.splice(0, 1000);
  }, 50);
}
/** 워클릿에서 온 메시지 (녹음 조각 / 끝) */
export function onRecMsg(e: MessageEvent<Partial<Chunk> & { end?: boolean }>): void {
  const r = R.rec;
  if (!r) return;
  if (e.data && e.data.d) r.chunks.push(e.data as Chunk);
  else if (e.data && e.data.end && r.stopping) {
    R.rec = null;
    recFinish(r);
  }
}
/** 녹음을 끝내고 저장 */
export function recStop(): void {
  const r = R.rec;
  if (!r || r.stopping) return;
  r.stopping = true;
  clearInterval(R.vtTimer);
  try {
    R.node!.port.postMessage('stop');
  } catch {
    R.rec = null;
  }
  setMyStatus('저장 중');
}
/** 녹음을 버림 */
export function recAbort(): void {
  const r = R.rec;
  if (!r) return;
  R.rec = null;
  clearInterval(R.vtTimer);
  try {
    if (R.node) R.node.port.postMessage('stop');
  } catch {}
  setMyStatus(R.node ? '마이크 준비' : '대기');
}

async function recFinish(r: Recording): Promise<void> {
  const sr = r.sr;
  setMyStatus(R.node ? '마이크 준비' : '대기');
  const joined = joinChunks(r.chunks, sr, r.t0);
  if (!joined) {
    sessMsg('녹음된 소리가 없습니다 (마이크 확인).');
    return;
  }
  const { pcm, cut } = joined,
    n = pcm.length;
  if (n < sr * 1) {
    sessMsg('녹음이 너무 짧아 저장하지 않았습니다.');
    return;
  }
  const manual = (parseFloat($input('sessLat').value) || 0) / 1000;
  const songStart = songStartOf({ start: r.start, tDown: r.tDown, offsetMs: r.metro ? 0 : getOffset(), T0: cut / sr, vt: r.vt, lat: r.lat, manual });
  const blob = encodeWav(pcm, sr);
  const id = crypto.randomUUID ? crypto.randomUUID() : null;
  if (!id || !S.sid) {
    offerDownload(blob, r.take);
    return;
  }
  const row: NewTrack = {
    id,
    session_id: S.sid,
    take: r.take,
    name: userName(cloud.user),
    instrument: $input('sessInst').value.trim(),
    duration: n / sr,
    sample_rate: sr,
    song_start: songStart,
    path: S.sid + '/' + cloud.user!.id + '/' + id + '.wav',
  };
  S.pendingUpload = { blob, row };
  await uploadPending();
}
async function uploadPending(): Promise<void> {
  const p = S.pendingUpload;
  if (!p || !S.sid) return;
  if (p.blob.size > 50 * 1024 * 1024) {
    sessMsg('녹음 파일이 50MB를 넘어 올리지 못했습니다 — 이 기기에 저장합니다.');
    offerDownload(p.blob, p.row.take);
    S.pendingUpload = null;
    emit('sess:render');
    return;
  }
  setMyStatus('업로드 중');
  sessMsg('녹음 올리는 중… (' + (p.blob.size / 1048576).toFixed(1) + 'MB)');
  try {
    await q(sb().storage.from('recordings').upload(p.row.path, p.blob, { contentType: 'audio/wav', upsert: true }));
    try {
      await q(sb().from('tracks').insert(p.row));
    } catch (e) {
      if ((e as { code?: string }).code !== '23505') throw e; // 이미 들어감(다시 시도)
    }
    S.pendingUpload = null;
    sessMsg('테이크 ' + p.row.take + ' 녹음을 올렸어요 (' + fmtTime(p.row.duration) + ').');
    setMyStatus('업로드 완료');
    loadTracks();
  } catch (e) {
    sessMsg('업로드 실패: ' + errText(e) + ' — [업로드 다시 시도]를 누르세요.');
    setMyStatus('업로드 실패');
  }
  emit('sess:render');
}
const offerDownload = (blob: Blob, take: number): void => downloadBlob(blob, 'countin-take' + take + '.wav');

export function initRecorder(): void {
  // 영상이 끝나거나 사용자가 멈추면(메트로놈 포함) 녹음도 끝냄
  on('video:state', (st) => {
    const r = R.rec;
    if (!r || r.stopping) return;
    if (st === 0) recStop();
    else if (st === 2 && (r.metro || (r.played && (Date.now() - yt.playT > 6000 || yt.retries >= 3)))) recStop();
  });
  on('count:cancel', () => {
    if (R.rec && !R.rec.played && !R.rec.stopping) {
      recAbort();
      sessMsg('카운트를 취소해 이번 녹음은 버렸습니다.');
    }
  });
  $('retryUp').addEventListener('click', () => {
    uploadPending();
  });
}
