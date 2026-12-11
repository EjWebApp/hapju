// ---------- 라이브러리 (폴더 / 저장한 노래 / 마지막 재생) — 이 기기 저장소 ----------
// 사용자별로 따로 저장: 로그인 전(게스트)은 LKEY, 로그인하면 LKEY:<uid> (+ Supabase libraries 테이블)
import { cloud } from '../cloud/state';
import { canon, isVid } from '../lib/util';
import type { Library, LibraryBody, Song } from '../types';

export const LKEY = 'countin-library-v1';
export const AKEY = 'countin-active-user';

export const store = {
  lib: { folders: [], songs: [], last: null } as Library,
  /** 지금 쓰는 사용자 구역 ('' = 게스트) */
  ns: '',
};

export const libKey = (): string => (store.ns ? LKEY + ':' + store.ns : LKEY);
/** 클라우드에 아직 못 올린 변경이 있음 */
export const dirtyKey = (): string => libKey() + ':dirty';
export function isDirty(): boolean {
  try {
    return !!localStorage.getItem(dirtyKey());
  } catch {
    return false;
  }
}

export function loadLocalLib(): void {
  store.lib = { folders: [], songs: [], last: null };
  try {
    const raw = JSON.parse(localStorage.getItem(libKey()) || 'null');
    if (raw && Array.isArray(raw.folders) && Array.isArray(raw.songs)) store.lib = { folders: raw.folders, songs: raw.songs, last: raw.last || null };
  } catch {}
}

export const bodyOf = (l: LibraryBody): string => canon({ folders: l.folders, songs: l.songs });

/** 다른 라이브러리(백업 파일 / 로그인 전 데이터)를 id 기준으로 합치기 */
export function mergeLib(d: Partial<LibraryBody>): void {
  const lib = store.lib;
  const fids = new Set(lib.folders.map((f) => f.id)),
    sids = new Set(lib.songs.map((s) => s.id));
  (d.folders || []).forEach((f) => {
    if (f && f.id && f.name && !fids.has(f.id)) lib.folders.push({ id: String(f.id), name: String(f.name) });
  });
  (d.songs || []).forEach((s) => {
    if (s && s.id && isVid(s.vid) && !sids.has(s.id)) lib.songs.push(s);
  });
}

export const findSong = (id: string | null): Song | undefined => (id ? store.lib.songs.find((s) => s.id === id) : undefined);

export function initStore(): void {
  try {
    store.ns = localStorage.getItem(AKEY) || '';
  } catch {}
  loadLocalLib();
  cloud.baseBody = bodyOf(store.lib);
}
