// 클라우드(Supabase) 상태
import type { RealtimeChannel, SupabaseClient, User } from '@supabase/supabase-js';
import type { LibraryBody } from '../types';

export const cloud = {
  sb: null as SupabaseClient | null,
  user: null as User | null,
  /** 마지막으로 처리한 로그인 사용자 (undefined = 아직 모름) */
  authUid: undefined as string | null | undefined,
  /** 클라우드의 내 노래를 한 번 받아 왔는지 */
  loaded: false,
  lastPushed: null as string | null,
  /** 내가 올린 내용이 실시간 알림으로 되돌아온 것을 걸러내기 위한 기록 */
  echo: [] as string[],
  baseBody: '',
  timer: 0,
  poll: 0,
  /** 로그인 전에 저장해 둔 노래 (첫 로그인 때 계정으로 옮김) */
  pendingMerge: null as LibraryBody | null,
  chans: [] as RealtimeChannel[],
  scoreUp: new Set<string>(),
  scoreUnsynced: new Set<string>(),
};

/** 로그인된 뒤에만 부르는 곳에서 쓰는 클라이언트 */
export const sb = (): SupabaseClient => cloud.sb as SupabaseClient;
