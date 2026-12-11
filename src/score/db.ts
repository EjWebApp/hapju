// IndexedDB: 악보 파일은 커서 localStorage 대신 여기에 영상 ID별로 저장 (이 기기 전용)
import { emit } from '../lib/bus';
import { store } from '../library/store';
import type { ScoreEntry } from '../types';

/** 이 기기에 악보 파일이 있는 영상 ID */
export const scoreVids = new Set<string>();

export const scoreDbName = (u: string): string => 'countin-scores' + (u ? ':' + u : '');

function idb(): Promise<IDBDatabase> {
  return new Promise((res, rej) => {
    const r = indexedDB.open(scoreDbName(store.ns), 1);
    r.onupgradeneeded = () => r.result.createObjectStore('scores', { keyPath: 'vid' });
    r.onsuccess = () => res(r.result);
    r.onerror = () => rej(r.error);
  });
}
function idbDo<T>(mode: IDBTransactionMode, fn: (st: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  return idb().then(
    (db) =>
      new Promise<T>((res, rej) => {
        const tx = db.transaction('scores', mode),
          req = fn(tx.objectStore('scores'));
        tx.oncomplete = () => {
          db.close();
          res(req.result);
        };
        tx.onerror = tx.onabort = () => {
          db.close();
          rej(tx.error);
        };
      }),
  );
}

export const scoreGet = (vid: string): Promise<ScoreEntry | undefined> => idbDo('readonly', (st) => st.get(vid));
export const scorePutLocal = (v: ScoreEntry): Promise<void> =>
  idbDo('readwrite', (st) => st.put(v)).then(() => {
    scoreVids.add(v.vid);
  });
export const scoreDelLocal = (vid: string): Promise<void> =>
  idbDo('readwrite', (st) => st.delete(vid)).then(() => {
    scoreVids.delete(vid);
  });
export const scoreAll = (): Promise<ScoreEntry[]> => (window.indexedDB ? idbDo<ScoreEntry[]>('readonly', (st) => st.getAll()) : Promise.resolve([]));

export function reloadScoreList(): Promise<void> {
  scoreVids.clear();
  return scoreAll()
    .then((list) => {
      (list || []).forEach((v) => scoreVids.add(v.vid));
      emit('scores:changed', []);
    })
    .catch(() => {});
}
