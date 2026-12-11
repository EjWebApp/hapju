// ---------- 내 노래 저장: 이 기기(localStorage) + 클라우드(Supabase libraries 테이블) ----------
import { cloudUI, onCloudErr, q } from '../cloud/client';
import { cloud } from '../cloud/state';
import { emit } from '../lib/bus';
import { app } from '../state';
import type { LibraryBody } from '../types';
import { setStatus } from '../ui/status';
import { bodyOf, dirtyKey, findSong, isDirty, libKey, mergeLib, store } from './store';

/** 바뀐 내 노래를 저장합니다. */
export function persist(): boolean {
  let ok = true;
  try {
    localStorage.setItem(libKey(), JSON.stringify(store.lib));
    if (store.ns && bodyOf(store.lib) !== (cloud.loaded ? cloud.lastPushed : cloud.baseBody)) localStorage.setItem(dirtyKey(), '1');
  } catch {
    ok = false;
  }
  cloudPush();
  if (!ok && !cloud.user) setStatus('저장 실패: 브라우저 저장소를 쓸 수 없습니다.');
  return ok || !!cloud.user;
}

/** 노래 목록 올리기 (변경 후 잠깐 모았다가 한 번에) */
export function cloudPush(): void {
  if (!cloud.user || !cloud.loaded) return;
  clearTimeout(cloud.timer);
  cloud.timer = window.setTimeout(cloudPushNow, 700);
}
export function cloudPushNow(): Promise<void> {
  clearTimeout(cloud.timer);
  if (!cloud.user || !cloud.loaded) return Promise.resolve();
  const body = bodyOf(store.lib);
  if (body === cloud.lastPushed) return Promise.resolve();
  cloud.lastPushed = body;
  cloud.echo.push(body);
  if (cloud.echo.length > 8) cloud.echo.shift();
  const uid = cloud.user.id,
    dk = dirtyKey(),
    d = JSON.parse(body) as LibraryBody;
  try {
    localStorage.setItem(dk, '1');
  } catch {}
  cloudUI('saving');
  return q(cloud.sb!.from('libraries').upsert({ user_id: uid, folders: d.folders, songs: d.songs, updated_at: new Date().toISOString() }))
    .then(() => {
      if (!cloud.user || cloud.user.id !== uid || cloud.lastPushed !== body) return;
      try {
        localStorage.removeItem(dk);
      } catch {}
      cloudUI('ok');
    })
    .catch((e) => {
      if (cloud.lastPushed === body) cloud.lastPushed = null;
      onCloudErr(e);
    });
}

function afterLibChange(): void {
  const lib = store.lib;
  if (app.curSongId && !findSong(app.curSongId)) app.curSongId = null;
  if (app.selFolder !== 'all' && app.selFolder !== 'none' && !lib.folders.some((f) => f.id === app.selFolder)) app.selFolder = 'all';
  app.armed = null;
  persist();
  emit('lib:render');
}

/** 클라우드의 노래 목록 반영 (처음 불러올 때 / 다른 기기에서 바뀌었을 때) */
export function onLibRemote(remote: LibraryBody | null, initial: boolean): void {
  const lib = store.lib;
  const rBody = remote ? bodyOf(remote) : null;
  if (initial) {
    cloud.loaded = true;
    // 이 기기에 아직 못 올린 변경이 있으면 이 기기 것을, 아니면 클라우드 것을 사용
    if (remote && !isDirty()) {
      lib.folders = remote.folders;
      lib.songs = remote.songs;
    }
    if (cloud.pendingMerge) {
      mergeLib(cloud.pendingMerge);
      cloud.pendingMerge = null;
    }
    cloud.lastPushed = rBody;
    afterLibChange();
    if (bodyOf(lib) === rBody) cloudUI('ok');
    return;
  }
  if (!remote || rBody === cloud.lastPushed || cloud.echo.includes(rBody!)) return;
  if (isDirty()) {
    cloudPush(); // 이 기기 변경을 먼저 올림
    return;
  }
  cloud.lastPushed = rBody;
  lib.folders = remote.folders;
  lib.songs = remote.songs;
  afterLibChange();
  cloudUI('ok');
}

export function fetchLib(initial: boolean): Promise<void> {
  if (!cloud.user) return Promise.resolve();
  const uid = cloud.user.id;
  return q(cloud.sb!.from('libraries').select('folders,songs').eq('user_id', uid).maybeSingle()).then((d) => {
    if (!cloud.user || cloud.user.id !== uid) return;
    onLibRemote(d && Array.isArray(d.folders) && Array.isArray(d.songs) ? { folders: d.folders, songs: d.songs } : null, initial);
  });
}
