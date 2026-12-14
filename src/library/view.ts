// ---------- 내 노래 화면: 폴더 · 저장한 노래 목록 · 백업 ----------
import { $, $button, $input, $select, btn, el } from '../lib/dom';
import { on } from '../lib/bus';
import { fmtTime, isVid, uid } from '../lib/util';
import { drawBeats } from '../player/beats';
import { curSettings, save, secs } from '../player/settings';
import { renderSections } from '../player/sections';
import { setMetro } from '../player/metro';
import { loadVideo } from '../player/youtube';
import { scorePut } from '../score/cloud';
import { scoreAll, scoreVids } from '../score/db';
import { loadScoreFor } from '../score/sheet';
import { app } from '../state';
import type { LastPlayed, ScoreEntry, Song, SongSettings } from '../types';
import { setStatus } from '../ui/status';
import { findSong, mergeLib, store } from './store';
import { persist } from './sync';

/** 설정을 바꾸면 저장해 둔 지금 곡에도 반영 */
function syncCurrentSong(): void {
  const s = findSong(app.curSongId);
  if (!s) return;
  Object.assign(s, curSettings());
  persist();
  renderLib();
}
function rememberLast(): void {
  if (!app.curVid) return;
  store.lib.last = Object.assign({ vid: app.curVid, songId: app.curSongId, title: app.curTitle }, curSettings());
  persist();
}
export function showNow(): void {
  const n = $('now');
  n.textContent = '';
  if (!app.curVid) return;
  if (app.landing) n.append('마지막 재생 · ');
  const b = document.createElement('b');
  b.textContent = app.curTitle || '불러오는 중…';
  n.append(b);
}
function onVideoReady(): void {
  const s = findSong(app.curSongId);
  if (s && app.curTitle && s.title !== app.curTitle) {
    s.title = app.curTitle;
    persist();
    renderLib();
  }
  showNow();
}
function applySettings(o: SongSettings & { vid: string }): void {
  el.bpm.value = String(o.bpm);
  el.beatsN.value = String(o.beats);
  el.start.value = String(o.start);
  el.end.value = o.end ? String(o.end) : '';
  secs.list = Array.isArray(o.sections) ? o.sections.slice() : [];
  el.offset.value = String(o.offset);
  el.scoreUrl.value = o.score || '';
  el.bar.value = String(o.bar != null ? o.bar : 1);
  el.url.value = 'https://youtu.be/' + o.vid;
  drawBeats(0);
  save();
  renderSections();
}
function openSong(s: Song): void {
  applySettings(s);
  app.curSongId = s.id;
  loadVideo(s.vid, s.start);
  app.curTitle = s.title || '';
  showNow();
  renderLib();
}

function folderOptions(sel: HTMLSelectElement, value: string | null): void {
  sel.textContent = '';
  const o0 = document.createElement('option');
  o0.value = '';
  o0.textContent = '미분류';
  sel.appendChild(o0);
  store.lib.folders.forEach((f) => {
    const o = document.createElement('option');
    o.value = f.id;
    o.textContent = f.name;
    sel.appendChild(o);
  });
  sel.value = value || '';
}
function confirmTwice(key: string, fn: () => void): void {
  if (app.armed === key) {
    app.armed = null;
    fn();
  } else {
    app.armed = key;
    renderLib();
  }
}

export function renderLib(): void {
  const lib = store.lib;
  // 저장 폴더 선택
  $('setCount').textContent = 'Setlist · ' + lib.songs.length;
  const sf = $select('saveFolder'),
    keep = sf.value;
  folderOptions(sf, app.selFolder !== 'all' && app.selFolder !== 'none' ? app.selFolder : keep);

  // 폴더 칩
  const chips = $('chips');
  chips.textContent = '';
  const addChip = (id: string, name: string, count: number) => {
    const b = btn(name, 'chip', () => {
      app.selFolder = id;
      app.armed = null;
      renderLib();
    });
    b.setAttribute('aria-pressed', String(app.selFolder === id));
    const c = document.createElement('span');
    c.textContent = String(count);
    b.appendChild(c);
    chips.appendChild(b);
  };
  const none = lib.songs.filter((s) => !s.folderId).length;
  addChip('all', '전체', lib.songs.length);
  lib.folders.forEach((f) => addChip(f.id, f.name, lib.songs.filter((s) => s.folderId === f.id).length));
  if (none && lib.folders.length) addChip('none', '미분류', none);

  // 선택한 폴더 도구
  const ft = $('ftools');
  ft.textContent = '';
  const folder = lib.folders.find((f) => f.id === app.selFolder);
  if (folder) {
    const inp = document.createElement('input');
    inp.type = 'text';
    inp.value = folder.name;
    inp.maxLength = 30;
    inp.setAttribute('aria-label', '폴더 이름');
    inp.style.padding = '5px 8px';
    inp.style.fontSize = '13px';
    ft.appendChild(inp);
    ft.appendChild(
      btn('이름 변경', '', () => {
        const v = inp.value.trim();
        if (!v) return;
        folder.name = v;
        persist();
        renderLib();
      }),
    );
    ft.appendChild(
      btn(app.armed === 'f' + folder.id ? '한 번 더 누르면 삭제 (노래는 미분류로)' : '폴더 삭제', 'del', () =>
        confirmTwice('f' + folder.id, () => {
          lib.songs.forEach((s) => {
            if (s.folderId === folder.id) s.folderId = null;
          });
          lib.folders = lib.folders.filter((f) => f.id !== folder.id);
          app.selFolder = 'all';
          persist();
          renderLib();
        }),
      ),
    );
  }

  // 노래 목록
  const ul = $('songs');
  ul.textContent = '';
  const list = lib.songs.filter((s) => (app.selFolder === 'all' ? true : app.selFolder === 'none' ? !s.folderId : s.folderId === app.selFolder));
  if (!list.length && lib.songs.length) {
    const d = document.createElement('li');
    d.className = 'empty';
    d.textContent = '이 폴더에는 저장한 노래가 없습니다.';
    ul.appendChild(d);
  }
  list.forEach((s) => {
    const li = document.createElement('li');
    li.className = 'song' + (s.id === app.curSongId ? ' cur' : '');
    const open = document.createElement('button');
    open.type = 'button';
    open.className = 'open';
    open.addEventListener('click', () => {
      app.landing = false;
      setMetro(false);
      openSong(s);
      window.scrollTo({ top: 0, behavior: 'smooth' });
    });
    const img = document.createElement('img');
    img.loading = 'lazy';
    img.alt = '';
    img.src = 'https://i.ytimg.com/vi/' + s.vid + '/mqdefault.jpg';
    const txt = document.createElement('span');
    txt.className = 'txt';
    const t = document.createElement('span');
    t.className = 't';
    t.textContent = s.title || s.vid;
    const m = document.createElement('span');
    m.className = 'm';
    m.textContent =
      s.bpm +
      ' BPM · ' +
      s.beats +
      '박' +
      (s.end ? ' · ' + fmtTime(s.start) + '~' + fmtTime(s.end) : s.start ? ' · ' + fmtTime(s.start) + '부터' : '') +
      (s.score ? ' · 악보 링크' : '') +
      (scoreVids.has(s.vid) ? ' · 악보 파일' : '');
    txt.append(t, m);
    open.append(img, txt);
    li.appendChild(open);

    const mv = document.createElement('select');
    mv.setAttribute('aria-label', '폴더 이동');
    folderOptions(mv, s.folderId);
    mv.addEventListener('change', () => {
      s.folderId = mv.value || null;
      persist();
      renderLib();
    });
    li.appendChild(mv);
    li.appendChild(
      btn(app.armed === 's' + s.id ? '삭제 확인' : '삭제', 'del', () =>
        confirmTwice('s' + s.id, () => {
          lib.songs = lib.songs.filter((x) => x.id !== s.id);
          if (app.curSongId === s.id) app.curSongId = null;
          persist();
          renderLib();
        }),
      ),
    );
    ul.appendChild(li);
  });
}

/** 랜딩: 마지막에 재생한 곡을 띄웁니다. */
export function openLast(): void {
  const last = store.lib.last;
  if (!last || !isVid(last.vid || '')) return;
  app.landing = true;
  const s = findSong(last.songId);
  if (s) openSong(s);
  else {
    applySettings(last as LastPlayed);
    loadVideo(last.vid, last.start);
    app.curTitle = last.title || '';
    showNow();
  }
}

export function initLibrary(): void {
  on('settings:change', syncCurrentSong);
  on('count:start', rememberLast);
  on('video:ready', onVideoReady);
  on('lib:render', renderLib);
  on('scores:changed', renderLib);

  $('saveSong').addEventListener('click', function () {
    const lib = store.lib;
    if (!app.curVid) return;
    const folderId = $select('saveFolder').value || null;
    let s = lib.songs.find((x) => x.vid === app.curVid && (x.folderId || null) === folderId);
    if (s) Object.assign(s, curSettings(), { title: app.curTitle || s.title });
    else {
      s = Object.assign({ id: uid(), vid: app.curVid, title: app.curTitle, folderId: folderId, addedAt: Date.now() }, curSettings());
      lib.songs.unshift(s);
    }
    app.curSongId = s.id;
    if (folderId && app.selFolder !== 'all') app.selFolder = folderId;
    if (persist()) setStatus('저장했습니다: ' + (s.title || s.vid));
    renderLib();
  });
  $('folderForm').addEventListener('submit', function (ev) {
    ev.preventDefault();
    const name = $input('folderName').value.trim();
    if (!name) return;
    const f = { id: uid(), name: name };
    store.lib.folders.push(f);
    app.selFolder = f.id;
    $input('folderName').value = '';
    persist();
    renderLib();
  });
  $('exportBtn').addEventListener('click', async function () {
    const scores = await scoreAll().catch(() => [] as ScoreEntry[]);
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([JSON.stringify(Object.assign({}, store.lib, { scores: scores || [] }), null, 2)], { type: 'application/json' }));
    a.download = 'countin-library.json';
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  });
  $input('importFile').addEventListener('change', function () {
    const file = this.files![0];
    this.value = '';
    if (!file) return;
    file
      .text()
      .then(function (txt) {
        const d = JSON.parse(txt);
        if (!Array.isArray(d.folders) || !Array.isArray(d.songs)) throw new Error('format');
        mergeLib(d);
        persist();
        renderLib();
        const scs: ScoreEntry[] = (Array.isArray(d.scores) ? d.scores : []).filter(
          (x: Partial<ScoreEntry> | null) => x && isVid(x.vid) && typeof x.data === 'string' && !scoreVids.has(x.vid),
        );
        return Promise.all(scs.map((x) => scorePut({ vid: x.vid, name: String(x.name || '악보'), data: x.data }))).then(() => {
          renderLib();
          setStatus('백업을 가져왔습니다.');
          if (app.curVid && scs.some((x) => x.vid === app.curVid)) loadScoreFor(app.curVid, true);
        });
      })
      .catch(() => setStatus('백업 파일을 읽지 못했습니다.'));
  });
  // 저장 버튼은 곡을 불러온 뒤에 켜집니다.
  $button('saveSong').disabled = !app.curVid;
}
