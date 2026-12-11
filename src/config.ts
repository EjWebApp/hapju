// ---------- 클라우드 저장 · 합주방 설정 (Supabase) ----------
// .env.local 의 VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY 에서 읽습니다. (.env.example 참고)
// 비워 두면 이 브라우저에만 저장하고, 합주방은 꺼집니다.
// anon key 는 공개용 키입니다 — 보안은 RLS 정책이 담당합니다.
export const SUPABASE_URL = (import.meta.env.VITE_SUPABASE_URL || '').trim();
export const SUPABASE_ANON_KEY = (import.meta.env.VITE_SUPABASE_ANON_KEY || '').trim();
export const CLOUD_ENABLED = !!(SUPABASE_URL && SUPABASE_ANON_KEY);
