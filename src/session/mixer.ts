// ----- 트랙 믹서: 영상(또는 메트로놈) 재생 위치에 맞춰 녹음 트랙을 함께 들려줌 -----
import { q } from '../cloud/client';
import { cloud, sb } from '../cloud/state';
import { $, $button, $input, btn, downloadBlob } from '../lib/dom';
import { clamp, errText, fmtTime } from '../lib/util';
import { encodeWav } from '../lib/wav';
import { au, audio } from '../player/audio';
import { getRate } from '../player/settings';
import { tpPause, tpPlaying, tpReady, tpTime } from '../player/transport';
import { app, cnt, yt } from '../state';
import type { TrackRow } from '../types';
import { mixdown, toMono, type MixPart } from './mixdown';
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
/** 트랙 소리를 받아 풀어 둠 (받는 중이면 같은 요청을 함께 기다림) */
const fetching = new Map<string, Promise<AudioBuffer | null>>();
function fetchBuf(t: TrackRow): Promise<AudioBuffer | null> {
  const have = M.buf.get(t.id);
  if (have) return Promise.resolve(have);
  let p = fetching.get(t.id);
  if (p) return p;
  const a = audio();
  M.loading.add(t.id);
  renderTracks(false);
  p = q<Blob>(sb().storage.from('recordings').download(t.path))
    .then((blob) => blob.arrayBuffer())
    .then((ab) => new Promise<AudioBuffer>((res, rej) => a.decodeAudioData(ab, res, rej)))
    .then((buf) => {
      if (S.tracks.some((x) => x.id === t.id)) M.buf.set(t.id, buf);
      return buf;
    })
    .catch((e) => {
      sessMsg('트랙을 불러오지 못했습니다 (' + (t.name || '') + '): ' + errText(e));
      return null;
    })
    .finally(() => {
      fetching.delete(t.id);
      M.loading.delete(t.id);
      renderTracks(false);
    });
  fetching.set(t.id, p);
  return p;
}
function loadBuffers(): void {
  S.tracks.forEach((t) => {
    fetchBuf(t);
  });
}

/** 지금 믹서에서 들리는 트랙(음소거·솔로·볼륨·싱크 반영)을 한 트랙 WAV 로 합쳐 저장. 유튜브 소리는 들어가지 않음 */
let mixingDown = false;
async function mixdownSave(): Promise<void> {
  if (mixingDown || !S.sid) return;
  const sid = S.sid,
    list = S.tracks.filter((t) => trackAudible(t) && +t.gain > 0);
  if (!list.length) return sessMsg('합칠 트랙이 없어요 (음소거·솔로 확인).');
  mixingDown = true;
  $button('mixDown').disabled = true;
  sessMsg('트랙 ' + list.length + '개를 합치는 중…');
  try {
    const bufs = await Promise.all(list.map(fetchBuf));
    if (S.sid !== sid) return;
    const sr = audio().sampleRate;
    const parts: MixPart[] = [];
    list.forEach((t, i) => {
      const b = bufs[i];
      if (!b) return;
      const ch: Float32Array[] = [];
      for (let c = 0; c < b.numberOfChannels; c++) ch.push(b.getChannelData(c));
      parts.push({ pcm: toMono(ch), start: t.song_start + (+t.offset_ms || 0) / 1000, gain: +t.gain });
    });
    const mix = mixdown(parts, sr);
    if (!mix) return sessMsg('합칠 소리가 없습니다.');
    downloadBlob(encodeWav(mix.pcm, sr), 'hapju-' + S.row!.code + '-mix.wav');
    sessMsg(
      '트랙 ' +
        parts.length +
        '개를 한 트랙으로 합쳐 저장했어요 (' +
        fmtTime(mix.pcm.length / sr) +
        (app.metro ? ', 곡 ' : ', 영상 ') +
        mix.start.toFixed(2) +
        '초 지점부터' +
        (mix.scale < 1 ? ', 소리가 넘쳐 ' + Math.round(mix.scale * 100) + '%로 줄임' : '') +
        (parts.length < list.length ? ', 못 불러온 트랙 ' + (list.length - parts.length) + '개 제외' : '') +
        '). ' +
        (app.metro ? '메트로놈' : '유튜브') +
        ' 소리는 들어 있지 않아요.',
    );
  } catch (e) {
    sessMsg('합치지 못했습니다: ' + errText(e));
  } finally {
    mixingDown = false;
    $button('mixDown').disabled = false;
  }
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
// ----- 미리듣기: 영상·메트로놈 없이 트랙만 바로 재생 -----
/** id: 듣고 있는 트랙 id, 'all' 이면 모두 함께, null 이면 꺼짐 */
const pv = {
  id: null as string | null,
  srcs: [] as AudioBufferSourceNode[],
  gain: null as GainNode | null,
  timer: 0,
  /** 재생을 누른 순서 (불러오는 사이에 다른 걸 누르면 앞의 것은 버림) */
  seq: 0,
};

export function previewStop(): void {
  pv.seq++;
  clearTimeout(pv.timer);
  pv.srcs.forEach((s) => {
    try {
      s.stop();
    } catch {}
    try {
      s.disconnect();
    } catch {}
  });
  pv.srcs = [];
  if (pv.gain) {
    pv.gain.disconnect();
    pv.gain = null;
  }
  if (pv.id !== null) {
    pv.id = null;
    renderPreview();
  }
}

async function preview(id: string): Promise<void> {
  const again = pv.id === id;
  previewStop();
  if (again) return; // 같은 버튼을 다시 누르면 정지
  const ctx = audio();
  // 메인 재생 중이면 멈추고 트랙만 듣기
  if (tpPlaying()) tpPause();
  mixHalt();
  const seq = pv.seq;
  pv.id = id;
  renderPreview();
  const list = id === 'all' ? S.tracks.filter(trackAudible) : S.tracks.filter((t) => t.id === id);
  if (!list.length) {
    previewStop();
    return sessMsg('들을 트랙이 없어요 (음소거·솔로 확인).');
  }
  const bufs = await Promise.all(list.map(fetchBuf));
  if (seq !== pv.seq) return;
  // 모두 함께: 녹음된 곡 위치(+싱크)대로 맞춰서, 가장 먼저 시작하는 트랙부터
  const at = (t: TrackRow) => (id === 'all' ? t.song_start + (+t.offset_ms || 0) / 1000 : 0);
  const ok = list.filter((_, i) => bufs[i]);
  if (!ok.length) return previewStop();
  const base = Math.min(...ok.map(at));
  const ct0 = ctx.currentTime + 0.06;
  let end = 0;
  if (id !== 'all') {
    // 한 트랙 듣기는 음소거·솔로와 상관없이 그 트랙 볼륨으로
    pv.gain = ctx.createGain();
    pv.gain.gain.value = Math.max(0, +list[0].gain || 0);
    pv.gain.connect(ctx.destination);
  }
  list.forEach((t, i) => {
    const b = bufs[i];
    if (!b) return;
    const s = ctx.createBufferSource();
    s.buffer = b;
    s.connect(pv.gain || mixGain(t));
    const d = at(t) - base;
    s.start(ct0 + d);
    end = Math.max(end, d + b.duration);
    pv.srcs.push(s);
  });
  pv.timer = window.setTimeout(previewStop, (end + 0.2) * 1000);
}

/** 한 트랙 듣기 중 볼륨 슬라이더를 움직이면 바로 반영 */
function previewGain(t: TrackRow): void {
  if (pv.gain && pv.id === t.id && au.ctx) pv.gain.gain.setTargetAtTime(Math.max(0, +t.gain || 0), au.ctx.currentTime, 0.015);
}

function renderPreview(): void {
  const all = $button('mixPlay');
  all.hidden = !S.tracks.length;
  all.textContent = pv.id === 'all' ? '■ 정지' : '▶ 모두 함께 듣기';
  all.setAttribute('aria-pressed', String(pv.id === 'all'));
  $('tracks')
    .querySelectorAll<HTMLElement>('.tp')
    .forEach((b) => {
      const on = pv.id === b.closest<HTMLElement>('[data-id]')!.dataset.id;
      b.textContent = on ? '■' : '▶';
      b.title = on ? '정지' : '이 트랙만 듣기';
      b.setAttribute('aria-pressed', String(on));
    });
}

// 영상 위치를 따라가며 트랙 재생 (어긋나면 다시 맞춤)
function mixTick(): void {
  const ctx = au.ctx;
  // 메인 재생이 시작되면 미리듣기는 멈춤
  if (pv.id !== null && tpPlaying()) previewStop();
  if (!M.on || !S.sid || !tpReady() || !ctx || cnt.counting) {
    if (M.running) mixHalt();
    return;
  }
  const vt = tpTime();
  if (!Number.isFinite(vt)) {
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
  $('mixDown').hidden = !S.tracks.length;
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
    renderPreview();
    return;
  }
  // 듣던 트랙이 사라졌으면 정지
  if (pv.id && pv.id !== 'all' && !S.tracks.some((t) => t.id === pv.id)) previewStop();
  ul.dataset.keys = keys;
  ul.textContent = '';
  if (!S.tracks.length) {
    const li = document.createElement('li');
    li.className = 'empty';
    li.textContent = '아직 녹음이 없어요. 마이크를 켜고 방장이 [모두 함께 시작]을 누르면 각자 녹음돼요.';
    ul.appendChild(li);
    previewStop();
    renderPreview();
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
    const p = btn('▶', 'tb tp', () => {
      preview(t.id);
    });
    h.append(p, nm, meta, stt, m, s);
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
      previewGain(t);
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
  $('mixDown').addEventListener('click', () => {
    mixdownSave();
  });
  $('mixPlay').addEventListener('click', () => {
    preview('all');
  });
}
