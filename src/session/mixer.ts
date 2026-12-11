// ----- 트랙 믹서: 영상 재생 위치에 맞춰 녹음 트랙을 함께 들려줌 -----
import { q } from '../cloud/client';
import { cloud, sb } from '../cloud/state';
import { $, $input, btn } from '../lib/dom';
import { clamp, errText, fmtTime } from '../lib/util';
import { au, audio } from '../player/audio';
import { getRate } from '../player/settings';
import { cnt, yt } from '../state';
import type { TrackRow } from '../types';
import { M, S, sessMsg } from './state';

let tracksT = 0;
export function loadTracksSoon(): void {
  clearTimeout(tracksT);
  tracksT = window.setTimeout(loadTracks, 250);
}
export function loadTracks(): void {
  const sid = S.sid;
  if (!sid) return;
  q<TrackRow[]>(sb().from('tracks').select('*').eq('session_id', sid).order('take').order('created_at'))
    .then((rows) => {
      if (S.sid !== sid) return;
      S.tracks = rows || [];
      const ids = new Set(S.tracks.map((t) => t.id));
      [...M.buf.keys()].forEach((k) => {
        if (!ids.has(k)) {
          M.buf.delete(k);
          const g = M.gains.get(k);
          if (g) {
            g.disconnect();
            M.gains.delete(k);
          }
        }
      });
      [...M.solo].forEach((k) => {
        if (!ids.has(k)) M.solo.delete(k);
      });
      if (S.tracks.length && !M.on && !M.userSet) {
        // 먼저 녹음된 트랙을 들으며 연주
        M.on = true;
        $input('mixOn').checked = true;
      }
      renderTracks(true);
      if (M.on) loadBuffers();
    })
    .catch((e) => sessMsg('트랙 목록 오류: ' + errText(e)));
}
/** 다른 사람이 바꾼 믹스 값 반영 */
export function onTrackRow(row: TrackRow | null): void {
  const t = row && S.tracks.find((x) => x.id === row.id);
  if (!row || !t) return;
  if (M.saveT[t.id]) return; // 내가 바꾸는 중이면 내 값을 유지
  Object.assign(t, { gain: row.gain, muted: row.muted, offset_ms: row.offset_ms });
  renderTracks(false);
  mixGains();
}
function loadBuffers(): void {
  const a = audio();
  S.tracks.forEach((t) => {
    if (M.buf.has(t.id) || M.loading.has(t.id)) return;
    M.loading.add(t.id);
    renderTracks(false);
    q<Blob>(sb().storage.from('recordings').download(t.path))
      .then((blob) => blob.arrayBuffer())
      .then((ab) => new Promise<AudioBuffer>((res, rej) => a.decodeAudioData(ab, res, rej)))
      .then((buf) => {
        if (S.tracks.some((x) => x.id === t.id)) M.buf.set(t.id, buf);
      })
      .catch((e) => sessMsg('트랙을 불러오지 못했습니다 (' + (t.name || '') + '): ' + errText(e)))
      .finally(() => {
        M.loading.delete(t.id);
        renderTracks(false);
      });
  });
}

const trackAudible = (t: TrackRow): boolean => !t.muted && (!M.solo.size || M.solo.has(t.id));
function mixGain(t: TrackRow): GainNode {
  const ctx = au.ctx!;
  let g = M.gains.get(t.id);
  if (!g) {
    if (!M.master) {
      M.master = ctx.createGain();
      M.master.connect(ctx.destination);
    }
    g = ctx.createGain();
    g.connect(M.master);
    M.gains.set(t.id, g);
  }
  g.gain.setTargetAtTime(trackAudible(t) ? Math.max(0, +t.gain || 0) : 0, ctx.currentTime, 0.015);
  return g;
}
function mixGains(): void {
  if (au.ctx)
    S.tracks.forEach((t) => {
      if (M.gains.has(t.id)) mixGain(t);
    });
}
const mixSig = (rate: number): string =>
  S.tracks
    .filter((t) => M.buf.has(t.id))
    .map((t) => t.id + ':' + t.offset_ms + ':' + t.song_start)
    .join(',') +
  '|' +
  rate;

export function mixHalt(): void {
  M.srcs.forEach((s) => {
    try {
      s.stop();
    } catch {}
    try {
      s.disconnect();
    } catch {}
  });
  M.srcs = [];
  M.running = false;
  M.bad = 0;
}
function mixStart(vt: number, rate: number, sig: string): void {
  const ctx = au.ctx!;
  const ct0 = ctx.currentTime + 0.06,
    vt0 = vt + 0.06 * rate;
  S.tracks.forEach((t) => {
    const b = M.buf.get(t.id);
    if (!b) return;
    const pos = vt0 - t.song_start - (+t.offset_ms || 0) / 1000;
    if (pos >= b.duration) return;
    const s = ctx.createBufferSource();
    s.buffer = b;
    s.playbackRate.value = rate;
    s.connect(mixGain(t));
    if (pos >= 0) s.start(ct0, pos);
    else s.start(ct0 - pos / rate);
    M.srcs.push(s);
  });
  M.running = true;
  M.vt0 = vt0;
  M.ct0 = ct0;
  M.sig = sig;
  M.bad = 0;
}
// 영상 위치를 따라가며 트랙 재생 (어긋나면 다시 맞춤)
function mixTick(): void {
  const ctx = au.ctx,
    player = yt.player;
  if (!M.on || !S.sid || !player || !yt.ready || !ctx || cnt.counting) {
    if (M.running) mixHalt();
    return;
  }
  let st: number,
    vt = NaN;
  try {
    st = player.getPlayerState();
    vt = player.getCurrentTime();
  } catch {
    st = -1;
  }
  if (st !== 1 || !Number.isFinite(vt)) {
    if (M.running) mixHalt();
    return;
  }
  const rate = getRate(),
    sig = mixSig(rate);
  if (M.running && sig === M.sig) {
    const exp = M.vt0 + (ctx.currentTime - M.ct0) * rate;
    if (Math.abs(exp - vt) < 0.08) {
      M.bad = 0;
      return;
    }
    if (++M.bad < 3) return;
  }
  mixHalt();
  if (ctx.state === 'running') mixStart(vt, rate, sig);
}

function saveMix(t: TrackRow): void {
  clearTimeout(M.saveT[t.id]);
  M.saveT[t.id] = window.setTimeout(() => {
    q(sb().from('tracks').update({ gain: +t.gain, muted: !!t.muted, offset_ms: +t.offset_ms }).eq('id', t.id))
      .catch((e) => sessMsg('믹스 저장 실패: ' + errText(e)))
      .finally(() => {
        delete M.saveT[t.id];
      });
  }, 400);
}
function deleteTrack(t: TrackRow): void {
  q(sb().storage.from('recordings').remove([t.path]))
    .catch(() => {})
    .then(() => q(sb().from('tracks').delete().eq('id', t.id)))
    .then(loadTracks)
    .catch((e) => sessMsg('트랙 삭제 실패: ' + errText(e)));
}

export function renderTracks(rebuild: boolean): void {
  const ul = $('tracks'),
    me = cloud.user && cloud.user.id;
  $('trackCount').textContent = 'Tracks · ' + S.tracks.length;
  const keys = S.tracks.map((t) => t.id).join(',');
  if (!rebuild && ul.dataset.keys === keys) {
    // 값만 갱신 (조작 중인 칸은 그대로)
    S.tracks.forEach((t) => {
      const li = ul.querySelector('[data-id="' + t.id + '"]');
      if (!li) return;
      const g = li.querySelector<HTMLInputElement>('.tg')!,
        o = li.querySelector<HTMLInputElement>('.to')!;
      if (document.activeElement !== g) g.value = String(t.gain);
      if (document.activeElement !== o) o.value = String(Math.round(+t.offset_ms || 0));
      li.querySelector('.tm')!.setAttribute('aria-pressed', String(!!t.muted));
      li.querySelector('.ts')!.setAttribute('aria-pressed', String(M.solo.has(t.id)));
      li.querySelector('.tgv')!.textContent = String(Math.round(t.gain * 100));
      li.querySelector('.tst')!.textContent = M.buf.has(t.id) ? '' : M.loading.has(t.id) ? '불러오는 중…' : M.on ? '대기' : '';
      const d = li.querySelector('.del');
      if (d) d.textContent = S.armed === t.id ? '삭제 확인' : '삭제';
    });
    return;
  }
  ul.dataset.keys = keys;
  ul.textContent = '';
  if (!S.tracks.length) {
    const li = document.createElement('li');
    li.className = 'empty';
    li.textContent = '아직 녹음이 없어요. 마이크를 켜고 방장이 [모두 함께 시작]을 누르면 각자 녹음돼요.';
    ul.appendChild(li);
    return;
  }
  S.tracks.forEach((t) => {
    const li = document.createElement('li');
    li.className = 'trk';
    li.dataset.id = t.id;
    const h = document.createElement('div');
    h.className = 'trk-h';
    const nm = document.createElement('b');
    nm.textContent = (t.instrument ? t.instrument + ' · ' : '') + (t.name || '참여자');
    const meta = document.createElement('span');
    meta.className = 'mono';
    meta.textContent = 'T' + t.take + ' · ' + fmtTime(t.duration);
    const stt = document.createElement('span');
    stt.className = 'tst';
    const m = btn('M', 'tb tm', () => {
      t.muted = !t.muted;
      mixGains();
      saveMix(t);
      renderTracks(false);
    });
    m.title = '음소거';
    const s = btn('S', 'tb ts', () => {
      if (M.solo.has(t.id)) M.solo.delete(t.id);
      else M.solo.add(t.id);
      mixGains();
      renderTracks(false);
    });
    s.title = '솔로 (나만 듣기)';
    h.append(nm, meta, stt, m, s);
    if (t.user_id === me || S.isHost) {
      h.appendChild(
        btn(S.armed === t.id ? '삭제 확인' : '삭제', 'del', () => {
          if (S.armed === t.id) {
            S.armed = null;
            deleteTrack(t);
          } else {
            S.armed = t.id;
            renderTracks(false);
          }
        }),
      );
    }
    const c = document.createElement('div');
    c.className = 'trk-c';
    const g = document.createElement('input');
    g.type = 'range';
    g.min = '0';
    g.max = '1.5';
    g.step = '0.05';
    g.className = 'tg';
    g.value = String(t.gain);
    g.setAttribute('aria-label', '볼륨');
    const gv = document.createElement('span');
    gv.className = 'tgv mono';
    g.addEventListener('input', () => {
      t.gain = parseFloat(g.value);
      gv.textContent = String(Math.round(t.gain * 100));
      mixGains();
      saveMix(t);
    });
    const o = document.createElement('input');
    o.type = 'number';
    o.step = '5';
    o.className = 'to field';
    o.value = String(Math.round(+t.offset_ms || 0));
    o.title = '싱크(ms): 이 트랙이 늦게 들리면 −, 빠르면 +';
    o.setAttribute('aria-label', '싱크 ms');
    const setOff = (v: number) => {
      t.offset_ms = clamp(Math.round(v), -5000, 5000);
      o.value = String(t.offset_ms);
      saveMix(t);
    };
    o.addEventListener('change', () => setOff(parseFloat(o.value) || 0));
    const mn = btn('−10', 'tb', () => setOff((+t.offset_ms || 0) - 10)),
      pl = btn('+10', 'tb', () => setOff((+t.offset_ms || 0) + 10));
    const ms = document.createElement('span');
    ms.className = 'cap';
    ms.textContent = 'ms';
    c.append(g, gv, mn, o, ms, pl);
    li.append(h, c);
    ul.appendChild(li);
  });
  renderTracks(false);
}

export function initMixer(): void {
  setInterval(mixTick, 100);
  $input('mixOn').addEventListener('change', function () {
    M.on = this.checked;
    M.userSet = true;
    if (M.on) {
      audio();
      loadBuffers();
    } else mixHalt();
    renderTracks(false);
  });
  $input('vidVol').addEventListener('input', function () {
    $('vidVolV').textContent = this.value;
    try {
      if (yt.player) yt.player.setVolume(+this.value);
    } catch {}
  });
  $('vidVolV').textContent = $input('vidVol').value;
}
