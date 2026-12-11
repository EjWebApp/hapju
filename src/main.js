import './styles/index.css';

// ---------- 클라우드 저장 · 합주방 설정 (Supabase) ----------
// Supabase 대시보드 → Project Settings → API 의 Project URL 과 anon(public) key 를 넣으세요. (README 참고)
// 비워 두면 지금처럼 이 브라우저에만 저장하고, 합주방은 꺼집니다.
const SUPABASE_URL = 'https://qhenzpccfrskbgvsimpz.supabase.co';     // 예: 'https://abcdefgh.supabase.co'
const SUPABASE_ANON_KEY = '';  // 예: 'eyJhbGciOi...' (공개용 키 — 보안은 RLS 정책이 담당)
(function () {
  const $ = id => document.getElementById(id);
  const el = {
    url: $('url'), form: $('loadForm'), go: $('go'), pause: $('pause'), rewind: $('rewind'),
    bpm: $('bpm'), beatsN: $('beatsN'), start: $('start'), offset: $('offset'), vol: $('vol'),
    scoreUrl: $('scoreUrl'), tap: $('tap'), useNow: $('useNow'), status: $('status'), beats: $('beats'),
    overlay: $('overlay'), count: $('count'), placeholder: $('placeholder'), bar: $('bar')
  };

  if (location.protocol === 'file:') $('fileWarn').style.display = 'block';

  // ---------- 설정 저장 ----------
  const KEY = 'countin-player-v1';
  function save() {
    try {
      localStorage.setItem(KEY, JSON.stringify({
        url: el.url.value, bpm: el.bpm.value, beatsN: el.beatsN.value,
        start: el.start.value, offset: el.offset.value, vol: el.vol.value, scoreUrl: el.scoreUrl.value, bar: el.bar.value
      }));
    } catch (e) {}
  }
  function restore() {
    try {
      const s = JSON.parse(localStorage.getItem(KEY) || 'null');
      if (!s) return;
      for (const k of ['url', 'bpm', 'beatsN', 'start', 'offset', 'vol', 'scoreUrl', 'bar']) if (s[k] != null) el[k].value = s[k];
    } catch (e) {}
  }
  restore();
  ['bpm', 'beatsN', 'start', 'offset', 'vol', 'scoreUrl', 'bar'].forEach(k => el[k].addEventListener('change', onSettings));
  function onSettings() { save(); syncCurrentSong(); updateEff(); }
  el.bpm.addEventListener('input', updateEff);

  // ---------- 값 읽기 ----------
  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
  const getBpm = () => clamp(parseFloat(el.bpm.value) || 100, 30, 300);
  // 유튜브 재생 속도에 맞춘 실제 카운트 템포 (원곡 BPM × 재생 속도)
  function getRate() { try { return (player && player.getPlaybackRate && player.getPlaybackRate()) || 1; } catch (e) { return 1; } }
  const getEffBpm = () => clamp(getBpm() * getRate(), 10, 600);
  function updateEff() {
    const r = getRate();
    $('effBpm').textContent = Math.abs(r - 1) > 0.001 ? '→ 카운트 ' + Math.round(getBpm() * r) + ' BPM (' + r + '배속)' : '';
  }
  const getBeats = () => clamp(parseInt(el.beatsN.value, 10) || 4, 1, 16);
  const getOffset = () => clamp(parseFloat(el.offset.value) || 0, -1000, 1000);
  function parseTime(str) {
    str = String(str || '').trim();
    if (!str) return 0;
    if (str.includes(':')) {
      return str.split(':').reduce((acc, p) => acc * 60 + (parseFloat(p) || 0), 0);
    }
    const m = str.match(/^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+(?:\.\d+)?)s?)?$/i);
    if (m && (m[1] || m[2] || m[3])) return (+m[1] || 0) * 3600 + (+m[2] || 0) * 60 + (+m[3] || 0);
    return parseFloat(str) || 0;
  }
  const getStart = () => Math.max(0, parseTime(el.start.value));
  const getBar = () => { const v = parseInt(el.bar.value, 10); return Number.isFinite(v) ? clamp(v, 0, 9999) : 1; };

  function parseYouTube(input) {
    input = input.trim();
    if (/^[\w-]{11}$/.test(input)) return { id: input, t: null };
    let u;
    try { u = new URL(/^https?:\/\//i.test(input) ? input : 'https://' + input); } catch (e) { return null; }
    const host = u.hostname.replace(/^(www\.|m\.|music\.)/, '');
    let id = null;
    if (host === 'youtu.be') id = u.pathname.slice(1).split('/')[0];
    else if (host === 'youtube.com' || host === 'youtube-nocookie.com') {
      if (u.pathname === '/watch') id = u.searchParams.get('v');
      else {
        const m = u.pathname.match(/^\/(?:embed|shorts|live|v)\/([\w-]{11})/);
        if (m) id = m[1];
      }
    }
    if (!id || !/^[\w-]{11}$/.test(id)) return null;
    const t = u.searchParams.get('t') || u.searchParams.get('start');
    return { id, t: t ? parseTime(t) : null };
  }

  // ---------- 박자 표시 ----------
  const PICKS = [1, 2, 3, 4, 8];
  PICKS.forEach(n => {
    const b = document.createElement('button'); b.type = 'button'; b.textContent = n; b.dataset.n = n;
    b.addEventListener('click', () => { el.beatsN.value = String(n); drawBeats(0); onSettings(); });
    $('pick').appendChild(b);
  });
  function drawBeats(active) {
    const n = getBeats();
    if (el.beats.children.length !== n) {
      el.beats.innerHTML = '';
      for (let i = 0; i < n; i++) {
        const d = document.createElement('i'); d.textContent = String(i + 1).padStart(2, '0');
        if (i === 0) d.classList.add('first');
        el.beats.appendChild(d);
      }
    }
    [...el.beats.children].forEach((d, i) => d.classList.toggle('on', i === active - 1));
    [...$('pick').children].forEach(b => b.setAttribute('aria-pressed', String(+b.dataset.n === n)));
  }
  drawBeats(0);

  // BPM ± / 클릭음 크기 표시
  function stepBpm(d) { el.bpm.value = String(clamp(Math.round(getBpm()) + d, 30, 300)); onSettings(); }
  $('bpmDown').addEventListener('click', () => stepBpm(-1));
  $('bpmUp').addEventListener('click', () => stepBpm(1));
  const showVol = () => { $('volV').textContent = Math.round(parseFloat(el.vol.value) * 100); };
  el.vol.addEventListener('input', showVol); showVol();

  // 상태 표시등
  function lamp(s) {
    const L = { standby: 'STANDBY', loading: 'LOADING', ready: 'READY', counting: 'COUNTING', playing: 'PLAYING', error: 'ERROR' };
    $('lamp').dataset.s = s; $('lampText').textContent = L[s] || s.toUpperCase();
  }
  function setGo(cancel) {
    el.go.innerHTML = cancel ? '<span class="sq"></span>취소' : '<span class="tri"></span>카운트 후 재생';
    el.go.classList.toggle('cancel', cancel);
  }

  // 재생 로그 열기/닫기
  $('logBtn').addEventListener('click', function () {
    const on = $('log').classList.toggle('on'); this.setAttribute('aria-expanded', String(on));
  });

  const setStatus = msg => { el.status.textContent = msg; };

  // ---------- 클릭음 ----------
  let ctx = null;
  function audio() {
    if (!ctx) ctx = new (window.AudioContext || window.webkitAudioContext)();
    if (ctx.state === 'suspended') ctx.resume();
    return ctx;
  }
  function click(at, accent) {
    const o = ctx.createOscillator(), g = ctx.createGain();
    o.type = 'square';
    o.frequency.value = accent ? 1568 : 1047;
    const v = parseFloat(el.vol.value) * 0.5;
    g.gain.setValueAtTime(0.0001, at);
    g.gain.exponentialRampToValueAtTime(Math.max(v, 0.0002), at + 0.003);
    g.gain.exponentialRampToValueAtTime(0.0001, at + 0.07);
    o.connect(g).connect(ctx.destination);
    o.start(at); o.stop(at + 0.09);
    return o;
  }

  // ---------- 라이브러리 (폴더 / 저장한 노래 / 마지막 재생) ----------
  // 사용자별로 따로 저장: 로그인 전(게스트)은 LKEY, 로그인하면 LKEY:<uid> (+ Supabase libraries 테이블)
  const LKEY = 'countin-library-v1', AKEY = 'countin-active-user';
  let ns = '';
  try { ns = localStorage.getItem(AKEY) || ''; } catch (e) {}
  const libKey = () => ns ? LKEY + ':' + ns : LKEY;
  let lib = { folders: [], songs: [], last: null };
  function loadLocalLib() {
    lib = { folders: [], songs: [], last: null };
    try {
      const raw = JSON.parse(localStorage.getItem(libKey()) || 'null');
      if (raw && Array.isArray(raw.folders) && Array.isArray(raw.songs)) lib = { folders: raw.folders, songs: raw.songs, last: raw.last || null };
    } catch (e) {}
  }
  loadLocalLib();
  // 클라우드(Supabase) 상태 — 아래 '클라우드 저장' 구역에서 채움
  // DB(jsonb)는 키 순서를 바꿔 돌려주므로 키를 정렬해서 비교
  const canon = v => Array.isArray(v) ? '[' + v.map(canon).join(',') + ']'
    : v && typeof v === 'object' ? '{' + Object.keys(v).sort().filter(k => v[k] !== undefined).map(k => JSON.stringify(k) + ':' + canon(v[k])).join(',') + '}'
    : JSON.stringify(v === undefined ? null : v);
  function bodyOf(l) { return canon({ folders: l.folders, songs: l.songs }); }
  const cloud = { sb: null, user: null, authUid: undefined, loaded: false, lastPushed: null, echo: [], baseBody: bodyOf(lib), timer: 0, poll: 0,
                  pendingMerge: null, chans: [], scoreUp: new Set(), scoreUnsynced: new Set() };
  const dirtyKey = () => libKey() + ':dirty'; // 클라우드에 아직 못 올린 변경이 있음
  function isDirty() { try { return !!localStorage.getItem(dirtyKey()); } catch (e) { return false; } }
  function persist() {
    let ok = true;
    try {
      localStorage.setItem(libKey(), JSON.stringify(lib));
      if (ns && bodyOf(lib) !== (cloud.loaded ? cloud.lastPushed : cloud.baseBody)) localStorage.setItem(dirtyKey(), '1');
    } catch (e) { ok = false; }
    cloudPush();
    if (!ok && !cloud.user) setStatus('저장 실패: 브라우저 저장소를 쓸 수 없습니다.');
    return ok || !!cloud.user;
  }
  // 다른 라이브러리(백업 파일 / 로그인 전 데이터)를 id 기준으로 합치기
  function mergeLib(d) {
    const fids = new Set(lib.folders.map(f => f.id)), sids = new Set(lib.songs.map(s => s.id));
    (d.folders || []).forEach(f => { if (f && f.id && f.name && !fids.has(f.id)) lib.folders.push({ id: String(f.id), name: String(f.name) }); });
    (d.songs || []).forEach(s => { if (s && s.id && /^[\w-]{11}$/.test(s.vid) && !sids.has(s.id)) lib.songs.push(s); });
  }
  const uid = () => Date.now().toString(36) + Math.random().toString(36).slice(2, 7);
  const fmtTime = s => { s = Math.round(s); return Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0'); };

  let curVid = null, curSongId = null, curTitle = '', selFolder = 'all', landing = false;
  let armed = null; // 두 번 눌러 삭제 확인

  const curSettings = () => ({ bpm: getBpm(), beats: getBeats(), start: getStart(), offset: getOffset(), score: el.scoreUrl.value.trim(), bar: getBar() });
  const findSong = id => lib.songs.find(s => s.id === id);

  function syncCurrentSong() {
    const s = curSongId && findSong(curSongId);
    if (!s) return;
    Object.assign(s, curSettings());
    persist(); renderLib();
  }
  function rememberLast() {
    if (!curVid) return;
    lib.last = Object.assign({ vid: curVid, songId: curSongId, title: curTitle }, curSettings());
    persist();
  }
  function showNow() {
    const n = $('now'); n.textContent = '';
    if (!curVid) return;
    if (landing) n.append('마지막 재생 · ');
    const b = document.createElement('b'); b.textContent = curTitle || '불러오는 중…'; n.append(b);
  }
  function onVideoReady() {
    const s = curSongId && findSong(curSongId);
    if (s && curTitle && s.title !== curTitle) { s.title = curTitle; persist(); renderLib(); }
    showNow();
  }
  function applySettings(o) {
    el.bpm.value = String(o.bpm); el.beatsN.value = String(o.beats);
    el.start.value = String(o.start); el.offset.value = String(o.offset);
    el.scoreUrl.value = o.score || '';
    el.bar.value = String(o.bar != null ? o.bar : 1);
    el.url.value = 'https://youtu.be/' + o.vid;
    drawBeats(0); save();
  }
  function openSong(s) {
    applySettings(s);
    curSongId = s.id;
    loadVideo(s.vid, s.start);
    curTitle = s.title || ''; showNow(); renderLib();
  }

  function folderOptions(sel, value) {
    sel.textContent = '';
    const o0 = document.createElement('option'); o0.value = ''; o0.textContent = '미분류'; sel.appendChild(o0);
    lib.folders.forEach(f => { const o = document.createElement('option'); o.value = f.id; o.textContent = f.name; sel.appendChild(o); });
    sel.value = value || '';
  }
  function btn(text, cls, fn) {
    const b = document.createElement('button'); b.type = 'button'; b.textContent = text;
    if (cls) b.className = cls; b.addEventListener('click', fn); return b;
  }
  function confirmTwice(key, fn) {
    if (armed === key) { armed = null; fn(); } else { armed = key; renderLib(); }
  }

  function renderLib() {
    // 저장 폴더 선택
    $('setCount').textContent = 'Setlist · ' + lib.songs.length;
    const sf = $('saveFolder'), keep = sf.value;
    folderOptions(sf, selFolder !== 'all' && selFolder !== 'none' ? selFolder : keep);

    // 폴더 칩
    const chips = $('chips'); chips.textContent = '';
    const addChip = (id, name, count) => {
      const b = btn(name, 'chip', () => { selFolder = id; armed = null; renderLib(); });
      b.setAttribute('aria-pressed', String(selFolder === id));
      const c = document.createElement('span'); c.textContent = count; b.appendChild(c);
      chips.appendChild(b);
    };
    const none = lib.songs.filter(s => !s.folderId).length;
    addChip('all', '전체', lib.songs.length);
    lib.folders.forEach(f => addChip(f.id, f.name, lib.songs.filter(s => s.folderId === f.id).length));
    if (none && lib.folders.length) addChip('none', '미분류', none);

    // 선택한 폴더 도구
    const ft = $('ftools'); ft.textContent = '';
    const folder = lib.folders.find(f => f.id === selFolder);
    if (folder) {
      const inp = document.createElement('input'); inp.type = 'text'; inp.value = folder.name; inp.maxLength = 30;
      inp.setAttribute('aria-label', '폴더 이름'); inp.style.padding = '5px 8px'; inp.style.fontSize = '13px';
      ft.appendChild(inp);
      ft.appendChild(btn('이름 변경', '', () => {
        const v = inp.value.trim(); if (!v) return;
        folder.name = v; persist(); renderLib();
      }));
      ft.appendChild(btn(armed === 'f' + folder.id ? '한 번 더 누르면 삭제 (노래는 미분류로)' : '폴더 삭제', 'del', () =>
        confirmTwice('f' + folder.id, () => {
          lib.songs.forEach(s => { if (s.folderId === folder.id) s.folderId = null; });
          lib.folders = lib.folders.filter(f => f.id !== folder.id);
          selFolder = 'all'; persist(); renderLib();
        })));
    }

    // 노래 목록
    const ul = $('songs'); ul.textContent = '';
    const list = lib.songs.filter(s => selFolder === 'all' ? true : selFolder === 'none' ? !s.folderId : s.folderId === selFolder);
    if (!list.length) {
      const d = document.createElement('li'); d.className = 'empty';
      d.textContent = lib.songs.length ? '이 폴더에는 저장한 노래가 없습니다.' : '링크를 불러온 뒤 [현재 곡 저장]을 누르면 여기에 쌓입니다.';
      ul.appendChild(d);
    }
    list.forEach(s => {
      const li = document.createElement('li'); li.className = 'song' + (s.id === curSongId ? ' cur' : '');
      const open = document.createElement('button'); open.type = 'button'; open.className = 'open';
      open.addEventListener('click', () => { landing = false; openSong(s); window.scrollTo({ top: 0, behavior: 'smooth' }); });
      const img = document.createElement('img'); img.loading = 'lazy'; img.alt = '';
      img.src = 'https://i.ytimg.com/vi/' + s.vid + '/mqdefault.jpg';
      const txt = document.createElement('span'); txt.className = 'txt';
      const t = document.createElement('span'); t.className = 't'; t.textContent = s.title || s.vid;
      const m = document.createElement('span'); m.className = 'm';
      m.textContent = s.bpm + ' BPM · ' + s.beats + '박' + (s.start ? ' · ' + fmtTime(s.start) + '부터' : '') + (s.score ? ' · 악보 링크' : '') + (scoreVids.has(s.vid) ? ' · 악보 파일' : '');
      txt.append(t, m); open.append(img, txt); li.appendChild(open);

      const mv = document.createElement('select'); mv.setAttribute('aria-label', '폴더 이동');
      folderOptions(mv, s.folderId);
      mv.addEventListener('change', () => { s.folderId = mv.value || null; persist(); renderLib(); });
      li.appendChild(mv);
      li.appendChild(btn(armed === 's' + s.id ? '삭제 확인' : '삭제', 'del', () =>
        confirmTwice('s' + s.id, () => {
          lib.songs = lib.songs.filter(x => x.id !== s.id);
          if (curSongId === s.id) curSongId = null;
          persist(); renderLib();
        })));
      ul.appendChild(li);
    });
  }

  $('saveSong').addEventListener('click', function () {
    if (!curVid) return;
    const folderId = $('saveFolder').value || null;
    let s = lib.songs.find(x => x.vid === curVid && (x.folderId || null) === folderId);
    if (s) Object.assign(s, curSettings(), { title: curTitle || s.title });
    else {
      s = Object.assign({ id: uid(), vid: curVid, title: curTitle, folderId: folderId, addedAt: Date.now() }, curSettings());
      lib.songs.unshift(s);
    }
    curSongId = s.id;
    if (folderId && selFolder !== 'all') selFolder = folderId;
    if (persist()) setStatus('저장했습니다: ' + (s.title || s.vid));
    renderLib();
  });
  $('folderForm').addEventListener('submit', function (ev) {
    ev.preventDefault();
    const name = $('folderName').value.trim();
    if (!name) return;
    const f = { id: uid(), name: name };
    lib.folders.push(f); selFolder = f.id; $('folderName').value = '';
    persist(); renderLib();
  });
  $('exportBtn').addEventListener('click', async function () {
    const scores = await scoreAll().catch(() => []);
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([JSON.stringify(Object.assign({}, lib, { scores: scores || [] }), null, 2)], { type: 'application/json' }));
    a.download = 'countin-library.json';
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  });
  $('importFile').addEventListener('change', function () {
    const file = this.files[0]; this.value = '';
    if (!file) return;
    file.text().then(function (txt) {
      const d = JSON.parse(txt);
      if (!Array.isArray(d.folders) || !Array.isArray(d.songs)) throw new Error('format');
      mergeLib(d);
      persist(); renderLib();
      const scs = (Array.isArray(d.scores) ? d.scores : []).filter(x => x && /^[\w-]{11}$/.test(x.vid) && typeof x.data === 'string' && !scoreVids.has(x.vid));
      return Promise.all(scs.map(x => scorePut({ vid: x.vid, name: String(x.name || '악보'), data: x.data }))).then(() => {
        renderLib(); setStatus('백업을 가져왔습니다.');
        if (curVid && scs.some(x => x.vid === curVid)) loadScoreFor(curVid, true);
      });
    }).catch(() => setStatus('백업 파일을 읽지 못했습니다.'));
  });

  // ---------- 유튜브 플레이어 ----------
  let player = null, apiReady = false, pendingLoad = null;
  let ready = false, priming = false, primeTimer = null;

  window.onYouTubeIframeAPIReady = function () {
    apiReady = true;
    if (pendingLoad) { const p = pendingLoad; pendingLoad = null; loadVideo(p.id, p.start); }
  };
  (function loadApi() {
    const s = document.createElement('script');
    s.src = 'https://www.youtube.com/iframe_api';
    s.onerror = () => setStatus('유튜브 API를 불러오지 못했습니다. 네트워크/광고 차단 설정을 확인하세요.');
    document.head.appendChild(s);
  })();

  function enable(on) {
    el.go.disabled = !on; el.pause.disabled = !on; el.rewind.disabled = !on;
  }

  function finishPrime() {
    if (!priming) return;
    priming = false;
    clearTimeout(primeTimer);
    try { player.pauseVideo(); player.seekTo(getStart(), true); player.unMute(); } catch (e) {}
    ready = true; enable(true); lamp('ready');
    try { curTitle = (player.getVideoData() || {}).title || ''; } catch (e) { curTitle = ''; }
    onVideoReady(); updateEff();
    setStatus('준비 완료 — [카운트 후 재생]을 누르세요.');
  }

  // 미리 음소거로 잠깐 재생해 버퍼를 채워 두면, 카운트 직후 지연 없이 시작됩니다.
  function prime() {
    priming = true;
    setStatus('영상 준비 중…');
    try { player.mute(); player.playVideo(); } catch (e) {}
    primeTimer = setTimeout(finishPrime, 4000);
  }

  const STATE = { '-1': 'UNSTARTED', '0': 'ENDED', '1': 'PLAYING', '2': 'PAUSED', '3': 'BUFFERING', '5': 'CUED' };
  const logLines = [];
  function log(msg) {
    const d = new Date(), z = (n, w) => String(n).padStart(w || 2, '0');
    logLines.push(z(d.getMinutes()) + ':' + z(d.getSeconds()) + '.' + z(d.getMilliseconds(), 3) + ' ' + msg);
    if (logLines.length > 40) logLines.shift();
    $('log').textContent = logLines.join('\n');
  }
  function showUnmute(on) { $('unmuteBtn').style.display = on ? '' : 'none'; }
  $('unmuteBtn').addEventListener('click', function () {
    try { player.unMute(); } catch (e) {}
    showUnmute(false); setStatus('소리 켬');
  });

  // 재생을 시작한 직후 영상이 스스로 멈추면(자동재생 정책/버퍼링 등) 몇 번 다시 재생을 시도합니다.
  let expectPlay = false, playT = 0, retries = 0;
  function onState(e) {
    log('state ' + (STATE[e.data] || e.data));
    if (videoStateHook) videoStateHook(e.data);
    if (ready && !priming && !counting) {
      if (e.data === 1 || e.data === 3) lamp('playing');
      else if (e.data === 0 || e.data === 2 || e.data === 5) lamp('ready');
    }
    if (priming && e.data === YT.PlayerState.PLAYING) finishPrime();
    if (!expectPlay) return;
    if (e.data === 0) { expectPlay = false; return; }
    if ((e.data === 2 || e.data === -1 || e.data === 5) && Date.now() - playT < 6000 && retries < 3) {
      retries++;
      log('멈춤 감지 → 재시도 ' + retries);
      setTimeout(function () {
        if (!expectPlay) return;
        try {
          if (retries >= 2) { player.mute(); showUnmute(true); setStatus('소리 재생이 막혀 음소거로 재생합니다. [소리 켜기]를 누르세요.'); }
          player.playVideo();
        } catch (err) {}
      }, 200);
    }
  }
  function onAutoplayBlocked() {
    log('autoplay blocked');
    try { player.mute(); player.playVideo(); } catch (e) {}
    showUnmute(true);
    setStatus('브라우저가 소리 재생을 막아 음소거로 재생합니다. [소리 켜기]를 누르세요.');
  }
  function onError(e) {
    log('error ' + e.data);
    const map = {
      2: '링크가 올바르지 않습니다.', 5: '이 영상은 재생할 수 없습니다.',
      100: '영상을 찾을 수 없습니다(삭제/비공개).',
      101: '소유자가 외부 재생을 막아 둔 영상입니다.', 150: '소유자가 외부 재생을 막아 둔 영상입니다.',
      153: '유튜브가 재생을 거부했습니다(오류 153). file:// 대신 http(s) 주소로 열어 주세요.'
    };
    priming = false; clearTimeout(primeTimer); ready = false; enable(false); lamp('error');
    setStatus(map[e.data] || ('재생 오류 (코드 ' + e.data + ')'));
  }

  function loadVideo(id, start) {
    cancelCount();
    ready = false; enable(false); lamp('loading');
    const vidChanged = id !== curVid;
    curVid = id; curTitle = '';
    if (vidChanged) loadScoreFor(id);
    $('saveSong').disabled = false;
    el.placeholder.style.display = 'none';
    if (!apiReady) { pendingLoad = { id, start }; setStatus('유튜브 API 로딩 중…'); return; }
    if (player && player.cueVideoById) {
      player.cueVideoById({ videoId: id, startSeconds: start });
      setTimeout(prime, 300);
      return;
    }
    player = new YT.Player('player', {
      videoId: id, width: '100%', height: '100%',
      playerVars: { start: Math.floor(start), playsinline: 1, rel: 0, origin: location.origin },
      events: { onReady: prime, onPlaybackRateChange: updateEff, onStateChange: onState, onError: onError, onAutoplayBlocked: onAutoplayBlocked }
    });
  }

  el.form.addEventListener('submit', function (ev) {
    ev.preventDefault();
    const p = parseYouTube(el.url.value);
    if (!p) { setStatus('유튜브 링크를 인식하지 못했습니다.'); return; }
    if (p.t != null) el.start.value = String(p.t);
    save();
    curSongId = null; landing = false;
    if (p.id !== curVid) { el.scoreUrl.value = ''; el.bar.value = '1'; save(); }
    loadVideo(p.id, getStart());
    renderLib();
  });

  // ---------- 카운트인 ----------
  let counting = false, timers = [], oscs = [];
  let countCancelHook = null, videoStateHook = null; // 합주방(녹음)에서 연결

  function cancelCount() {
    expectPlay = false;
    if (!counting) return;
    counting = false;
    if (countCancelHook) countCancelHook();
    timers.forEach(clearTimeout); timers = [];
    oscs.forEach(o => { try { o.stop(); } catch (e) {} }); oscs = [];
    el.overlay.classList.remove('on');
    drawBeats(0);
    setGo(false);
    lamp(ready ? 'ready' : 'standby');
    setStatus('취소됨');
  }

  // leadSec: 첫 박까지 기다릴 시간(초). opt.rate1: 재생 속도 1배 기준(합주방)
  function startCount(leadSec, opt) {
    if (!ready || counting) return null;
    const rate1 = !!(opt && opt.rate1);
    expectPlay = false; showUnmute(false);
    try { player.pauseVideo(); } catch (e) {}
    const a = audio();
    rememberLast();
    const n = getBeats(), eff = rate1 ? getBpm() : getEffBpm(), iv = 60 / eff, lead = leadSec != null ? leadSec : 0.12;
    const t0 = a.currentTime + lead;
    counting = true;
    setGo(true);
    lamp('counting');
    setStatus((lead > 0.5 ? '곧 카운트 시작… (' : '카운트 중… (') + Math.round(eff) + ' BPM' + (!rate1 && Math.abs(getRate() - 1) > 0.001 ? ', ' + getRate() + '배속' : '') + ')');
    drawBeats(0);

    for (let i = 0; i < n; i++) {
      oscs.push(click(t0 + i * iv, i === 0));
      timers.push(setTimeout(function () {
        el.overlay.classList.add('on');
        el.count.textContent = String(i + 1);
        el.count.classList.toggle('first', i === 0);
        el.count.classList.remove('pop'); void el.count.offsetWidth; el.count.classList.add('pop');
        drawBeats(i + 1);
      }, (lead + i * iv) * 1000));
    }
    // n박이 끝난 다음 박(= 다음 마디 첫 박)에 영상 시작
    const playAt = Math.max(0, (lead + n * iv) * 1000 + getOffset());
    timers.push(setTimeout(function () {
      expectPlay = true; playT = Date.now(); retries = 0;
      log('playVideo 호출');
      try { player.unMute(); player.playVideo(); } catch (e) {}
    }, playAt));
    timers.push(setTimeout(function () {
      counting = false; timers = []; oscs = [];
      el.overlay.classList.remove('on');
      drawBeats(0);
      setGo(false);
      setStatus('재생 중');
    }, (lead + n * iv) * 1000));
    return { t0, tDown: t0 + n * iv };
  }

  el.go.addEventListener('click', () => counting ? cancelCount() : startCount());
  el.pause.addEventListener('click', function () {
    cancelCount();
    try { player.pauseVideo(); } catch (e) {}
    setStatus('일시정지 — 다시 누르면 현재 위치에서 카운트 후 재생');
  });
  function rewind() {
    if (!ready) return;
    cancelCount();
    try { player.pauseVideo(); player.seekTo(getStart(), true); } catch (e) {}
    setStatus('시작 위치로 이동');
  }
  el.rewind.addEventListener('click', rewind);
  el.useNow.addEventListener('click', function () {
    if (!player || !player.getCurrentTime) return;
    el.start.value = (Math.round(player.getCurrentTime() * 10) / 10).toString();
    onSettings();
  });

  // ---------- 악보 보기 (새 탭) ----------
  function openScore() {
    const raw = el.scoreUrl.value.trim();
    if (!raw) { setStatus('악보 링크를 먼저 입력하세요.'); el.scoreUrl.focus(); return; }
    let u;
    try { u = new URL(/^https?:\/\//i.test(raw) ? raw : 'https://' + raw); } catch (e) { u = null; }
    if (!u || !/^https?:$/.test(u.protocol) || !u.hostname.includes('.')) {
      setStatus('악보 링크가 올바르지 않습니다.'); el.scoreUrl.focus(); return;
    }
    const a = document.createElement('a');
    a.href = u.href; a.target = '_blank'; a.rel = 'noopener noreferrer';
    document.body.appendChild(a); a.click(); a.remove();
    onSettings();
    setStatus('악보를 새 탭에서 열었습니다.');
  }
  $('scoreBtn').addEventListener('click', openScore);
  el.scoreUrl.addEventListener('keydown', function (e) { if (e.key === 'Enter') { e.preventDefault(); openScore(); } });

  // ---------- 악보 파일(MusicXML) → 노래에 맞춰 한 마디씩 ----------
  // 영상 시간을 (시작 위치 = '시작 마디'의 첫 박) 기준으로 BPM·박자표를 써서 몇 번째 마디인지 계산합니다.
  // 곡 전체를 한 번만 그려 두고 현재 마디 영역만 잘라(viewBox) 보여 주므로, 마디가 바뀔 때 지연이 없습니다.
  const OSMD_SRC = 'https://cdn.jsdelivr.net/npm/opensheetmusicdisplay@1.8.9/build/opensheetmusicdisplay.min.js';
  const LOOKAHEAD = 0.12; // 초: 다음 마디를 아주 살짝 먼저 보여 줘서 읽기 편하게
  const scoreVids = new Set();
  let sc = null, scoreToken = 0, sheetOn = true, scoreLoading = false, scoreErr = false;

  // IndexedDB: 악보 파일은 커서 localStorage 대신 여기에 영상 ID별로 저장
  const scoreDbName = u => 'countin-scores' + (u ? ':' + u : '');
  function idb() {
    return new Promise((res, rej) => {
      const r = indexedDB.open(scoreDbName(ns), 1);
      r.onupgradeneeded = () => r.result.createObjectStore('scores', { keyPath: 'vid' });
      r.onsuccess = () => res(r.result); r.onerror = () => rej(r.error);
    });
  }
  function idbDo(mode, fn) {
    return idb().then(db => new Promise((res, rej) => {
      const tx = db.transaction('scores', mode), req = fn(tx.objectStore('scores'));
      tx.oncomplete = () => { db.close(); res(req.result); };
      tx.onerror = tx.onabort = () => { db.close(); rej(tx.error); };
    }));
  }
  const scoreGet = vid => idbDo('readonly', st => st.get(vid));
  // *Local: 이 기기에만 / scorePut·scoreDel: 로그인 중이면 클라우드에도 반영
  const scorePutLocal = v => idbDo('readwrite', st => st.put(v)).then(() => { scoreVids.add(v.vid); });
  const scoreDelLocal = vid => idbDo('readwrite', st => st.delete(vid)).then(() => { scoreVids.delete(vid); });
  const scorePut = v => {
    v = Object.assign({}, v, { updatedAt: Date.now() });
    return scorePutLocal(v).then(() => { cloudScoreUp(v); });
  };
  const scoreDel = vid => scoreDelLocal(vid).then(() => { cloudScoreDel(vid); });
  const scoreAll = () => window.indexedDB ? idbDo('readonly', st => st.getAll()) : Promise.resolve([]);
  function reloadScoreList() {
    scoreVids.clear();
    return scoreAll().then(list => { (list || []).forEach(v => scoreVids.add(v.vid)); renderLib(); updateScoreUI(); }).catch(() => {});
  }
  reloadScoreList();

  let osmdLib = null;
  function loadOSMD() {
    if (window.opensheetmusicdisplay) return Promise.resolve(window.opensheetmusicdisplay);
    if (osmdLib) return osmdLib;
    osmdLib = new Promise((res, rej) => {
      const s = document.createElement('script'); s.src = OSMD_SRC;
      s.onload = () => window.opensheetmusicdisplay ? res(window.opensheetmusicdisplay) : rej(new Error('악보 엔진 로딩 실패'));
      s.onerror = () => { osmdLib = null; s.remove(); rej(new Error('악보 엔진을 불러오지 못했습니다 (네트워크 확인)')); };
      document.head.appendChild(s);
    });
    return osmdLib;
  }

  function sheetMsg(text) {
    $('sheetCur').textContent = ''; $('sheetNext').textContent = '';
    if (text) { const d = document.createElement('div'); d.className = 'msg'; d.textContent = text; $('sheetCur').appendChild(d); }
  }
  function updateScoreUI() {
    const has = !!(sc || scoreLoading || scoreErr);
    document.body.classList.toggle('has-score', has && sheetOn);
    $('sheetBtn').style.display = has ? '' : 'none';
    $('sheetBtn').setAttribute('aria-pressed', String(sheetOn));
    $('scoreFileDel').disabled = !(curVid && scoreVids.has(curVid));
  }
  function clearScore() {
    sc = null; scoreLoading = false; scoreErr = false; sheetMsg('');
    $('barNo').textContent = '–'; $('barBeats').textContent = ''; $('scoreTitle').textContent = '';
    $('scoreFileName').textContent = '없음 · .musicxml / .xml / .mxl';
    updateScoreUI();
  }

  function loadScoreFor(vid, force) {
    if (!force && sc && sc.vid === vid) return;
    const token = ++scoreToken;
    clearScore();
    if (!vid || !window.indexedDB) return;
    scoreGet(vid).then(entry => {
      if (token === scoreToken && entry) renderScore(entry, token);
    }).catch(() => {});
  }

  function renderScore(entry, token) {
    sc = null; scoreErr = false; scoreLoading = true; updateScoreUI();
    $('scoreFileName').textContent = entry.name; $('scoreTitle').textContent = entry.name;
    $('barNo').textContent = '–'; $('barBeats').textContent = '';
    sheetMsg('악보 그리는 중…');
    loadOSMD().then(lib => {
      if (token !== scoreToken) return;
      // 화면 밖에서 고정 폭으로 한 번 그린 뒤 SVG만 가져옵니다.
      const host = document.createElement('div');
      host.style.cssText = 'position:absolute;left:-20000px;top:0;width:1000px;visibility:hidden';
      document.body.appendChild(host);
      const osmd = new lib.OpenSheetMusicDisplay(host, {
        autoResize: false, backend: 'svg', drawingParameters: 'compacttight',
        drawTitle: false, drawSubtitle: false, drawComposer: false, drawLyricist: false, drawCredits: false,
        drawPartNames: false, drawPartAbbreviations: false, drawMeasureNumbers: false
      });
      return osmd.load(entry.data).then(() => {
        if (token !== scoreToken) return;
        try { osmd.EngravingRules.RenderMultipleRestMeasures = false; } catch (e) {}
        osmd.render();
        const built = buildTimeline(osmd);
        const svg = host.querySelector('svg');
        if (!svg || !built.length) throw new Error('마디를 찾지 못했습니다');
        svg.removeAttribute('width'); svg.removeAttribute('height');
        svg.setAttribute('preserveAspectRatio', 'xMidYMid meet');
        const svg2 = svg.cloneNode(true);
        sheetMsg('');
        $('sheetCur').appendChild(svg); $('sheetNext').appendChild(svg2);
        sc = { vid: entry.vid, m: built, svg, svg2, shown: -2, beat: -2 };
        scoreLoading = false; updateScoreUI();
        setStatus('악보 준비 완료 — ' + built.length + '마디 · 시작 위치 = ' + getBar() + '마디');
      }).finally(() => host.remove());
    }).catch(err => {
      if (token !== scoreToken) return;
      const msg = (err && err.message) || String(err);
      log('score error ' + msg);
      sc = null; scoreLoading = false; scoreErr = true;
      sheetMsg('악보를 그리지 못했습니다: ' + msg);
      updateScoreUI();
    });
  }

  // 마디마다 { 마디 번호, 박 수, 곡 처음부터의 시작 박, 잘라 보일 영역(viewBox) }
  function buildTimeline(osmd) {
    const src = osmd.Sheet.SourceMeasures, ml = osmd.GraphicSheet.MeasureList, U = 10 * (osmd.zoom || 1);
    // 줄(system)마다 세로 영역: 위아래 줄과의 중간까지 (가사·코드 포함되도록)
    const systems = [];
    (osmd.GraphicSheet.MusicPages || []).forEach(pg => (pg.MusicSystems || []).forEach(sy => systems.push(sy)));
    const sysTop = sy => sy.StaffLines[0].PositionAndShape.AbsolutePosition.y;
    const sysBot = sy => sy.StaffLines[sy.StaffLines.length - 1].PositionAndShape.AbsolutePosition.y + 4;
    function band(sy) {
      const k = systems.indexOf(sy);
      if (k < 0 || !sy.StaffLines || !sy.StaffLines.length) return null;
      let top = k > 0 ? (sysBot(systems[k - 1]) + sysTop(sy)) / 2 : sysTop(sy) - 5;
      let bot = k < systems.length - 1 ? (sysBot(sy) + sysTop(systems[k + 1])) / 2 : sysBot(sy) + 6;
      if (k === 0 || k === systems.length - 1) sy.StaffLines.forEach(sl => {
        const p = sl.PositionAndShape, y = p.AbsolutePosition.y;
        if (k === 0) top = Math.min(top, y + p.BorderMarginTop - 1);
        if (k === systems.length - 1) bot = Math.max(bot, y + p.BorderMarginBottom + 1);
      });
      return [top, bot];
    }
    let acc = 0, lastBox = null;
    return src.map((m, i) => {
      const ts = m.ActiveTimeSignature, den = ts ? ts.Denominator : 4, num = ts ? ts.Numerator : 4;
      let beats = m.Duration && m.Duration.RealValue > 0 ? m.Duration.RealValue * den : num; // 못갖춘마디는 짧게
      if (!(beats > 0)) beats = 4;
      let x0 = Infinity, x1 = -Infinity, y0 = Infinity, y1 = -Infinity;
      (ml[i] || []).forEach(gm => {
        if (!gm || !gm.PositionAndShape) return;
        const p = gm.PositionAndShape, a = p.AbsolutePosition;
        x0 = Math.min(x0, a.x + p.BorderLeft); x1 = Math.max(x1, a.x + p.BorderRight);
        const sy = gm.ParentStaffLine && gm.ParentStaffLine.ParentMusicSystem;
        const b = sy && band(sy);
        if (b) { y0 = Math.min(y0, b[0]); y1 = Math.max(y1, b[1]); }
        else { y0 = Math.min(y0, a.y - 5); y1 = Math.max(y1, a.y + 9); }
      });
      let box = null;
      if ([x0, x1, y0, y1].every(Number.isFinite) && x1 > x0 && y1 > y0) {
        box = [(x0 - 1) * U, y0 * U, (x1 - x0 + 2) * U, (y1 - y0) * U].map(v => Math.round(v * 10) / 10).join(' ');
        lastBox = box;
      }
      const o = { num: m.MeasureNumber, beats, start: acc, box: box || lastBox };
      acc += beats;
      return o;
    });
  }

  // 유튜브 getCurrentTime()은 띄엄띄엄 갱신되므로 재생 중에는 그 사이를 보간합니다.
  let tRaw = -1, tBase = 0, tAt = 0;
  function videoTime() {
    let raw;
    try { raw = player.getCurrentTime(); } catch (e) { return null; }
    if (!Number.isFinite(raw)) return null;
    const now = performance.now();
    if (raw !== tRaw) { tRaw = raw; tBase = raw; tAt = now; }
    if (!isPlaying()) return raw;
    return tBase + Math.min(1, (now - tAt) / 1000) * getRate();
  }
  function measureAt(beat) {
    const m = sc.m;
    if (beat <= 0) return 0;
    let lo = 0, hi = m.length - 1;
    while (lo < hi) { const mid = (lo + hi + 1) >> 1; if (m[mid].start <= beat) lo = mid; else hi = mid - 1; }
    return lo;
  }
  function anchorIndex() {
    const want = getBar(), m = sc.m;
    const idx = m.findIndex(x => x.num === want);
    return idx >= 0 ? idx : clamp(want - (m[0].num === 0 ? 0 : 1), 0, m.length - 1);
  }
  function scoreTick() {
    requestAnimationFrame(scoreTick);
    if (!sc || !sheetOn || !player || !ready) return;
    const t = videoTime(); if (t == null) return;
    const a = anchorIndex();
    // 카운트 중에는 시작 마디를 미리 보여 줍니다.
    const beat = counting ? sc.m[a].start : sc.m[a].start + (t + LOOKAHEAD - getStart()) * getBpm() / 60;
    const i = measureAt(beat), cur = sc.m[i];
    const nb = Math.max(1, Math.round(cur.beats));
    if (i !== sc.shown) {
      sc.shown = i; sc.beat = -2;
      if (cur.box) sc.svg.setAttribute('viewBox', cur.box);
      const nx = sc.m[i + 1];
      if (nx && nx.box) { sc.svg2.setAttribute('viewBox', nx.box); sc.svg2.style.visibility = ''; }
      else sc.svg2.style.visibility = 'hidden';
      $('barNo').textContent = cur.num + ' / ' + sc.m[sc.m.length - 1].num;
      const bd = $('barBeats');
      if (bd.children.length !== nb) { bd.textContent = ''; for (let k = 0; k < nb; k++) bd.appendChild(document.createElement('i')); }
    }
    const on = counting ? -1 : clamp(Math.floor(beat - cur.start), 0, nb - 1);
    if (on !== sc.beat) { sc.beat = on; [...$('barBeats').children].forEach((d, k) => d.classList.toggle('on', k === on)); }
  }
  requestAnimationFrame(scoreTick);

  function readScoreFile(file) {
    return file.arrayBuffer().then(buf => {
      const u8 = new Uint8Array(buf);
      if (u8[0] === 0x50 && u8[1] === 0x4b) { // .mxl(압축) → OSMD는 바이너리 문자열로 받음
        let s = '';
        for (let i = 0; i < u8.length; i += 0x8000) s += String.fromCharCode.apply(null, u8.subarray(i, i + 0x8000));
        return s;
      }
      const txt = new TextDecoder(u8[0] === 0xff || u8[0] === 0xfe ? 'utf-16' : 'utf-8').decode(u8);
      if (!/<score-(partwise|timewise)/.test(txt)) throw new Error('MusicXML 파일이 아닙니다');
      return txt;
    });
  }
  $('scoreFile').addEventListener('change', function () {
    const file = this.files[0]; this.value = '';
    if (!file) return;
    if (!curVid) { setStatus('먼저 유튜브 영상을 불러온 뒤 악보 파일을 넣으세요.'); return; }
    if (!window.indexedDB) { setStatus('이 브라우저에서는 악보 파일을 저장할 수 없습니다.'); return; }
    const vid = curVid;
    readScoreFile(file).then(data => {
      const entry = { vid, name: file.name.replace(/\.(musicxml|xml|mxl)$/i, ''), data };
      return scorePut(entry).then(() => {
        sheetOn = true; renderLib();
        if (curVid === vid) renderScore(entry, ++scoreToken);
      });
    }).catch(err => setStatus('악보 파일을 읽지 못했습니다: ' + ((err && err.message) || err)));
  });
  $('scoreFileDel').addEventListener('click', function () {
    if (!curVid) return;
    scoreDel(curVid).then(() => { ++scoreToken; clearScore(); renderLib(); setStatus('악보 파일을 뺐습니다.'); }).catch(() => {});
  });
  $('sheetBtn').addEventListener('click', function () { sheetOn = !sheetOn; if (sc) sc.shown = -2; updateScoreUI(); });
  function nudgeBar(d) { el.bar.value = String(clamp(getBar() + d, 0, 9999)); onSettings(); if (sc) sc.shown = -2; }
  $('barPrev').addEventListener('click', () => nudgeBar(-1));
  $('barNext').addEventListener('click', () => nudgeBar(1));
  el.bar.addEventListener('input', () => { if (sc) sc.shown = -2; });

  // ---------- 탭 템포 ----------
  let taps = [];
  el.tap.addEventListener('click', function () {
    const now = performance.now();
    if (taps.length && now - taps[taps.length - 1] > 2500) taps = [];
    taps.push(now);
    if (taps.length > 8) taps.shift();
    if (taps.length >= 2) {
      const avg = (taps[taps.length - 1] - taps[0]) / (taps.length - 1);
      // 탭한 박자는 지금 들리는 속도 기준이므로 재생 속도로 나눠 원곡 BPM으로 저장
      el.bpm.value = String(clamp(Math.round(60000 / avg / getRate()), 30, 300));
      onSettings();
    }
  });

  // ---------- 랜딩: 마지막에 재생한 곡 ----------
  renderLib();
  if (lib.last && /^[\w-]{11}$/.test(lib.last.vid || '')) {
    landing = true;
    const s = lib.last.songId && findSong(lib.last.songId);
    if (s) openSong(s);
    else {
      applySettings(lib.last);
      loadVideo(lib.last.vid, lib.last.start);
      curTitle = lib.last.title || ''; showNow();
    }
  }

  document.addEventListener('keydown', function (e) {
    if ((e.code === 'KeyR' || e.code === 'Home') && !e.ctrlKey && !e.metaKey && !e.altKey) {
      const t = e.target, tag = (t.tagName || '').toLowerCase();
      if (tag === 'textarea' || (tag === 'input' && t.type === 'text')) return;
      e.preventDefault();
      if (!e.repeat) rewind();
      return;
    }
    if (e.code !== 'Space') return;
    if (e.repeat) { e.preventDefault(); return; }
    const t = e.target, tag = (t.tagName || '').toLowerCase();
    // 글자를 입력하는 칸에서만 스페이스를 그대로 둡니다.
    if (tag === 'textarea' || (tag === 'input' && t.type === 'text')) return;
    e.preventDefault();
    if (tag === 'button' || tag === 'select') t.blur();
    spaceAction();
  });
  // 스페이스: 1번 시작(카운트 후 재생) → 2번 정지 → 3번 재시작(멈춘 위치에서 카운트 후 재생)
  // 빠르게 두 번 연속(따따): 시작 위치로 돌아가 1번 상태로 대기
  let lastSpace = -1000;
  function isPlaying() {
    try { const st = player.getPlayerState(); return st === 1 || st === 3; } catch (e) { return false; }
  }
  function spaceAction() {
    if (!ready) return;
    const now = performance.now();
    if (now - lastSpace < 350) { lastSpace = -1000; rewind(); setStatus('시작 위치로 — 스페이스를 누르면 처음부터 시작'); return; }
    lastSpace = now;
    if (counting) { cancelCount(); return; }
    if (isPlaying()) {
      expectPlay = false;
      try { player.pauseVideo(); } catch (e) {}
      setStatus('정지 — 스페이스: 이어서 카운트 후 재생 · 빠르게 두 번: 처음으로');
      return;
    }
    startCount();
  }
  // ---------- 클라우드 저장 (Supabase: Google 로그인 + Postgres, 사용자마다 따로) ----------
  // 테이블: libraries(user_id, folders, songs) / scores(user_id, vid, name, kind, gz, b64, updated_at)
  // 스키마와 보안 규칙은 supabase/schema.sql
  const SB_SRC = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.120.0/+esm';
  const MAX_SCORE_B64 = 4000000;
  const q = p => Promise.resolve(p).then(r => { if (r && r.error) throw r.error; return r ? r.data : null; });
  const userName = u => (u && u.user_metadata && (u.user_metadata.full_name || u.user_metadata.name)) || (u && u.email) || '로그인됨';
  function cloudUI(state, msg) {
    $('acct').hidden = false;
    $('acctDot').dataset.s = state || '';
    const t = $('acctText'); t.textContent = ''; t.title = '';
    if (cloud.user) {
      const b = document.createElement('b'); b.textContent = userName(cloud.user);
      t.append(b, ' · ' + (msg || { ok: '클라우드에 저장됨', saving: '저장 중…', error: '저장 실패' }[state] || '동기화 중…'));
      t.title = cloud.user.email || '';
    } else t.textContent = msg || '로그인하면 내 노래를 클라우드에 저장하고 합주방을 쓸 수 있어요';
    $('loginBtn').hidden = !!cloud.user || !cloud.sb;
    $('logoutBtn').hidden = !cloud.user;
  }
  const errText = e => (e && (e.message || e.code)) || String(e);
  const isPermErr = e => !!e && (e.code === '42501' || /row-level security|permission denied/i.test(e.message || ''));
  function onCloudErr(e) {
    cloudUI('error', isPermErr(e) ? '권한 없음 — supabase/schema.sql 을 실행했는지 확인하세요' : '동기화 오류: ' + errText(e));
  }

  // 노래 목록 올리기 (변경 후 잠깐 모았다가 한 번에)
  function cloudPush() {
    if (!cloud.user || !cloud.loaded) return;
    clearTimeout(cloud.timer);
    cloud.timer = setTimeout(cloudPushNow, 700);
  }
  function cloudPushNow() {
    clearTimeout(cloud.timer);
    if (!cloud.user || !cloud.loaded) return Promise.resolve();
    const body = bodyOf(lib);
    if (body === cloud.lastPushed) return Promise.resolve();
    cloud.lastPushed = body;
    cloud.echo.push(body); if (cloud.echo.length > 8) cloud.echo.shift();
    const uid = cloud.user.id, dk = dirtyKey(), d = JSON.parse(body);
    try { localStorage.setItem(dk, '1'); } catch (e) {}
    cloudUI('saving');
    return q(cloud.sb.from('libraries').upsert({ user_id: uid, folders: d.folders, songs: d.songs, updated_at: new Date().toISOString() }))
      .then(() => {
        if (!cloud.user || cloud.user.id !== uid || cloud.lastPushed !== body) return;
        try { localStorage.removeItem(dk); } catch (e) {}
        cloudUI('ok');
      })
      .catch(e => { if (cloud.lastPushed === body) cloud.lastPushed = null; onCloudErr(e); });
  }
  function afterLibChange() {
    if (curSongId && !findSong(curSongId)) curSongId = null;
    if (selFolder !== 'all' && selFolder !== 'none' && !lib.folders.some(f => f.id === selFolder)) selFolder = 'all';
    armed = null; persist(); renderLib();
  }
  // 클라우드의 노래 목록 반영 (처음 불러올 때 / 다른 기기에서 바뀌었을 때)
  function onLibRemote(remote, initial) {
    const rBody = remote ? bodyOf(remote) : null;
    if (initial) {
      cloud.loaded = true;
      // 이 기기에 아직 못 올린 변경이 있으면 이 기기 것을, 아니면 클라우드 것을 사용
      if (remote && !isDirty()) { lib.folders = remote.folders; lib.songs = remote.songs; }
      if (cloud.pendingMerge) { mergeLib(cloud.pendingMerge); cloud.pendingMerge = null; }
      cloud.lastPushed = rBody;
      afterLibChange();
      if (bodyOf(lib) === rBody) cloudUI('ok');
      return;
    }
    if (!remote || rBody === cloud.lastPushed || cloud.echo.includes(rBody)) return;
    if (isDirty()) { cloudPush(); return; } // 이 기기 변경을 먼저 올림
    cloud.lastPushed = rBody;
    lib.folders = remote.folders; lib.songs = remote.songs;
    afterLibChange();
    cloudUI('ok');
  }
  function fetchLib(initial) {
    if (!cloud.user) return Promise.resolve();
    const uid = cloud.user.id;
    return q(cloud.sb.from('libraries').select('folders,songs').eq('user_id', uid).maybeSingle()).then(d => {
      if (!cloud.user || cloud.user.id !== uid) return;
      onLibRemote(d && Array.isArray(d.folders) && Array.isArray(d.songs) ? { folders: d.folders, songs: d.songs } : null, initial);
    });
  }

  // 악보 파일: 바이트 → (gzip) → base64 로 scores 행 하나에 저장
  function binStr(u8) {
    let s = '';
    for (let i = 0; i < u8.length; i += 0x8000) s += String.fromCharCode.apply(null, u8.subarray(i, i + 0x8000));
    return s;
  }
  function b64ToBytes(b) { const s = atob(b), u8 = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) u8[i] = s.charCodeAt(i); return u8; }
  const pipeBytes = (u8, stream) => new Response(new Blob([u8]).stream().pipeThrough(stream)).arrayBuffer().then(b => new Uint8Array(b));
  async function packScore(data) {
    const bin = data.charCodeAt(0) === 0x50 && data.charCodeAt(1) === 0x4b; // .mxl(이미 압축됨)
    let u8;
    if (bin) { u8 = new Uint8Array(data.length); for (let i = 0; i < data.length; i++) u8[i] = data.charCodeAt(i); }
    else u8 = new TextEncoder().encode(data);
    const gz = !bin && typeof CompressionStream === 'function';
    if (gz) u8 = await pipeBytes(u8, new CompressionStream('gzip'));
    return { kind: bin ? 'bin' : 'txt', gz, b64: btoa(binStr(u8)) };
  }
  async function unpackScore(d) {
    let u8 = b64ToBytes(d.b64);
    if (d.gz) u8 = await pipeBytes(u8, new DecompressionStream('gzip'));
    return d.kind === 'bin' ? binStr(u8) : new TextDecoder().decode(u8);
  }
  function cloudScoreUp(v) {
    if (!cloud.user) return;
    const uid = cloud.user.id;
    cloud.scoreUp.add(v.vid);
    packScore(v.data).then(p => {
      if (p.b64.length > MAX_SCORE_B64) { setStatus('악보 파일이 너무 커서 클라우드에는 저장하지 못했습니다 (이 기기에만 저장됨).'); return; }
      return q(cloud.sb.from('scores').upsert({ user_id: uid, vid: v.vid, name: String(v.name || '악보'), kind: p.kind, gz: p.gz, b64: p.b64, updated_at: v.updatedAt || Date.now() }))
        .then(() => { cloud.scoreUnsynced.delete(v.vid); });
    }).catch(e => { cloud.scoreUnsynced.add(v.vid); setStatus('악보 클라우드 저장 실패: ' + errText(e)); })
      .finally(() => cloud.scoreUp.delete(v.vid));
  }
  function cloudScoreDel(vid) {
    if (!cloud.user) return;
    cloud.scoreUnsynced.delete(vid);
    q(cloud.sb.from('scores').delete().eq('user_id', cloud.user.id).eq('vid', vid)).catch(e => setStatus('악보 클라우드 삭제 실패: ' + errText(e)));
  }
  // 악보는 크기가 커서 실시간 알림 대신 목록(vid, updated_at)만 비교해 필요한 것만 받습니다.
  async function syncScores(first) {
    if (!cloud.user || !window.indexedDB) return;
    const uid = cloud.user.id, same = () => cloud.user && cloud.user.id === uid;
    const rows = await q(cloud.sb.from('scores').select('vid,updated_at').eq('user_id', uid));
    if (!same()) return;
    const remote = new Map((rows || []).map(r => [r.vid, +r.updated_at || 0]));
    const local = await scoreAll().catch(() => []) || [];
    const byVid = new Map(local.map(v => [v.vid, v]));
    const changed = [];
    for (const [vid, ts] of remote) {
      if (!/^[\w-]{11}$/.test(vid)) continue;
      const l = byVid.get(vid);
      if (l && (l.updatedAt || 0) > ts) { cloudScoreUp(l); continue; }
      if (l && (l.updatedAt || 0) === ts) continue;
      try {
        const d = await q(cloud.sb.from('scores').select('name,kind,gz,b64,updated_at').eq('user_id', uid).eq('vid', vid).maybeSingle());
        if (!d || !same()) continue;
        const data = await unpackScore(d);
        if (!same()) return;
        await scorePutLocal({ vid, name: String(d.name || '악보'), data, updatedAt: +d.updated_at || 0 });
        changed.push(vid);
      } catch (e) {}
    }
    for (const v of local) {
      if (remote.has(v.vid)) continue;
      if (first || cloud.scoreUnsynced.has(v.vid)) cloudScoreUp(v); // 이 기기에만 있는 악보 올리기
      else if (!cloud.scoreUp.has(v.vid) && same()) { await scoreDelLocal(v.vid).catch(() => {}); changed.push(v.vid); } // 다른 기기에서 지움
    }
    if (changed.length) { renderLib(); updateScoreUI(); if (curVid && changed.includes(curVid)) loadScoreFor(curVid, true); }
  }
  function syncScoresSoon(first) { syncScores(first).catch(e => { if (isPermErr(e)) onCloudErr(e); }); }

  // 사용자 전환
  function switchNs(next) {
    ns = next;
    try { next ? localStorage.setItem(AKEY, next) : localStorage.removeItem(AKEY); } catch (e) {}
    loadLocalLib(); cloud.baseBody = bodyOf(lib);
    if (curSongId && !findSong(curSongId)) curSongId = null;
    selFolder = 'all'; armed = null;
    renderLib();
    return reloadScoreList().then(() => { if (curVid) loadScoreFor(curVid, true); });
  }
  // 로그아웃하면 이 기기에 남은 그 사용자의 사본을 지움 (공용 기기 대비, 원본은 클라우드에 있음)
  function forgetUser(uid) {
    try { localStorage.removeItem(LKEY + ':' + uid); localStorage.removeItem(LKEY + ':' + uid + ':dirty'); } catch (e) {}
    if (window.indexedDB) try { indexedDB.deleteDatabase(scoreDbName(uid)); } catch (e) {}
  }
  async function onAuth(user) {
    cloud.chans.forEach(c => { try { cloud.sb.removeChannel(c); } catch (e) {} }); cloud.chans = [];
    clearTimeout(cloud.timer); clearInterval(cloud.poll);
    cloud.loaded = false; cloud.lastPushed = null; cloud.echo = []; cloud.user = null;
    cloud.scoreUnsynced.clear();
    if (!user) {
      await sessOnAuth(null);
      if (ns) { const old = ns; await switchNs(''); forgetUser(old); }
      cloudUI('');
      return;
    }
    if (ns !== user.id) {
      const old = ns;
      if (!old && (lib.songs.length || lib.folders.length || scoreVids.size)) {
        // 로그인 전에 이 기기에 저장한 노래/악보는 이 계정으로 옮김
        cloud.pendingMerge = { folders: lib.folders, songs: lib.songs };
        const guestScores = await scoreAll().catch(() => []);
        await switchNs(user.id);
        for (const v of guestScores || []) await scorePutLocal(v).catch(() => {});
        try { localStorage.removeItem(LKEY); } catch (e) {}
        if (window.indexedDB) try { indexedDB.deleteDatabase(scoreDbName('')); } catch (e) {}
        renderLib(); updateScoreUI();
        if (curVid) loadScoreFor(curVid, true);
      } else {
        await switchNs(user.id);
        if (old) forgetUser(old);
      }
    }
    cloud.user = user;
    cloudUI('saving', '불러오는 중…');
    const sb = cloud.sb, uid = user.id;
    let subscribed = false;
    const ch = sb.channel('lib-' + uid)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'libraries', filter: 'user_id=eq.' + uid }, p => {
        const d = p.new;
        if (cloud.loaded && d && Array.isArray(d.folders) && Array.isArray(d.songs)) onLibRemote({ folders: d.folders, songs: d.songs }, false);
      })
      .subscribe(st => {
        // 다시 연결되면 그 사이에 바뀐 것을 한 번 더 받아 옴
        if (st === 'SUBSCRIBED' && subscribed && cloud.loaded) fetchLib(false).catch(onCloudErr);
        if (st === 'SUBSCRIBED') subscribed = true;
      });
    cloud.chans.push(ch);
    await fetchLib(true).catch(onCloudErr);
    syncScoresSoon(true);
    cloud.poll = setInterval(() => { if (!document.hidden) syncScoresSoon(false); }, 60000);
    sessOnAuth(user);
  }
  document.addEventListener('visibilitychange', function () {
    if (document.hidden || !cloud.user || !cloud.loaded) return;
    fetchLib(false).catch(() => {}); syncScoresSoon(false);
  });

  $('loginBtn').addEventListener('click', function () {
    if (!cloud.sb) return;
    cloud.sb.auth.signInWithOAuth({
      provider: 'google',
      options: { redirectTo: location.href.split('#')[0], queryParams: { prompt: 'select_account' } } // 여러 계정 중 고르기
    }).then(r => { if (r && r.error) throw r.error; })
      .catch(e => setStatus('로그인 실패: ' + errText(e) + ' — Supabase Auth의 Google 설정과 Redirect URL을 확인하세요 (README)'));
  });
  let logoutArmed = false;
  $('logoutBtn').addEventListener('click', function () {
    if (!cloud.sb || !cloud.user) return;
    const b = this; b.disabled = true;
    Promise.race([cloudPushNow(), new Promise(r => setTimeout(r, 4000))]).then(() => {
      b.disabled = false;
      if (isDirty() && !logoutArmed) { // 아직 못 올린 변경이 있으면 한 번 더 확인
        logoutArmed = true; b.textContent = '저장 안 된 변경 있음 · 한 번 더';
        return;
      }
      logoutArmed = false; b.textContent = '로그아웃';
      cloud.sb.auth.signOut().then(r => { if (r && r.error) throw r.error; }).catch(e => setStatus('로그아웃 실패: ' + errText(e)));
    });
  });

  // ================================================================
  // ---------- 합주방: 같은 순간에 카운트인 → 각자 녹음 → 트랙 믹서 ----------
  // 1) 방장이 [모두 함께 시작]을 누르면 서버 시계 기준 '지금 + 4초'에 모든 사람이 동시에 카운트인 → 영상 재생
  // 2) 각자 자기 마이크를 녹음 (서로 소리는 안 들림 — 인터넷 지연 때문, 헤드폰 필수)
  // 3) 끝나면 WAV를 올리고, 녹음 첫 샘플이 영상의 몇 초인지(song_start)를 함께 저장
  // 4) 믹서는 영상 재생 위치에 맞춰 모든 트랙을 함께 들려줌 (볼륨/음소거/솔로/싱크 ms)
  // ================================================================
  const S = { sid: null, row: null, ch: null, clockOff: 0, clockRtt: -1, clockT: 0, members: [], online: {}, tracks: [],
              handledTake: 0, isHost: false, status: '대기', pendingUpload: null, armed: null, rooms: [], wantCode: '' };
  const R = { mod: false, stream: null, src: null, node: null, sink: null, an: null, raf: 0, rec: null, vtTimer: 0 };
  const M = { on: false, buf: new Map(), loading: new Set(), gains: new Map(), srcs: [], running: false,
              vt0: 0, ct0: 0, sig: '', bad: 0, master: null, solo: new Set(), saveT: {} };
  const sb = () => cloud.sb;
  const sessMsg = msg => { $('sessMsg').textContent = msg || ''; };
  const roomCodeFromUrl = () => { try { return (new URLSearchParams(location.search).get('room') || '').trim().toUpperCase(); } catch (e) { return ''; } };
  function setRoomParam(code) {
    try {
      const u = new URL(location.href);
      if (code) u.searchParams.set('room', code); else u.searchParams.delete('room');
      history.replaceState(null, '', u.pathname + u.search + u.hash);
    } catch (e) {}
  }
  function inviteLink() {
    const u = new URL(location.href); u.hash = ''; u.search = ''; u.searchParams.set('room', S.row.code);
    return u.href;
  }

  // ----- 화면 -----
  function sessRender() {
    const on = !!S.sid;
    $('sessOut').hidden = on; $('sessIn').hidden = !on;
    $('sessCode').textContent = on ? 'Room · ' + S.row.code : 'Session';
    const loggedIn = !!cloud.user;
    $('sessCreate').disabled = !loggedIn;
    $('sessJoinCode').disabled = $('sessJoinBtn').disabled = !loggedIn;
    if (!on) {
      $('sessNote').textContent = !cloud.sb ? '합주방은 Supabase 설정 후 쓸 수 있어요 (README).'
        : !loggedIn ? (S.wantCode ? '로그인하면 방 ' + S.wantCode + ' 에 들어갑니다.' : '로그인하면 방을 만들거나 코드로 참여할 수 있어요.')
        : '곡을 불러온 뒤 방을 만들고, 초대 링크나 코드를 함께할 사람에게 보내세요.';
      renderRooms();
      return;
    }
    $('sessTitle').textContent = S.row.title || S.row.vid;
    $('sessStart').hidden = !S.isHost;
    $('sessApply').hidden = !S.isHost;
    $('sessDelete').hidden = !S.isHost;
    $('sessStop').textContent = S.isHost ? '모두 정지' : '내 녹음 정지';
    $('sessClock').textContent = S.clockRtt < 0 ? '시계 맞추는 중…' : '시계 오차 ±' + Math.max(1, Math.round(S.clockRtt / 2)) + 'ms';
    $('micBtn').textContent = R.node ? '마이크 끄기' : '마이크 켜기';
    $('retryUp').hidden = !S.pendingUpload;
    $('talkBtn').textContent = T.on ? '💬 대화 끄기' : '💬 대화 켜기';
    renderMembers(); renderTracks();
  }
  function renderRooms() {
    const ul = $('sessList'); ul.textContent = '';
    S.rooms.forEach(r => {
      const li = document.createElement('li'); li.className = 'song';
      const b = document.createElement('button'); b.type = 'button'; b.className = 'open';
      const img = document.createElement('img'); img.loading = 'lazy'; img.alt = ''; img.src = 'https://i.ytimg.com/vi/' + r.vid + '/mqdefault.jpg';
      const txt = document.createElement('span'); txt.className = 'txt';
      const t = document.createElement('span'); t.className = 't'; t.textContent = r.title || r.vid;
      const m = document.createElement('span'); m.className = 'm'; m.textContent = r.code + (r.host_id === (cloud.user && cloud.user.id) ? ' · 내가 방장' : '') + ' · 테이크 ' + r.take;
      txt.append(t, m); b.append(img, txt);
      b.addEventListener('click', () => { audio(); joinByCode(r.code); });
      li.appendChild(b); ul.appendChild(li);
    });
  }
  function loadRooms() {
    if (!cloud.user) { S.rooms = []; return; }
    q(sb().from('session_members').select('joined_at, sessions(id,code,title,vid,host_id,take,created_at)')
      .eq('user_id', cloud.user.id).order('joined_at', { ascending: false }).limit(8))
      .then(rows => { S.rooms = (rows || []).map(r => r.sessions).filter(Boolean); if (!S.sid) renderRooms(); })
      .catch(() => {});
  }
  function renderMembers() {
    const ul = $('sessMembers'); ul.textContent = '';
    const me = cloud.user && cloud.user.id;
    const list = S.members.slice().sort((a, b) => (b.user_id === S.row.host_id) - (a.user_id === S.row.host_id));
    list.forEach(m => {
      const p = (S.online[m.user_id] || [])[0];
      const li = document.createElement('li'); li.className = 'mem' + (p ? ' on' : '');
      const dot = document.createElement('i'); dot.className = 'dot';
      const nm = document.createElement('b'); nm.textContent = (p && p.name) || m.name || '참여자';
      const sub = document.createElement('span');
      const inst = (p && p.inst != null ? p.inst : m.instrument) || '';
      sub.textContent = [m.user_id === S.row.host_id ? '방장' : '', inst, p ? (p.talk ? '💬 ' : '') + (p.mic ? '🎙 ' : '') + (p.status || '') : '오프라인'].filter(Boolean).join(' · ');
      li.append(dot, nm, sub);
      if (m.user_id === me) li.classList.add('me');
      ul.appendChild(li);
    });
  }
  function setMyStatus(s) { S.status = s; presenceTrack(); }
  function presenceTrack() {
    if (!S.ch || !cloud.user) return;
    S.ch.track({ name: userName(cloud.user), inst: $('sessInst').value.trim(), mic: !!R.node, talk: T.on, status: S.status }).catch(() => {});
  }

  // ----- 서버 시계 맞추기: 왕복 시간이 가장 짧은 측정값 사용 -----
  async function syncClock() {
    let best = null;
    for (let i = 0; i < 6; i++) {
      const t0 = Date.now();
      let s;
      try { s = await q(sb().rpc('server_now')); } catch (e) { continue; }
      const t1 = Date.now(), rtt = t1 - t0, off = Number(s) - (t0 + t1) / 2;
      if (Number.isFinite(off) && (!best || rtt < best.rtt)) best = { rtt, off };
    }
    if (best) { S.clockOff = best.off; S.clockRtt = best.rtt; S.clockT = Date.now(); if (S.sid) sessRender(); }
  }

  // ----- 방 만들기 / 참여 / 나가기 -----
  async function createRoom() {
    if (!cloud.user) return sessMsg('먼저 로그인하세요.');
    if (!curVid || !ready) return sessMsg('먼저 유튜브 곡을 불러오세요. 지금 곡과 설정으로 방이 만들어져요.');
    audio();
    let row = null;
    for (let i = 0; i < 3 && !row; i++) {
      try {
        row = await q(sb().from('sessions').insert({ vid: curVid, title: curTitle || '', bpm: getBpm(), beats: getBeats(), start_sec: getStart(), bar: getBar() }).select().single());
      } catch (e) { if (e.code !== '23505' || i === 2) { sessMsg('방을 만들지 못했습니다: ' + errText(e)); return; } }
    }
    await enterRoom(row);
    sessMsg('방을 만들었어요. [초대 링크 복사]로 함께할 사람에게 보내세요.');
  }
  async function joinByCode(code) {
    code = String(code || '').trim().toUpperCase();
    if (!/^[0-9A-Z]{6}$/.test(code)) return sessMsg('방 코드는 6자리예요.');
    if (!cloud.user) { S.wantCode = code; sessRender(); return; }
    try {
      const row = await q(sb().rpc('join_session', { p_code: code }));
      await enterRoom(Array.isArray(row) ? row[0] : row);
    } catch (e) {
      sessMsg(/not found/.test(errText(e)) ? '방 ' + code + ' 을 찾지 못했습니다.' : '참여 실패: ' + errText(e));
      setRoomParam('');
    }
  }
  async function enterRoom(row) {
    if (!row) return;
    if (S.sid) await leaveRoom(true);
    S.sid = row.id; S.row = row; S.isHost = row.host_id === cloud.user.id; S.handledTake = row.take;
    S.members = []; S.online = {}; S.tracks = []; S.status = R.node ? '마이크 준비' : '대기'; S.wantCode = ''; S.clockRtt = -1;
    setRoomParam(row.code);
    applyRoomSong(row, null);
    sessRender();
    subscribeRoom();
    syncClock();
    loadMembers(); loadTracks();
    clearInterval(S.clockTimer);
    S.clockTimer = setInterval(() => { if (S.sid && !counting && !R.rec) syncClock(); }, 120000);
  }
  async function leaveRoom(quiet) {
    if (R.rec) recAbort();
    mixHalt();
    clearInterval(S.clockTimer);
    if (S.ch) { try { await sb().removeChannel(S.ch); } catch (e) {} }
    S.ch = null; S.sid = null; S.row = null; S.members = []; S.tracks = []; S.online = {}; S.pendingUpload = null; S.armed = null;
    M.buf.clear(); M.gains.clear(); M.solo.clear(); M.loading.clear();
    M.on = false; M.userSet = false; $('mixOn').checked = false;
    talkOff();
    setRoomParam('');
    if (!quiet) { sessRender(); sessMsg(''); loadRooms(); }
  }
  function roomGone() {
    if (!S.sid) return;
    leaveRoom().then(() => sessMsg('방장이 방을 삭제했습니다.'));
  }
  // 방의 곡/설정 적용 (내 싱크 보정 ms 는 기기마다 달라서 그대로 둠)
  function applyRoomSong(row, prev) {
    const songChanged = !prev || ['bpm', 'beats', 'start_sec', 'bar'].some(k => prev[k] !== row[k]);
    if (prev && prev.vid === row.vid && !songChanged) return;
    el.bpm.value = String(Math.round(row.bpm * 100) / 100); el.beatsN.value = String(row.beats);
    el.start.value = String(row.start_sec); el.bar.value = String(row.bar);
    drawBeats(0); updateEff(); save(); if (sc) sc.shown = -2;
    if (row.vid !== curVid) {
      el.url.value = 'https://youtu.be/' + row.vid;
      curSongId = null; landing = false; save();
      loadVideo(row.vid, row.start_sec);
      curTitle = row.title || ''; showNow(); renderLib();
    } else if (ready && !counting && !isPlaying()) {
      try { player.seekTo(getStart(), true); } catch (e) {}
    }
  }

  // ----- 실시간 채널 -----
  function subscribeRoom() {
    const sid = S.sid;
    let first = true;
    S.ch = sb().channel('room-' + sid, { config: { presence: { key: cloud.user.id }, broadcast: { self: false } } })
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'sessions', filter: 'id=eq.' + sid }, p => onRoomRow(p.new))
      .on('postgres_changes', { event: 'DELETE', schema: 'public', table: 'sessions' }, p => { if (p.old && p.old.id === sid) roomGone(); })
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'tracks', filter: 'session_id=eq.' + sid }, loadTracksSoon)
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'tracks', filter: 'session_id=eq.' + sid }, p => onTrackRow(p.new))
      .on('postgres_changes', { event: 'DELETE', schema: 'public', table: 'tracks' }, p => { if (p.old && S.tracks.some(t => t.id === p.old.id)) loadTracksSoon(); })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'session_members', filter: 'session_id=eq.' + sid }, () => loadMembers())
      .on('broadcast', { event: 'take' }, m => onTake(m.payload))
      .on('broadcast', { event: 'stop' }, m => onStopSignal(m.payload))
      .on('broadcast', { event: 'rtc' }, m => onRtc(m.payload))
      .on('presence', { event: 'sync' }, () => { if (S.ch) { S.online = S.ch.presenceState(); renderMembers(); talkSync(); } })
      .subscribe(st => {
        if (st !== 'SUBSCRIBED' || S.sid !== sid) return;
        presenceTrack();
        if (!first) { refreshRoom(); loadMembers(); loadTracks(); } // 다시 연결: 그 사이 바뀐 것 받기
        first = false;
      });
  }
  function refreshRoom() {
    const sid = S.sid;
    q(sb().from('sessions').select('*').eq('id', sid).maybeSingle()).then(row => {
      if (S.sid !== sid) return;
      if (!row) roomGone(); else onRoomRow(row);
    }).catch(() => {});
  }
  function onRoomRow(row) {
    if (!row || row.id !== S.sid) return;
    const prev = S.row; S.row = row;
    if (!S.isHost) applyRoomSong(row, prev);
    if (row.state === 'recording' && row.take > S.handledTake && row.start_at) onTake({ take: row.take, start_at: row.start_at });
    if (row.state === 'lobby' && prev && prev.state === 'recording') onStopSignal({ take: row.take });
    sessRender();
  }
  function loadMembers() {
    const sid = S.sid; if (!sid) return;
    q(sb().from('session_members').select('user_id,name,instrument,joined_at').eq('session_id', sid).order('joined_at')).then(rows => {
      if (S.sid !== sid) return;
      S.members = rows || [];
      const me = S.members.find(m => m.user_id === cloud.user.id);
      if (me && document.activeElement !== $('sessInst')) $('sessInst').value = me.instrument || '';
      if (!me) { leaveRoom().then(() => sessMsg('방에서 나가졌습니다.')); return; }
      renderMembers();
    }).catch(() => {});
  }

  // ----- 테이크 시작 / 정지 -----
  async function hostStart() {
    if (!S.isHost) return;
    audio();
    if (!ready) return sessMsg('영상이 준비되면 시작할 수 있어요.');
    if (R.rec) return sessMsg('녹음 중입니다. 먼저 정지하세요.');
    $('sessStart').disabled = true;
    try {
      if (S.clockRtt < 0 || Date.now() - S.clockT > 60000) await syncClock();
      const row = await q(sb().rpc('start_take', { sid: S.sid, lead_ms: 4000 }));
      const r = Array.isArray(row) ? row[0] : row;
      S.ch && S.ch.send({ type: 'broadcast', event: 'take', payload: { take: r.take, start_at: r.start_at } });
      S.row = r; onTake({ take: r.take, start_at: r.start_at });
    } catch (e) { sessMsg('시작하지 못했습니다: ' + errText(e)); }
    finally { $('sessStart').disabled = false; }
  }
  async function hostOrSelfStop() {
    if (S.isHost && S.row && S.row.state === 'recording') {
      try {
        const row = await q(sb().rpc('stop_take', { sid: S.sid }));
        const r = Array.isArray(row) ? row[0] : row;
        S.row = r;
        S.ch && S.ch.send({ type: 'broadcast', event: 'stop', payload: { take: r.take } });
      } catch (e) { sessMsg('정지 신호를 보내지 못했습니다: ' + errText(e)); }
    }
    onStopSignal(null);
  }
  function onTake(p) {
    if (!S.sid || !p || !(p.take > S.handledTake)) return;
    S.handledTake = p.take;
    runTake(p.take, (Date.parse(p.start_at) - S.clockOff - Date.now()) / 1000, false);
  }
  // solo: 혼자 쌓기 녹음 (다른 사람과 동시에 시작하지 않음)
  function runTake(take, lead, solo) {
    const p = { take };
    if (!ready) { sessMsg('영상이 준비되지 않아 테이크 ' + p.take + '에 못 들어갔어요.'); return; }
    if (lead < 0.25) { sessMsg('시작 신호가 늦게 도착해 테이크 ' + p.take + '는 건너뜁니다 (네트워크 확인).'); return; }
    if (R.rec) recAbort();
    if (counting) cancelCount();
    mixHalt();
    try { player.setPlaybackRate(1); } catch (e) {}
    try { player.pauseVideo(); player.seekTo(getStart(), true); } catch (e) {}
    const recOn = (solo || $('recWant').checked) && !!R.node;
    if (recOn) recBegin(p.take);
    const t = startCount(lead, { rate1: true });
    if (!t) { if (R.rec) recAbort(); return; }
    if (R.rec) { R.rec.t0 = t.t0; R.rec.tDown = t.tDown; }
    if (ctx && ctx.state !== 'running') sessMsg('소리가 꺼져 있어요 — 화면을 한 번 누르세요.');
    else sessMsg((solo ? '혼자 쌓기 녹음' : '테이크 ' + p.take) + ' — ' + lead.toFixed(1) + '초 뒤 카운트 시작' + (recOn ? ' · 녹음 중' : $('recWant').checked ? ' · 마이크가 꺼져 있어 녹음 안 함' : '')
      + (M.on && M.buf.size ? ' · 기존 트랙 ' + M.buf.size + '개 함께 들림' : ''));
    setMyStatus(recOn ? '녹음 중' : '함께 재생');
  }
  function soloTake() {
    audio();
    if (!R.node) return sessMsg('먼저 마이크를 켜세요.');
    if (R.rec || counting) return sessMsg('이미 진행 중입니다.');
    if (S.row.state === 'recording') return sessMsg('방 전체 테이크가 진행 중이에요.');
    runTake(Math.max(1, S.row.take), 1.0, true);
  }
  function onStopSignal(p) {
    if (R.rec && (!p || R.rec.take <= p.take)) recStop();
    if (counting) cancelCount();
    try { if (isPlaying()) player.pauseVideo(); } catch (e) {}
  }

  // ----- 마이크 -----
  const REC_SRC = [
    'class CountinRec extends AudioWorkletProcessor {',
    '  constructor() { super(); this.on = false; this.buf = new Float32Array(8192); this.n = 0; this.f0 = 0;',
    '    this.port.onmessage = e => {',
    '      if (e.data === "start") { this.n = 0; this.on = true; }',
    '      else if (e.data === "stop") { this.flush(); this.on = false; this.port.postMessage({ end: true }); }',
    '    }; }',
    '  flush() { if (this.n) { this.port.postMessage({ f: this.f0, d: this.buf.slice(0, this.n) }); this.n = 0; } }',
    '  process(inputs) {',
    '    const ch = inputs[0] && inputs[0][0];',
    '    if (this.on && ch) for (let i = 0; i < ch.length; i++) {',
    '      if (this.n === 0) this.f0 = currentFrame + i;',
    '      this.buf[this.n++] = ch[i];',
    '      if (this.n === this.buf.length) this.flush();',
    '    }',
    '    return true;',
    '  }',
    '}',
    'registerProcessor("countin-rec", CountinRec);'
  ].join('\n');
  async function listMics() {
    if (!navigator.mediaDevices || !navigator.mediaDevices.enumerateDevices) return;
    const sel = $('micSel'), keep = sel.value;
    const devs = (await navigator.mediaDevices.enumerateDevices().catch(() => [])).filter(d => d.kind === 'audioinput');
    sel.textContent = '';
    const o0 = document.createElement('option'); o0.value = ''; o0.textContent = '기본 마이크'; sel.appendChild(o0);
    devs.forEach((d, i) => { if (!d.deviceId || d.deviceId === 'default') return; const o = document.createElement('option'); o.value = d.deviceId; o.textContent = d.label || ('마이크 ' + (i + 1)); sel.appendChild(o); });
    sel.value = [...sel.options].some(o => o.value === keep) ? keep : '';
  }
  async function micOn() {
    const a = audio();
    if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia || !a.audioWorklet) throw new Error('이 브라우저는 녹음을 지원하지 않습니다 (https 주소인지 확인)');
    if (!R.mod) {
      const url = URL.createObjectURL(new Blob([REC_SRC], { type: 'application/javascript' }));
      try { await a.audioWorklet.addModule(url); } finally { URL.revokeObjectURL(url); }
      R.mod = true;
    }
    const dev = $('micSel').value;
    // 악기 녹음: 에코 제거·잡음 제거·자동 볼륨은 끔
    R.stream = await navigator.mediaDevices.getUserMedia({ audio: {
      deviceId: dev ? { exact: dev } : undefined, echoCancellation: false, noiseSuppression: false, autoGainControl: false, channelCount: 1
    } });
    R.src = a.createMediaStreamSource(R.stream);
    R.node = new AudioWorkletNode(a, 'countin-rec', { numberOfInputs: 1, numberOfOutputs: 1, outputChannelCount: [1] });
    R.sink = a.createGain(); R.sink.gain.value = 0;
    R.an = a.createAnalyser(); R.an.fftSize = 1024;
    R.src.connect(R.node); R.node.connect(R.sink).connect(a.destination); R.src.connect(R.an);
    R.node.port.onmessage = onRecMsg;
    R.stream.getAudioTracks().forEach(t => t.addEventListener('ended', () => { if (R.rec) recStop(); micOff(); sessMsg('마이크 연결이 끊겼습니다.'); }));
    listMics(); meter();
    setMyStatus('마이크 준비');
  }
  function micOff() {
    if (R.rec) recAbort();
    cancelAnimationFrame(R.raf);
    try { R.stream && R.stream.getTracks().forEach(t => t.stop()); } catch (e) {}
    try { R.src && R.src.disconnect(); R.node && R.node.disconnect(); R.sink && R.sink.disconnect(); } catch (e) {}
    R.stream = R.src = R.node = R.sink = R.an = null;
    $('micLvl').style.width = '0';
    setMyStatus('대기'); sessRender();
  }
  function meter() {
    cancelAnimationFrame(R.raf);
    const buf = new Float32Array(1024);
    const tick = () => {
      if (!R.an) return;
      R.an.getFloatTimeDomainData(buf);
      let pk = 0; for (let i = 0; i < buf.length; i++) pk = Math.max(pk, Math.abs(buf[i]));
      const db = pk > 0 ? 20 * Math.log10(pk) : -100;
      const w = clamp((db + 60) / 60, 0, 1);
      const bar = $('micLvl'); bar.style.width = (w * 100).toFixed(1) + '%'; bar.classList.toggle('hot', pk > 0.98);
      R.raf = requestAnimationFrame(tick);
    };
    tick();
  }
  // 소리 출력 + 입력 지연(초). 들은 박자에 맞춰 연주한 소리는 이만큼 늦게 녹음됩니다.
  function latencyEstimate() {
    let inLat = 0;
    try { const s = R.stream.getAudioTracks()[0].getSettings(); inLat = Number(s.latency) || 0; } catch (e) {}
    return (ctx.baseLatency || 0) + (ctx.outputLatency || 0) + inLat;
  }

  // ----- 녹음 -----
  function recBegin(take) {
    R.rec = { take, chunks: [], t0: null, tDown: null, sr: ctx.sampleRate, vt: [], played: false, stopping: false, lat: latencyEstimate() };
    R.node.port.postMessage('start');
    clearInterval(R.vtTimer);
    // 녹음하는 동안 (AudioContext 시간, 영상 시간) 짝을 모아 둠 → 녹음과 영상의 정확한 관계 계산
    R.vtTimer = setInterval(() => {
      const r = R.rec; if (!r || r.stopping || !player) return;
      let st; try { st = player.getPlayerState(); } catch (e) { return; }
      if (st !== 1) return;
      if (!r.played) { r.played = true; r.playAt = performance.now(); return; }
      if (performance.now() - r.playAt < 700) return; // 재생 직후 흔들림은 버림
      let v; try { v = player.getCurrentTime(); } catch (e) { return; }
      if (Number.isFinite(v)) r.vt.push([ctx.currentTime, v]);
      if (r.vt.length > 6000) r.vt.splice(0, 1000);
    }, 50);
  }
  function onRecMsg(e) {
    const r = R.rec; if (!r) return;
    if (e.data && e.data.d) r.chunks.push(e.data);
    else if (e.data && e.data.end && r.stopping) { R.rec = null; recFinish(r); }
  }
  function recStop() {
    const r = R.rec; if (!r || r.stopping) return;
    r.stopping = true; clearInterval(R.vtTimer);
    try { R.node.port.postMessage('stop'); } catch (e) { R.rec = null; }
    setMyStatus('저장 중');
  }
  function recAbort() {
    const r = R.rec; if (!r) return;
    R.rec = null; clearInterval(R.vtTimer);
    try { R.node && R.node.port.postMessage('stop'); } catch (e) {}
    setMyStatus(R.node ? '마이크 준비' : '대기');
  }
  function encodeWav(pcm, sr) {
    const n = pcm.length, b = new ArrayBuffer(44 + n * 2), v = new DataView(b);
    const w = (o, s) => { for (let i = 0; i < s.length; i++) v.setUint8(o + i, s.charCodeAt(i)); };
    w(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); w(8, 'WAVE'); w(12, 'fmt ');
    v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true);
    v.setUint32(24, sr, true); v.setUint32(28, sr * 2, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true);
    w(36, 'data'); v.setUint32(40, n * 2, true);
    for (let i = 0, o = 44; i < n; i++, o += 2) { const x = Math.max(-1, Math.min(1, pcm[i])); v.setInt16(o, x < 0 ? x * 0x8000 : x * 0x7fff, true); }
    return new Blob([b], { type: 'audio/wav' });
  }
  async function recFinish(r) {
    const ch = r.chunks, sr = r.sr;
    setMyStatus(R.node ? '마이크 준비' : '대기');
    if (!ch.length) { sessMsg('녹음된 소리가 없습니다 (마이크 확인).'); return; }
    const f0 = ch[0].f, last = ch[ch.length - 1], f1 = last.f + last.d.length;
    // 카운트 시작 0.3초 전부터만 남김 (못갖춘마디 대비)
    const cut = r.t0 != null ? Math.max(f0, Math.round((r.t0 - 0.3) * sr)) : f0;
    const n = f1 - cut;
    if (n < sr * 1) { sessMsg('녹음이 너무 짧아 저장하지 않았습니다.'); return; }
    const pcm = new Float32Array(n);
    for (const c of ch) {
      const off = c.f - cut;
      if (off + c.d.length <= 0 || off >= n) continue;
      if (off < 0) pcm.set(c.d.subarray(-off, Math.min(c.d.length, n - off)), 0);
      else pcm.set(c.d.subarray(0, Math.min(c.d.length, n - off)), off);
    }
    const T0 = cut / sr;
    // 영상 시간 ≈ c + AudioContext 시간. 영상 쪽 값은 늦게 전달되는 일이 많아 위쪽(75%) 값을 씀
    const nominal = getStart() - ((r.tDown != null ? r.tDown : T0) + getOffset() / 1000);
    let c = nominal;
    if (r.vt.length >= 10) {
      const d = r.vt.map(p => p[1] - p[0]).sort((a, b) => a - b);
      const est = d[Math.floor(d.length * 0.75)];
      if (Math.abs(est - nominal) < 3) c = est;
    }
    const manual = (parseFloat($('sessLat').value) || 0) / 1000;
    const songStart = c + T0 - r.lat - manual;
    const blob = encodeWav(pcm, sr);
    const row = {
      id: (crypto.randomUUID ? crypto.randomUUID() : null), session_id: S.sid, take: r.take,
      name: userName(cloud.user), instrument: $('sessInst').value.trim(),
      duration: n / sr, sample_rate: sr, song_start: songStart
    };
    if (!row.id || !S.sid) { offerDownload(blob, r.take); return; }
    row.path = S.sid + '/' + cloud.user.id + '/' + row.id + '.wav';
    S.pendingUpload = { blob, row };
    await uploadPending();
  }
  async function uploadPending() {
    const p = S.pendingUpload; if (!p || !S.sid) return;
    if (p.blob.size > 50 * 1024 * 1024) { sessMsg('녹음 파일이 50MB를 넘어 올리지 못했습니다 — 이 기기에 저장합니다.'); offerDownload(p.blob, p.row.take); S.pendingUpload = null; sessRender(); return; }
    setMyStatus('업로드 중'); sessMsg('녹음 올리는 중… (' + (p.blob.size / 1048576).toFixed(1) + 'MB)');
    try {
      await q(sb().storage.from('recordings').upload(p.row.path, p.blob, { contentType: 'audio/wav', upsert: true }));
      try { await q(sb().from('tracks').insert(p.row)); }
      catch (e) { if (e.code !== '23505') throw e; } // 이미 들어감(다시 시도)
      S.pendingUpload = null;
      sessMsg('테이크 ' + p.row.take + ' 녹음을 올렸어요 (' + fmtTime(p.row.duration) + ').');
      setMyStatus('업로드 완료');
      loadTracks();
    } catch (e) {
      sessMsg('업로드 실패: ' + errText(e) + ' — [업로드 다시 시도]를 누르세요.');
      setMyStatus('업로드 실패');
    }
    sessRender();
  }
  function offerDownload(blob, take) {
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob); a.download = 'countin-take' + take + '.wav';
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 5000);
  }
  // 영상이 끝나거나 사용자가 멈추면 녹음도 끝냄
  videoStateHook = function (st) {
    const r = R.rec; if (!r || r.stopping) return;
    if (st === 0) recStop();
    else if (st === 2 && r.played && (Date.now() - playT > 6000 || retries >= 3)) recStop();
  };
  countCancelHook = function () { if (R.rec && !R.rec.played && !R.rec.stopping) { recAbort(); sessMsg('카운트를 취소해 이번 녹음은 버렸습니다.'); } };

  // ----- 트랙 믹서 -----
  let tracksT = 0;
  function loadTracksSoon() { clearTimeout(tracksT); tracksT = setTimeout(loadTracks, 250); }
  function loadTracks() {
    const sid = S.sid; if (!sid) return;
    q(sb().from('tracks').select('*').eq('session_id', sid).order('take').order('created_at')).then(rows => {
      if (S.sid !== sid) return;
      S.tracks = rows || [];
      const ids = new Set(S.tracks.map(t => t.id));
      [...M.buf.keys()].forEach(k => { if (!ids.has(k)) { M.buf.delete(k); const g = M.gains.get(k); if (g) { g.disconnect(); M.gains.delete(k); } } });
      [...M.solo].forEach(k => { if (!ids.has(k)) M.solo.delete(k); });
      if (S.tracks.length && !M.on && !M.userSet) { M.on = true; $('mixOn').checked = true; } // 먼저 녹음된 트랙을 들으며 연주
      renderTracks(true);
      if (M.on) loadBuffers();
    }).catch(e => sessMsg('트랙 목록 오류: ' + errText(e)));
  }
  function onTrackRow(row) {
    const t = row && S.tracks.find(x => x.id === row.id); if (!t) return;
    if (M.saveT[t.id]) return; // 내가 바꾸는 중이면 내 값을 유지
    Object.assign(t, { gain: row.gain, muted: row.muted, offset_ms: row.offset_ms });
    renderTracks(false); mixGains();
  }
  function loadBuffers() {
    const a = audio();
    S.tracks.forEach(t => {
      if (M.buf.has(t.id) || M.loading.has(t.id)) return;
      M.loading.add(t.id); renderTracks(false);
      q(sb().storage.from('recordings').download(t.path))
        .then(blob => blob.arrayBuffer())
        .then(ab => new Promise((res, rej) => a.decodeAudioData(ab, res, rej)))
        .then(buf => { if (S.tracks.some(x => x.id === t.id)) M.buf.set(t.id, buf); })
        .catch(e => sessMsg('트랙을 불러오지 못했습니다 (' + (t.name || '') + '): ' + errText(e)))
        .finally(() => { M.loading.delete(t.id); renderTracks(false); });
    });
  }
  function trackAudible(t) { return !t.muted && (!M.solo.size || M.solo.has(t.id)); }
  function mixGain(t) {
    let g = M.gains.get(t.id);
    if (!g) {
      if (!M.master) { M.master = ctx.createGain(); M.master.connect(ctx.destination); }
      g = ctx.createGain(); g.connect(M.master); M.gains.set(t.id, g);
    }
    g.gain.setTargetAtTime(trackAudible(t) ? Math.max(0, +t.gain || 0) : 0, ctx.currentTime, 0.015);
    return g;
  }
  function mixGains() { if (ctx) S.tracks.forEach(t => { if (M.gains.has(t.id)) mixGain(t); }); }
  const mixSig = rate => S.tracks.filter(t => M.buf.has(t.id)).map(t => t.id + ':' + t.offset_ms + ':' + t.song_start).join(',') + '|' + rate;
  function mixHalt() {
    M.srcs.forEach(s => { try { s.stop(); } catch (e) {} try { s.disconnect(); } catch (e) {} });
    M.srcs = []; M.running = false; M.bad = 0;
  }
  function mixStart(vt, rate, sig) {
    const ct0 = ctx.currentTime + 0.06, vt0 = vt + 0.06 * rate;
    S.tracks.forEach(t => {
      const b = M.buf.get(t.id); if (!b) return;
      const pos = vt0 - t.song_start - (+t.offset_ms || 0) / 1000;
      if (pos >= b.duration) return;
      const s = ctx.createBufferSource(); s.buffer = b; s.playbackRate.value = rate;
      s.connect(mixGain(t));
      if (pos >= 0) s.start(ct0, pos); else s.start(ct0 - pos / rate);
      M.srcs.push(s);
    });
    M.running = true; M.vt0 = vt0; M.ct0 = ct0; M.sig = sig; M.bad = 0;
  }
  // 영상 위치를 따라가며 트랙 재생 (어긋나면 다시 맞춤)
  setInterval(function mixTick() {
    if (!M.on || !S.sid || !player || !ready || !ctx || counting) { if (M.running) mixHalt(); return; }
    let st, vt; try { st = player.getPlayerState(); vt = player.getCurrentTime(); } catch (e) { st = -1; }
    if (st !== 1 || !Number.isFinite(vt)) { if (M.running) mixHalt(); return; }
    const rate = getRate(), sig = mixSig(rate);
    if (M.running && sig === M.sig) {
      const exp = M.vt0 + (ctx.currentTime - M.ct0) * rate;
      if (Math.abs(exp - vt) < 0.08) { M.bad = 0; return; }
      if (++M.bad < 3) return;
    }
    mixHalt();
    if (ctx.state === 'running') mixStart(vt, rate, sig);
  }, 100);

  function saveMix(t) {
    clearTimeout(M.saveT[t.id]);
    M.saveT[t.id] = setTimeout(() => {
      q(sb().from('tracks').update({ gain: +t.gain, muted: !!t.muted, offset_ms: +t.offset_ms }).eq('id', t.id))
        .catch(e => sessMsg('믹스 저장 실패: ' + errText(e)))
        .finally(() => { delete M.saveT[t.id]; });
    }, 400);
  }
  function deleteTrack(t) {
    q(sb().storage.from('recordings').remove([t.path])).catch(() => {})
      .then(() => q(sb().from('tracks').delete().eq('id', t.id)))
      .then(loadTracks)
      .catch(e => sessMsg('트랙 삭제 실패: ' + errText(e)));
  }
  function renderTracks(rebuild) {
    const ul = $('tracks'), me = cloud.user && cloud.user.id;
    $('trackCount').textContent = 'Tracks · ' + S.tracks.length;
    const keys = S.tracks.map(t => t.id).join(',');
    if (!rebuild && ul.dataset.keys === keys) { // 값만 갱신 (조작 중인 칸은 그대로)
      S.tracks.forEach(t => {
        const li = ul.querySelector('[data-id="' + t.id + '"]'); if (!li) return;
        const g = li.querySelector('.tg'), o = li.querySelector('.to');
        if (document.activeElement !== g) g.value = t.gain;
        if (document.activeElement !== o) o.value = Math.round(+t.offset_ms || 0);
        li.querySelector('.tm').setAttribute('aria-pressed', String(!!t.muted));
        li.querySelector('.ts').setAttribute('aria-pressed', String(M.solo.has(t.id)));
        li.querySelector('.tgv').textContent = Math.round(t.gain * 100);
        li.querySelector('.tst').textContent = M.buf.has(t.id) ? '' : M.loading.has(t.id) ? '불러오는 중…' : M.on ? '대기' : '';
        const d = li.querySelector('.del'); if (d) d.textContent = S.armed === t.id ? '삭제 확인' : '삭제';
      });
      return;
    }
    ul.dataset.keys = keys; ul.textContent = '';
    if (!S.tracks.length) {
      const li = document.createElement('li'); li.className = 'empty';
      li.textContent = '아직 녹음이 없어요. 마이크를 켜고 방장이 [모두 함께 시작]을 누르면 각자 녹음돼요.';
      ul.appendChild(li); return;
    }
    S.tracks.forEach(t => {
      const li = document.createElement('li'); li.className = 'trk'; li.dataset.id = t.id;
      const h = document.createElement('div'); h.className = 'trk-h';
      const nm = document.createElement('b'); nm.textContent = (t.instrument ? t.instrument + ' · ' : '') + (t.name || '참여자');
      const meta = document.createElement('span'); meta.className = 'mono'; meta.textContent = 'T' + t.take + ' · ' + fmtTime(t.duration);
      const stt = document.createElement('span'); stt.className = 'tst';
      const m = btn('M', 'tb tm', () => { t.muted = !t.muted; mixGains(); saveMix(t); renderTracks(false); }); m.title = '음소거';
      const s = btn('S', 'tb ts', () => { M.solo.has(t.id) ? M.solo.delete(t.id) : M.solo.add(t.id); mixGains(); renderTracks(false); }); s.title = '솔로 (나만 듣기)';
      h.append(nm, meta, stt, m, s);
      if (t.user_id === me || S.isHost) {
        h.appendChild(btn(S.armed === t.id ? '삭제 확인' : '삭제', 'del', () => {
          if (S.armed === t.id) { S.armed = null; deleteTrack(t); } else { S.armed = t.id; renderTracks(false); }
        }));
      }
      const c = document.createElement('div'); c.className = 'trk-c';
      const g = document.createElement('input'); g.type = 'range'; g.min = '0'; g.max = '1.5'; g.step = '0.05'; g.className = 'tg'; g.value = t.gain;
      g.setAttribute('aria-label', '볼륨');
      const gv = document.createElement('span'); gv.className = 'tgv mono';
      g.addEventListener('input', () => { t.gain = parseFloat(g.value); gv.textContent = Math.round(t.gain * 100); mixGains(); saveMix(t); });
      const o = document.createElement('input'); o.type = 'number'; o.step = '5'; o.className = 'to field'; o.value = Math.round(+t.offset_ms || 0);
      o.title = '싱크(ms): 이 트랙이 늦게 들리면 −, 빠르면 +'; o.setAttribute('aria-label', '싱크 ms');
      const setOff = v => { t.offset_ms = clamp(Math.round(v), -5000, 5000); o.value = t.offset_ms; saveMix(t); };
      o.addEventListener('change', () => setOff(parseFloat(o.value) || 0));
      const mn = btn('−10', 'tb', () => setOff((+t.offset_ms || 0) - 10)), pl = btn('+10', 'tb', () => setOff((+t.offset_ms || 0) + 10));
      const ms = document.createElement('span'); ms.className = 'cap'; ms.textContent = 'ms';
      c.append(g, gv, mn, o, ms, pl);
      li.append(h, c); ul.appendChild(li);
    });
    renderTracks(false);
  }

  // ----- 대화(토크백): 테이크 사이에 서로 말하고 듣기 (WebRTC, 1:1 연결을 사람 수만큼) -----
  // 지연이 있어 연주용이 아니라 대화용. 카운트·녹음·합주 재생 중에는 자동으로 잠시 꺼집니다.
  const T = { on: false, stream: null, peers: new Map(), hold: false };
  const RTC_CFG = { iceServers: [{ urls: ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302'] }] };
  const myId = () => cloud.user && cloud.user.id;
  function rtcSend(to, msg) { if (S.ch) S.ch.send({ type: 'broadcast', event: 'rtc', payload: Object.assign({ from: myId(), to }, msg) }); }
  function peerClose(id) {
    const p = T.peers.get(id); if (!p) return;
    T.peers.delete(id);
    try { p.pc.close(); } catch (e) {}
    if (p.el) { p.el.srcObject = null; p.el.remove(); }
  }
  function peerMake(id) {
    peerClose(id);
    const pc = new RTCPeerConnection(RTC_CFG), p = { pc, el: null, cand: [] };
    T.peers.set(id, p);
    T.stream.getTracks().forEach(t => pc.addTrack(t, T.stream));
    pc.onicecandidate = e => { if (e.candidate) rtcSend(id, { type: 'cand', cand: e.candidate.toJSON ? e.candidate.toJSON() : e.candidate }); };
    pc.ontrack = e => {
      if (!p.el) { p.el = document.createElement('audio'); p.el.autoplay = true; p.el.style.display = 'none'; document.body.appendChild(p.el); }
      p.el.srcObject = e.streams[0]; p.el.muted = T.hold;
      p.el.play().catch(() => {});
    };
    pc.onconnectionstatechange = () => {
      if (T.peers.get(id) !== p) return;
      if (pc.connectionState === 'failed') { peerClose(id); setTimeout(talkSync, 2000); sessMsg('대화 연결이 끊겨 다시 시도합니다 (일부 네트워크에서는 연결이 안 될 수 있어요).'); }
      renderTalk();
    };
    return p;
  }
  // 아이디가 작은 쪽이 먼저 연결을 제안
  function talkSync() {
    if (!T.on || !S.sid) return;
    const me = myId(), want = new Set();
    Object.keys(S.online).forEach(id => { if (id !== me && (S.online[id] || []).some(m => m.talk)) want.add(id); });
    [...T.peers.keys()].forEach(id => { if (!want.has(id)) peerClose(id); });
    want.forEach(id => {
      if (T.peers.has(id) || !(me < id)) return;
      const p = peerMake(id);
      p.pc.createOffer().then(o => p.pc.setLocalDescription(o)).then(() => rtcSend(id, { type: 'offer', sdp: p.pc.localDescription.sdp })).catch(() => peerClose(id));
    });
    renderTalk();
  }
  async function onRtc(m) {
    if (!m || m.to !== myId() || !T.on || !T.stream) return;
    try {
      if (m.type === 'offer') {
        const p = peerMake(m.from);
        await p.pc.setRemoteDescription({ type: 'offer', sdp: m.sdp });
        await p.pc.setLocalDescription(await p.pc.createAnswer());
        rtcSend(m.from, { type: 'answer', sdp: p.pc.localDescription.sdp });
        return;
      }
      const p = T.peers.get(m.from); if (!p) return;
      if (m.type === 'answer') {
        await p.pc.setRemoteDescription({ type: 'answer', sdp: m.sdp });
        for (const c of p.cand.splice(0)) await p.pc.addIceCandidate(c).catch(() => {});
      } else if (m.type === 'cand') {
        if (p.pc.remoteDescription) await p.pc.addIceCandidate(m.cand).catch(() => {}); else p.cand.push(m.cand);
      }
    } catch (e) { log('rtc ' + errText(e)); }
  }
  function renderTalk() {
    const n = [...T.peers.values()].filter(p => p.pc.connectionState === 'connected').length;
    $('talkState').textContent = !T.on ? '' : T.hold ? '연주 중 — 대화 잠시 꺼짐' : n ? n + '명과 연결됨' : '상대가 [대화 켜기]를 누르면 연결돼요';
  }
  async function talkOn() {
    if (!window.RTCPeerConnection || !navigator.mediaDevices) throw new Error('이 브라우저는 대화를 지원하지 않습니다');
    // 대화용 마이크: 녹음용과 달리 에코 제거·잡음 제거를 켬
    T.stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true } });
    T.on = true; talkHoldSet(T.hold);
    presenceTrack(); talkSync(); listMics();
  }
  function talkOff() {
    if (!T.on && !T.stream) return;
    T.on = false;
    [...T.peers.keys()].forEach(peerClose);
    try { T.stream && T.stream.getTracks().forEach(t => t.stop()); } catch (e) {}
    T.stream = null;
    presenceTrack(); renderTalk();
  }
  function talkHoldSet(h) {
    T.hold = h;
    if (T.stream) T.stream.getAudioTracks().forEach(t => { t.enabled = !h; });
    T.peers.forEach(p => { if (p.el) p.el.muted = h; });
    renderTalk();
  }
  setInterval(function () {
    if (!T.on) return;
    const h = counting || !!R.rec || !!(S.row && S.row.state === 'recording' && isPlaying());
    if (h !== T.hold) talkHoldSet(h);
  }, 250);
  $('talkBtn').addEventListener('click', function () {
    if (T.on) { talkOff(); sessRender(); return; }
    this.disabled = true;
    talkOn().then(() => sessMsg('대화 켬 — 테이크 사이에 서로 말할 수 있어요. 연주 중에는 자동으로 꺼집니다.'))
      .catch(e => { talkOff(); sessMsg('대화를 켜지 못했습니다: ' + (e && e.name === 'NotAllowedError' ? '브라우저에서 마이크 권한을 허용하세요' : errText(e))); })
      .finally(() => { this.disabled = false; sessRender(); });
  });
  $('soloRec').addEventListener('click', soloTake);

  // ----- 버튼 -----
  $('sessCreate').addEventListener('click', () => { createRoom(); });
  $('sessJoinForm').addEventListener('submit', ev => { ev.preventDefault(); audio(); joinByCode($('sessJoinCode').value); });
  $('sessCopy').addEventListener('click', function () {
    if (!S.row) return;
    const link = inviteLink();
    (navigator.clipboard ? navigator.clipboard.writeText(link) : Promise.reject()).then(
      () => sessMsg('초대 링크를 복사했어요: ' + link),
      () => sessMsg('초대 링크: ' + link + ' (방 코드 ' + S.row.code + ')'));
  });
  $('sessStart').addEventListener('click', hostStart);
  $('sessStop').addEventListener('click', hostOrSelfStop);
  $('sessApply').addEventListener('click', function () {
    if (!S.isHost || !curVid) return;
    q(sb().from('sessions').update({ vid: curVid, title: curTitle || '', bpm: getBpm(), beats: getBeats(), start_sec: getStart(), bar: getBar() }).eq('id', S.sid).select().single())
      .then(r => { S.row = r; sessRender(); sessMsg('지금 곡·설정을 방 전체에 적용했어요.'); })
      .catch(e => sessMsg('적용 실패: ' + errText(e)));
  });
  $('sessLeave').addEventListener('click', () => { leaveRoom(); });
  $('sessDelete').addEventListener('click', function () {
    if (!S.isHost) return;
    if (S.armed !== 'room') { S.armed = 'room'; this.textContent = '한 번 더 누르면 방과 녹음 모두 삭제'; return; }
    S.armed = null; this.textContent = '방 삭제';
    const sid = S.sid, paths = S.tracks.map(t => t.path);
    (paths.length ? q(sb().storage.from('recordings').remove(paths)).catch(() => {}) : Promise.resolve())
      .then(() => q(sb().from('sessions').delete().eq('id', sid)))
      .then(() => leaveRoom()).then(() => sessMsg('방을 삭제했습니다.'))
      .catch(e => sessMsg('방 삭제 실패: ' + errText(e)));
  });
  $('micBtn').addEventListener('click', function () {
    if (R.node) { micOff(); return; }
    this.disabled = true;
    micOn().then(() => sessMsg('마이크 켬 — 헤드폰을 쓰세요 (스피커 소리가 녹음에 섞여요).'))
      .catch(e => sessMsg('마이크를 켜지 못했습니다: ' + (e && e.name === 'NotAllowedError' ? '브라우저에서 마이크 권한을 허용하세요' : errText(e))))
      .finally(() => { this.disabled = false; sessRender(); });
  });
  $('micSel').addEventListener('change', () => { if (R.node && !R.rec) { micOff(); micOn().catch(e => sessMsg(errText(e))).finally(sessRender); } });
  $('sessInst').addEventListener('change', function () {
    presenceTrack();
    if (S.sid) q(sb().from('session_members').update({ instrument: this.value.trim() }).eq('session_id', S.sid).eq('user_id', cloud.user.id)).catch(() => {});
  });
  $('retryUp').addEventListener('click', () => { uploadPending(); });
  $('mixOn').addEventListener('change', function () {
    M.on = this.checked; M.userSet = true;
    if (M.on) { audio(); loadBuffers(); } else mixHalt();
    renderTracks(false);
  });
  $('vidVol').addEventListener('input', function () {
    $('vidVolV').textContent = this.value;
    try { player && player.setVolume(+this.value); } catch (e) {}
  });
  $('vidVolV').textContent = $('vidVol').value;
  $('sessLat').value = (function () { try { return localStorage.getItem('countin-rec-latency') || '0'; } catch (e) { return '0'; } })();
  $('sessLat').addEventListener('change', function () { try { localStorage.setItem('countin-rec-latency', this.value); } catch (e) {} });

  async function sessOnAuth(user) {
    if (!user) { if (S.sid) await leaveRoom(true); talkOff(); if (R.node) micOff(); S.rooms = []; S.wantCode = roomCodeFromUrl(); sessRender(); return; }
    loadRooms();
    const code = S.wantCode || roomCodeFromUrl();
    S.wantCode = '';
    sessRender();
    if (code && !S.sid) joinByCode(code);
  }
  S.wantCode = roomCodeFromUrl();
  listMics();
  sessRender();

  (function initCloud() {
    if (!SUPABASE_URL || !SUPABASE_ANON_KEY) {
      if (ns) switchNs('');
      cloudUI('', '클라우드 저장 꺼짐 — SUPABASE_URL / SUPABASE_ANON_KEY 설정 필요 (README)');
      sessRender();
      return;
    }
    if (location.protocol === 'file:') { cloudUI('error', '파일로 열면 로그인할 수 없습니다 — 웹 서버로 여세요'); return; }
    cloudUI('', '클라우드 연결 중…');
    import(SB_SRC).then(mod => {
      cloud.sb = mod.createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true } });
      cloudUI(''); sessRender();
      cloud.sb.auth.onAuthStateChange((ev, session) => {
        const u = session ? session.user : null, id = u ? u.id : null;
        if (id === cloud.authUid) { if (u && cloud.user) cloud.user = u; return; }
        cloud.authUid = id;
        // 콜백 안에서 바로 Supabase를 부르면 멈출 수 있어 다음 틱으로 미룸
        setTimeout(() => { onAuth(u).catch(e => cloudUI('error', errText(e))); }, 0);
      });
    }).catch(() => cloudUI('error', '클라우드에 연결하지 못했습니다 — 이 기기에만 저장됩니다'));
  })();

  // 버튼에 포커스가 있을 때 스페이스를 떼면 그 버튼이 눌리는 것을 막습니다.
  document.addEventListener('keyup', function (e) {
    if (e.code === 'Space' && (e.target.tagName || '').toLowerCase() === 'button') e.preventDefault();
  });
  // 유튜브 영상을 클릭하면 키 입력이 영상 쪽으로 넘어가므로, 포커스를 페이지로 되돌립니다.
  window.addEventListener('blur', function () {
    setTimeout(function () {
      const a = document.activeElement;
      if (a && a.tagName === 'IFRAME') { a.blur(); window.focus(); }
    }, 0);
  });
})();
