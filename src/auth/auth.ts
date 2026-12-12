// ---------- 로그인 (Supabase: Google 로그인) · 사용자 전환 ----------
import type { User } from '@supabase/supabase-js';
import { cloudUI, onCloudErr } from '../cloud/client';
import { cloud } from '../cloud/state';
import { $, $button } from '../lib/dom';
import { errText } from '../lib/util';
import { AKEY, bodyOf, findSong, isDirty, LKEY, loadLocalLib, store } from '../library/store';
import { cloudPushNow, fetchLib, onLibRemote } from '../library/sync';
import { renderLib } from '../library/view';
import { syncScoresSoon } from '../score/cloud';
import { reloadScoreList, scoreAll, scoreDbName, scorePutLocal, scoreVids } from '../score/db';
import { loadScoreFor, updateScoreUI } from '../score/sheet';
import { CLOUD_ENABLED, SUPABASE_ANON_KEY, SUPABASE_URL } from '../config';
import { sessOnAuth } from '../session/controls';
import { roomCodeFromUrl } from '../session/room';
import { sessRender } from '../session/view';
import { app } from '../state';
import { setStatus } from '../ui/status';

/** 사용자 전환: 이 기기에 저장된 그 사용자의 노래/악보로 바꿈 */
function switchNs(next: string): Promise<void> {
  store.ns = next;
  try {
    if (next) localStorage.setItem(AKEY, next);
    else localStorage.removeItem(AKEY);
  } catch {}
  loadLocalLib();
  cloud.baseBody = bodyOf(store.lib);
  if (app.curSongId && !findSong(app.curSongId)) app.curSongId = null;
  app.selFolder = 'all';
  app.armed = null;
  renderLib();
  return reloadScoreList().then(() => {
    if (app.curVid) loadScoreFor(app.curVid, true);
  });
}
// 로그아웃하면 이 기기에 남은 그 사용자의 사본을 지움 (공용 기기 대비, 원본은 클라우드에 있음)
function forgetUser(uid: string): void {
  try {
    localStorage.removeItem(LKEY + ':' + uid);
    localStorage.removeItem(LKEY + ':' + uid + ':dirty');
  } catch {}
  if (window.indexedDB)
    try {
      indexedDB.deleteDatabase(scoreDbName(uid));
    } catch {}
}

let askedLogin = false;
/** 로그인 안 되어 있으면 로그인 창을 띄움 (페이지를 열 때 한 번) */
function askLogin(): void {
  if (askedLogin) return;
  askedLogin = true;
  const code = roomCodeFromUrl();
  if (code) {
    $('loginDlgTitle').textContent = '합주방 초대';
    $('loginDlgText').hidden = false;
    $('loginDlgText').textContent = '초대받은 합주방(' + code + ')에 들어가려면 로그인하세요. 로그인하면 바로 방에 참여합니다.';
  }
  const d = $('loginDlg') as HTMLDialogElement;
  if (!d.open) d.showModal();
}

async function onAuth(user: User | null): Promise<void> {
  const sb = cloud.sb!;
  cloud.chans.forEach((c) => {
    try {
      sb.removeChannel(c);
    } catch {}
  });
  cloud.chans = [];
  clearTimeout(cloud.timer);
  clearInterval(cloud.poll);
  cloud.loaded = false;
  cloud.lastPushed = null;
  cloud.echo = [];
  cloud.user = null;
  cloud.scoreUnsynced.clear();
  if (!user) {
    await sessOnAuth(null);
    if (store.ns) {
      const old = store.ns;
      await switchNs('');
      forgetUser(old);
    }
    cloudUI('');
    askLogin();
    return;
  }
  if (store.ns !== user.id) {
    const old = store.ns,
      lib = store.lib;
    if (!old && (lib.songs.length || lib.folders.length || scoreVids.size)) {
      // 로그인 전에 이 기기에 저장한 노래/악보는 이 계정으로 옮김
      cloud.pendingMerge = { folders: lib.folders, songs: lib.songs };
      const guestScores = await scoreAll().catch(() => []);
      await switchNs(user.id);
      for (const v of guestScores || []) await scorePutLocal(v).catch(() => {});
      try {
        localStorage.removeItem(LKEY);
      } catch {}
      if (window.indexedDB)
        try {
          indexedDB.deleteDatabase(scoreDbName(''));
        } catch {}
      renderLib();
      updateScoreUI();
      if (app.curVid) loadScoreFor(app.curVid, true);
    } else {
      await switchNs(user.id);
      if (old) forgetUser(old);
    }
  }
  cloud.user = user;
  cloudUI('saving', '불러오는 중…');
  const uid = user.id;
  let subscribed = false;
  const ch = sb
    .channel('lib-' + uid)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'libraries', filter: 'user_id=eq.' + uid }, (p) => {
      const d = p.new as { folders?: unknown; songs?: unknown } | null;
      if (cloud.loaded && d && Array.isArray(d.folders) && Array.isArray(d.songs)) onLibRemote({ folders: d.folders, songs: d.songs }, false);
    })
    .subscribe((st) => {
      // 다시 연결되면 그 사이에 바뀐 것을 한 번 더 받아 옴
      if (st === 'SUBSCRIBED' && subscribed && cloud.loaded) fetchLib(false).catch(onCloudErr);
      if (st === 'SUBSCRIBED') subscribed = true;
    });
  cloud.chans.push(ch);
  await fetchLib(true).catch(onCloudErr);
  syncScoresSoon(true);
  cloud.poll = window.setInterval(() => {
    if (!document.hidden) syncScoresSoon(false);
  }, 60000);
  sessOnAuth(user);
}

function initButtons(): void {
  document.addEventListener('visibilitychange', function () {
    if (document.hidden || !cloud.user || !cloud.loaded) return;
    fetchLib(false).catch(() => {});
    syncScoresSoon(false);
  });

  $('loginBtn').addEventListener('click', startLogin);
  $('loginDlgBtn').addEventListener('click', startLogin);
  function startLogin(): void {
    if (!cloud.sb) return;
    cloud.sb.auth
      .signInWithOAuth({
        provider: 'google',
        options: { redirectTo: location.href.split('#')[0], queryParams: { prompt: 'select_account' } }, // 여러 계정 중 고르기
      })
      .then((r) => {
        if (r && r.error) throw r.error;
      })
      .catch((e) => setStatus('로그인 실패: ' + errText(e) + ' — Supabase Auth의 Google 설정과 Redirect URL을 확인하세요 (README)'));
  }
  let logoutArmed = false;
  $('logoutBtn').addEventListener('click', function () {
    if (!cloud.sb || !cloud.user) return;
    const b = $button('logoutBtn'),
      sb = cloud.sb;
    b.disabled = true;
    Promise.race([cloudPushNow(), new Promise((r) => setTimeout(r, 4000))]).then(() => {
      b.disabled = false;
      if (isDirty() && !logoutArmed) {
        // 아직 못 올린 변경이 있으면 한 번 더 확인
        logoutArmed = true;
        b.textContent = '저장 안 된 변경 있음 · 한 번 더';
        return;
      }
      logoutArmed = false;
      b.textContent = '로그아웃';
      sb.auth
        .signOut()
        .then((r) => {
          if (r && r.error) throw r.error;
        })
        .catch((e) => setStatus('로그아웃 실패: ' + errText(e)));
    });
  });
}

export function initAuth(): void {
  initButtons();
  if (!CLOUD_ENABLED) {
    if (store.ns) switchNs('');
    cloudUI('', '클라우드 저장 꺼짐 — .env.local 에 VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY 설정 필요 (README)');
    sessRender();
    return;
  }
  if (location.protocol === 'file:') {
    cloudUI('error', '파일로 열면 로그인할 수 없습니다 — 웹 서버로 여세요');
    return;
  }
  cloudUI('', '클라우드 연결 중…');
  // Supabase 라이브러리는 첫 화면을 그린 뒤에 불러옵니다.
  import('@supabase/supabase-js')
    .then((mod) => {
      const sb = mod.createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
        auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: 'pkce' },
      });
      cloud.sb = sb;
      cloudUI('');
      sessRender();
      sb.auth.onAuthStateChange((_ev, session) => {
        const u = session ? session.user : null,
          id = u ? u.id : null;
        if (id === cloud.authUid) {
          if (u && cloud.user) cloud.user = u;
          return;
        }
        cloud.authUid = id;
        // 콜백 안에서 바로 Supabase를 부르면 멈출 수 있어 다음 틱으로 미룸
        setTimeout(() => {
          onAuth(u).catch((e) => cloudUI('error', errText(e)));
        }, 0);
      });
    })
    .catch(() => cloudUI('error', '클라우드에 연결하지 못했습니다 — 이 기기에만 저장됩니다'));
}
