// ---------- 악보 파일(MusicXML) → 노래에 맞춰 한 마디씩 ----------
// 곡 전체를 한 번만 그려 두고 현재 마디 영역만 잘라(viewBox) 보여 주므로, 마디가 바뀔 때 지연이 없습니다.
import { $, $button, el } from '../lib/dom';
import { emit, on } from '../lib/bus';
import { binStr } from '../lib/bytes';
import { clamp } from '../lib/util';
import { getBar, getBpm, getStart, onSettings } from '../player/settings';
import { videoTime } from '../player/youtube';
import { app, cnt, yt } from '../state';
import type { ScoreEntry } from '../types';
import { log, setStatus } from '../ui/status';
import { scoreDel, scorePut } from './cloud';
import { reloadScoreList, scoreGet, scoreVids } from './db';
import { anchorIndex, buildTimeline, measureAt, type Measure } from './timeline';

const LOOKAHEAD = 0.12; // 초: 다음 마디를 아주 살짝 먼저 보여 줘서 읽기 편하게
const NO_FILE = '없음 · .musicxml / .xml / .mxl';

interface Sheet {
  vid: string;
  m: Measure[];
  svg: SVGElement;
  svg2: SVGElement;
  /** 지금 보여 주는 마디 / 박 (다시 그리게 하려면 -2) */
  shown: number;
  beat: number;
}
const sh = {
  sc: null as Sheet | null,
  /** 악보를 바꿀 때마다 올려서, 늦게 끝난 이전 작업을 버립니다 */
  token: 0,
  on: true,
  loading: false,
  err: false,
};

/** 다음 프레임에 현재 마디를 다시 계산해 그리게 합니다. */
export function invalidateSheet(): void {
  if (sh.sc) sh.sc.shown = -2;
}

// 악보 엔진(OSMD)은 커서 처음 필요할 때만 불러옵니다.
/* eslint-disable @typescript-eslint/no-explicit-any */
let osmdLib: Promise<any> | null = null;
function loadOSMD(): Promise<any> {
  if (!osmdLib)
    osmdLib = import('opensheetmusicdisplay')
      .then((mod: any) => (mod.OpenSheetMusicDisplay ? mod : mod.default))
      .catch(() => {
        osmdLib = null;
        throw new Error('악보 엔진을 불러오지 못했습니다 (네트워크 확인)');
      });
  return osmdLib;
}
/* eslint-enable @typescript-eslint/no-explicit-any */

function sheetMsg(text: string): void {
  $('sheetCur').textContent = '';
  $('sheetNext').textContent = '';
  if (text) {
    const d = document.createElement('div');
    d.className = 'msg';
    d.textContent = text;
    $('sheetCur').appendChild(d);
  }
}
export function updateScoreUI(): void {
  const has = !!(sh.sc || sh.loading || sh.err);
  document.body.classList.toggle('has-score', has && sh.on);
  $('sheetBtn').style.display = has ? '' : 'none';
  $('sheetBtn').setAttribute('aria-pressed', String(sh.on));
  $button('scoreFileDel').disabled = !(app.curVid && scoreVids.has(app.curVid));
}
function clearScore(): void {
  sh.sc = null;
  sh.loading = false;
  sh.err = false;
  sheetMsg('');
  $('barNo').textContent = '–';
  $('barBeats').textContent = '';
  $('scoreTitle').textContent = '';
  $('scoreFileName').textContent = NO_FILE;
  updateScoreUI();
}

/** 이 영상에 저장된 악보 파일이 있으면 불러와 그립니다. */
export function loadScoreFor(vid: string | null, force?: boolean): void {
  if (!force && sh.sc && sh.sc.vid === vid) return;
  const token = ++sh.token;
  clearScore();
  if (!vid || !window.indexedDB) return;
  scoreGet(vid)
    .then((entry) => {
      if (token === sh.token && entry) renderScore(entry, token);
    })
    .catch(() => {});
}

function renderScore(entry: ScoreEntry, token: number): void {
  sh.sc = null;
  sh.err = false;
  sh.loading = true;
  updateScoreUI();
  $('scoreFileName').textContent = entry.name;
  $('scoreTitle').textContent = entry.name;
  $('barNo').textContent = '–';
  $('barBeats').textContent = '';
  sheetMsg('악보 그리는 중…');
  loadOSMD()
    .then((lib) => {
      if (token !== sh.token) return;
      // 화면 밖에서 고정 폭으로 한 번 그린 뒤 SVG만 가져옵니다.
      const host = document.createElement('div');
      host.style.cssText = 'position:absolute;left:-20000px;top:0;width:1000px;visibility:hidden';
      document.body.appendChild(host);
      const osmd = new lib.OpenSheetMusicDisplay(host, {
        autoResize: false,
        backend: 'svg',
        drawingParameters: 'compacttight',
        drawTitle: false,
        drawSubtitle: false,
        drawComposer: false,
        drawLyricist: false,
        drawCredits: false,
        drawPartNames: false,
        drawPartAbbreviations: false,
        drawMeasureNumbers: false,
      });
      return (osmd.load(entry.data) as Promise<unknown>)
        .then(() => {
          if (token !== sh.token) return;
          try {
            osmd.EngravingRules.RenderMultipleRestMeasures = false;
          } catch {}
          osmd.render();
          const built = buildTimeline(osmd);
          const svg = host.querySelector('svg');
          if (!svg || !built.length) throw new Error('마디를 찾지 못했습니다');
          svg.removeAttribute('width');
          svg.removeAttribute('height');
          svg.setAttribute('preserveAspectRatio', 'xMidYMid meet');
          const svg2 = svg.cloneNode(true) as SVGElement;
          sheetMsg('');
          $('sheetCur').appendChild(svg);
          $('sheetNext').appendChild(svg2);
          sh.sc = { vid: entry.vid, m: built, svg, svg2, shown: -2, beat: -2 };
          sh.loading = false;
          updateScoreUI();
          setStatus('악보 준비 완료 — ' + built.length + '마디 · 시작 위치 = ' + getBar() + '마디');
        })
        .finally(() => host.remove());
    })
    .catch((err) => {
      if (token !== sh.token) return;
      const msg = (err && err.message) || String(err);
      log('score error ' + msg);
      sh.sc = null;
      sh.loading = false;
      sh.err = true;
      sheetMsg('악보를 그리지 못했습니다: ' + msg);
      updateScoreUI();
    });
}

function scoreTick(): void {
  requestAnimationFrame(scoreTick);
  const sc = sh.sc;
  if (!sc || !sh.on || !yt.player || !yt.ready) return;
  const t = videoTime();
  if (t == null) return;
  const a = anchorIndex(sc.m, getBar());
  // 카운트 중에는 시작 마디를 미리 보여 줍니다.
  const beat = cnt.counting ? sc.m[a].start : sc.m[a].start + ((t + LOOKAHEAD - getStart()) * getBpm()) / 60;
  const i = measureAt(sc.m, beat),
    cur = sc.m[i];
  const nb = Math.max(1, Math.round(cur.beats));
  if (i !== sc.shown) {
    sc.shown = i;
    sc.beat = -2;
    if (cur.box) sc.svg.setAttribute('viewBox', cur.box);
    const nx = sc.m[i + 1];
    if (nx && nx.box) {
      sc.svg2.setAttribute('viewBox', nx.box);
      sc.svg2.style.visibility = '';
    } else sc.svg2.style.visibility = 'hidden';
    $('barNo').textContent = cur.num + ' / ' + sc.m[sc.m.length - 1].num;
    const bd = $('barBeats');
    if (bd.children.length !== nb) {
      bd.textContent = '';
      for (let k = 0; k < nb; k++) bd.appendChild(document.createElement('i'));
    }
  }
  const lit = cnt.counting ? -1 : clamp(Math.floor(beat - cur.start), 0, nb - 1);
  if (lit !== sc.beat) {
    sc.beat = lit;
    [...$('barBeats').children].forEach((d, k) => d.classList.toggle('on', k === lit));
  }
}

function readScoreFile(file: File): Promise<string> {
  return file.arrayBuffer().then((buf) => {
    const u8 = new Uint8Array(buf);
    if (u8[0] === 0x50 && u8[1] === 0x4b) return binStr(u8); // .mxl(압축) → OSMD는 바이너리 문자열로 받음
    const txt = new TextDecoder(u8[0] === 0xff || u8[0] === 0xfe ? 'utf-16' : 'utf-8').decode(u8);
    if (!/<score-(partwise|timewise)/.test(txt)) throw new Error('MusicXML 파일이 아닙니다');
    return txt;
  });
}

function nudgeBar(d: number): void {
  el.bar.value = String(clamp(getBar() + d, 0, 9999));
  onSettings();
  invalidateSheet();
}

export function initSheet(): void {
  on('video:load', (vid, changed) => {
    if (changed) loadScoreFor(vid);
  });
  on('scores:changed', (vids) => {
    updateScoreUI();
    if (app.curVid && vids.includes(app.curVid)) loadScoreFor(app.curVid, true);
  });

  reloadScoreList();
  requestAnimationFrame(scoreTick);

  $<HTMLInputElement>('scoreFile').addEventListener('change', function () {
    const file = this.files![0];
    this.value = '';
    if (!file) return;
    if (!app.curVid) {
      setStatus('먼저 유튜브 영상을 불러온 뒤 악보 파일을 넣으세요.');
      return;
    }
    if (!window.indexedDB) {
      setStatus('이 브라우저에서는 악보 파일을 저장할 수 없습니다.');
      return;
    }
    const vid = app.curVid;
    readScoreFile(file)
      .then((data) => {
        const entry: ScoreEntry = { vid, name: file.name.replace(/\.(musicxml|xml|mxl)$/i, ''), data };
        return scorePut(entry).then(() => {
          sh.on = true;
          emit('lib:render');
          if (app.curVid === vid) renderScore(entry, ++sh.token);
        });
      })
      .catch((err) => setStatus('악보 파일을 읽지 못했습니다: ' + ((err && err.message) || err)));
  });
  $('scoreFileDel').addEventListener('click', function () {
    if (!app.curVid) return;
    scoreDel(app.curVid)
      .then(() => {
        ++sh.token;
        clearScore();
        emit('lib:render');
        setStatus('악보 파일을 뺐습니다.');
      })
      .catch(() => {});
  });
  $('sheetBtn').addEventListener('click', function () {
    sh.on = !sh.on;
    invalidateSheet();
    updateScoreUI();
  });
  $('barPrev').addEventListener('click', () => nudgeBar(-1));
  $('barNext').addEventListener('click', () => nudgeBar(1));
  el.bar.addEventListener('input', invalidateSheet);
}
