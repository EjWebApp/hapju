-- Hapju 앱 — 밴드 · 접속 상태 · 연습 기록
-- 적용: Supabase 대시보드 → SQL Editor 에 전체를 붙여 넣고 [Run]. 여러 번 실행해도 안전합니다.
-- 기존 웹이 쓰는 테이블(libraries, scores, sessions, session_members, tracks)은 바꾸지 않습니다.
--
--   bands          밴드 (초대 코드 포함)     — 밴드 멤버만 읽기
--   band_members   밴드 멤버                 — 밴드 멤버만 읽기, 이름·파트는 본인만 수정
--   practice_days  날짜별 개인 연습 시간(초)  — 본인만
--   실시간 채널 band:<밴드 id>                — 밴드 멤버만 (접속 상태 · 초대 · 합주 조종)

-- ---------- 테이블 ----------
create table if not exists public.bands (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (char_length(name) between 1 and 30),
  code       text not null unique default upper(substr(md5(gen_random_uuid()::text), 1, 8)),
  owner_id   uuid not null references auth.users on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.band_members (
  band_id   uuid not null references public.bands on delete cascade,
  user_id   uuid not null references auth.users on delete cascade,
  name      text not null default '' check (char_length(name) <= 60),
  part      text not null default '' check (char_length(part) <= 20),
  joined_at timestamptz not null default now(),
  primary key (band_id, user_id)
);
create index if not exists band_members_user_idx on public.band_members (user_id);

create table if not exists public.practice_days (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  day     date not null,
  seconds int  not null default 0 check (seconds >= 0),
  primary key (user_id, day)
);

-- ---------- 권한 확인 (정책 안에서 재귀 없이 쓰려고 security definer) ----------
create or replace function public.is_band_member(bid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from band_members where band_id = bid and user_id = auth.uid());
$$;
create or replace function public.is_band_owner(bid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from bands where id = bid and owner_id = auth.uid());
$$;
-- 채널 이름 'band:<uuid>' 에서 밴드 id. 형식이 다르면 null
create or replace function public.band_of_topic(t text) returns uuid
language plpgsql immutable set search_path = public as $$
begin
  if t is null or t not like 'band:%' then return null; end if;
  return substr(t, 6)::uuid;
exception when others then
  return null;
end $$;

-- ---------- 밴드 만들기 · 들어가기 ----------
create or replace function public.create_band(p_name text, p_part text default '') returns public.bands
language plpgsql security definer set search_path = public as $$
declare
  b bands;
  u auth.users;
begin
  select * into u from auth.users where id = auth.uid();
  if not found then raise exception 'login required'; end if;
  insert into bands (name, owner_id) values (trim(p_name), u.id) returning * into b;
  insert into band_members (band_id, user_id, name, part)
  values (b.id, u.id, left(coalesce(u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name', split_part(u.email, '@', 1), ''), 60), trim(p_part));
  return b;
end $$;

create or replace function public.join_band(p_code text, p_part text default '') returns public.bands
language plpgsql security definer set search_path = public as $$
declare
  b bands;
  u auth.users;
begin
  select * into u from auth.users where id = auth.uid();
  if not found then raise exception 'login required'; end if;
  select * into b from bands where code = upper(trim(p_code));
  if not found then raise exception 'band not found'; end if;
  insert into band_members (band_id, user_id, name, part)
  values (b.id, u.id, left(coalesce(u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name', split_part(u.email, '@', 1), ''), 60), trim(p_part))
  on conflict do nothing;
  return b;
end $$;

-- ---------- 연습 시간 더하기 ----------
create or replace function public.add_practice(p_day date, p_seconds int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'login required'; end if;
  insert into practice_days (user_id, day, seconds)
  values (auth.uid(), p_day, greatest(0, least(p_seconds, 86400)))
  on conflict (user_id, day) do update set seconds = least(86400, practice_days.seconds + excluded.seconds);
end $$;

-- 로그인한 사람만 부를 수 있게
revoke execute on function public.create_band(text, text) from public, anon;
revoke execute on function public.join_band(text, text) from public, anon;
revoke execute on function public.add_practice(date, int) from public, anon;
grant execute on function public.create_band(text, text) to authenticated;
grant execute on function public.join_band(text, text) to authenticated;
grant execute on function public.add_practice(date, int) to authenticated;

-- ---------- 보안 규칙 (RLS) ----------
alter table public.bands enable row level security;
alter table public.band_members enable row level security;
alter table public.practice_days enable row level security;

-- 만들기·들어가기는 위 함수로만 한다 (insert 정책 없음)
drop policy if exists "bands: members read" on public.bands;
drop policy if exists "bands: owner update" on public.bands;
drop policy if exists "bands: owner delete" on public.bands;
create policy "bands: members read" on public.bands for select to authenticated
  using (public.is_band_member(id));
create policy "bands: owner update" on public.bands for update to authenticated
  using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "bands: owner delete" on public.bands for delete to authenticated
  using (owner_id = auth.uid());
revoke insert, update on public.bands from authenticated, anon;
grant select, delete on public.bands to authenticated;
grant update (name) on public.bands to authenticated;

drop policy if exists "band members: read" on public.band_members;
drop policy if exists "band members: update self" on public.band_members;
drop policy if exists "band members: leave or kick" on public.band_members;
create policy "band members: read" on public.band_members for select to authenticated
  using (public.is_band_member(band_id));
create policy "band members: update self" on public.band_members for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "band members: leave or kick" on public.band_members for delete to authenticated
  using (user_id = auth.uid() or public.is_band_owner(band_id));
revoke insert, update on public.band_members from authenticated, anon;
grant select, delete on public.band_members to authenticated;
grant update (name, part) on public.band_members to authenticated;

drop policy if exists "practice: own read" on public.practice_days;
create policy "practice: own read" on public.practice_days for select to authenticated
  using (user_id = auth.uid());
revoke insert, update, delete on public.practice_days from authenticated, anon;
grant select on public.practice_days to authenticated;

-- ---------- 실시간 채널: 밴드 멤버만 ----------
drop policy if exists "band channel: receive" on realtime.messages;
drop policy if exists "band channel: send" on realtime.messages;
create policy "band channel: receive" on realtime.messages for select to authenticated
  using (extension in ('broadcast', 'presence') and public.is_band_member(public.band_of_topic(realtime.topic())));
create policy "band channel: send" on realtime.messages for insert to authenticated
  with check (extension in ('broadcast', 'presence') and public.is_band_member(public.band_of_topic(realtime.topic())));
