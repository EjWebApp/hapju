-- Hapju 앱 — 트랙 효과 (리버브)
-- 적용: Supabase 대시보드 → SQL Editor 에 전체를 붙여 넣고 [Run]. 여러 번 실행해도 안전합니다.
-- 기존 웹이 쓰는 테이블(tracks)은 바꾸지 않습니다. 웹에서는 효과 없이 들립니다.
--
--   track_fx  트랙마다 리버브를 켰는지. 볼륨·음소거처럼 방 멤버 모두가 같이 쓴다.

create table if not exists public.track_fx (
  track_id   uuid primary key references public.tracks on delete cascade,
  session_id uuid not null references public.sessions on delete cascade,
  reverb     boolean not null default false,
  updated_at timestamptz not null default now()
);
create index if not exists track_fx_session_idx on public.track_fx (session_id);

alter table public.track_fx enable row level security;
drop policy if exists "track fx: members read" on public.track_fx;
drop policy if exists "track fx: members insert" on public.track_fx;
drop policy if exists "track fx: members update" on public.track_fx;
create policy "track fx: members read" on public.track_fx for select to authenticated
  using (public.is_member(session_id));
-- 그 방의 트랙에만 붙일 수 있다.
create policy "track fx: members insert" on public.track_fx for insert to authenticated
  with check (public.is_member(session_id)
    and exists (select 1 from tracks t where t.id = track_id and t.session_id = track_fx.session_id));
create policy "track fx: members update" on public.track_fx for update to authenticated
  using (public.is_member(session_id))
  with check (public.is_member(session_id)
    and exists (select 1 from tracks t where t.id = track_id and t.session_id = track_fx.session_id));
revoke delete on public.track_fx from authenticated, anon;
grant select, insert, update on public.track_fx to authenticated;
