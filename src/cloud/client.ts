import type { User } from '@supabase/supabase-js';
import { $ } from '../lib/dom';
import { errText, isPermErr } from '../lib/util';
import { cloud } from './state';

/** Supabase 응답에서 data 만 꺼내고, error 가 있으면 던집니다. */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export const q = <T = any>(p: PromiseLike<{ data: unknown; error: unknown } | null | undefined>): Promise<T> =>
  Promise.resolve(p).then((r) => {
    if (r && r.error) throw r.error;
    return (r ? r.data : null) as T;
  });

export const userName = (u: User | null): string =>
  (u && u.user_metadata && (u.user_metadata.full_name || u.user_metadata.name)) || (u && u.email) || '로그인됨';

type CloudState = '' | 'ok' | 'saving' | 'error';
const STATE_TEXT: Record<string, string> = { ok: '클라우드에 저장됨', saving: '저장 중…', error: '저장 실패' };

/** 계정 / 동기화 상태 표시 */
export function cloudUI(state: CloudState, msg?: string): void {
  $('acct').hidden = false;
  $('acctDot').dataset.s = state || '';
  const t = $('acctText');
  t.textContent = '';
  t.title = '';
  if (cloud.user) {
    const b = document.createElement('b');
    b.textContent = userName(cloud.user);
    t.append(b, ' · ' + (msg || STATE_TEXT[state] || '동기화 중…'));
    t.title = cloud.user.email || '';
  } else t.textContent = msg || '로그인하면 내 노래를 클라우드에 저장하고 합주방을 쓸 수 있어요';
  $('loginBtn').hidden = !!cloud.user || !cloud.sb;
  $('logoutBtn').hidden = !cloud.user;
}

export function onCloudErr(e: unknown): void {
  cloudUI('error', isPermErr(e) ? '권한 없음 — supabase/migrations 의 SQL 을 실행했는지 확인하세요' : '동기화 오류: ' + errText(e));
}
