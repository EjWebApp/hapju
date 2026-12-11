-- countin — Supabase 스키마
-- 적용: `npx supabase db push` (Supabase CLI) 또는 대시보드 SQL Editor 에 붙여 넣고 [Run]. 여러 번 실행해도 안전합니다.
-- 스키마를 바꿀 때는 이 파일을 고치지 말고 새 마이그레이션 파일(YYYYMMDDHHMMSS_설명.sql)을 추가하세요.
--
-- 테이블
--   libraries        사용자별 내 노래(폴더·곡)            — 본인만
--   scores           사용자별 악보 파일(MusicXML, base64)  — 본인만
--   sessions         합주방(한 곡 = 한 방)                  — 방 멤버만
--   session_members  방 멤버                               — 방 멤버만
--   tracks           각자 녹음한 트랙 + 믹스 설정            — 방 멤버만
-- 스토리지
--   recordings 버킷  {session_id}/{user_id}/{track_id}.wav — 방 멤버만 읽기, 본인 폴더에만 올리기

create extension if not exists pgcrypto;

-- ---------- 내 노래 ----------
create table if not exists public.libraries (
  user_id    uuid primary key default auth.uid() references auth.users on delete cascade,
  folders    jsonb not null default '[]'::jsonb,
  songs      jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.libraries enable row level security;
drop policy if exists "library: own" on public.libraries;
create policy "library: own" on public.libraries for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- 악보 파일 ----------
create table if not exists public.scores (
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  vid        text not null check (vid ~ '^[A-Za-z0-9_-]{11}$'),
  name       text not null default '악보',
  kind       text not null check (kind in ('txt', 'bin')),
  gz         boolean not null default false,
  b64        text not null check (length(b64) <= 4000000),
  updated_at bigint not null default 0,
  primary key (user_id, vid)
);
alter table public.scores enable row level security;
drop policy if exists "scores: own" on public.scores;
create policy "scores: own" on public.scores for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- 합주방 ----------
create table if not exists public.sessions (
  id         uuid primary key default gen_random_uuid(),
  code       text not null unique default upper(substr(md5(gen_random_uuid()::text), 1, 6)),
  host_id    uuid not null default auth.uid() references auth.users on delete cascade,
  vid        text not null check (vid ~ '^[A-Za-z0-9_-]{11}$'),
  title      text not null default '',
  bpm        real not null default 100,
  beats      int  not null default 4,
  start_sec  real not null default 0,
  bar        int  not null default 1,
  state      text not null default 'lobby' check (state in ('lobby', 'recording')),
  take       int  not null default 0,
  start_at   timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.session_members (
  session_id uuid not null references public.sessions on delete cascade,
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  name       text not null default '',
  instrument text not null default '',
  joined_at  timestamptz not null default now(),
  primary key (session_id, user_id)
);

create table if not exists public.tracks (
  id          uuid primary key default gen_random_uuid(),
  session_id  uuid not null references public.sessions on delete cascade,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  take        int  not null default 0,
  name        text not null default '',
  instrument  text not null default '',
  path        text not null,
  duration    real not null default 0,
  sample_rate int  not null default 48000,
  song_start  double precision not null default 0, -- 녹음 첫 샘플 = 영상의 몇 초 지점인지
  gain        real not null default 1,
  muted       boolean not null default false,
  offset_ms   real not null default 0,              -- 믹서에서 손으로 맞추는 싱크
  created_at  timestamptz not null default now()
);
create index if not exists tracks_session_idx on public.tracks (session_id, created_at);
create index if not exists members_user_idx on public.session_members (user_id);

-- 멤버/호스트 확인 (정책 안에서 재귀 없이 쓰려고 security definer)
create or replace function public.is_member(sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from session_members where session_id = sid and user_id = auth.uid());
$$;
create or replace function public.is_host(sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from sessions where id = sid and host_id = auth.uid());
$$;
-- 스토리지 경로 첫 폴더(session_id)로 멤버 확인. 잘못된 경로면 false
create or replace function public.path_session(p text) returns uuid
language plpgsql immutable as $$
begin
  return ((string_to_array(p, '/'))[1])::uuid;
exception when others then
  return null;
end $$;

-- 사용자 표시 이름
create or replace function public.my_name() returns text
language sql stable security definer set search_path = public as $$
  select coalesce(u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name', split_part(u.email, '@', 1), '')
  from auth.users u where u.id = auth.uid();
$$;

-- 방을 만들면 호스트를 자동으로 멤버로
create or replace function public.sessions_add_host() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into session_members (session_id, user_id, name)
  values (new.id, new.host_id, coalesce(public.my_name(), ''))
  on conflict do nothing;
  return new;
end $$;
drop trigger if exists sessions_add_host on public.sessions;
create trigger sessions_add_host after insert on public.sessions
  for each row execute function public.sessions_add_host();

-- 코드로 방 참여
create or replace function public.join_session(p_code text) returns public.sessions
language plpgsql security definer set search_path = public as $$
declare s sessions;
begin
  if auth.uid() is null then raise exception 'login required'; end if;
  select * into s from sessions where code = upper(trim(p_code));
  if not found then raise exception 'room not found'; end if;
  insert into session_members (session_id, user_id, name)
  values (s.id, auth.uid(), coalesce(public.my_name(), ''))
  on conflict do nothing;
  return s;
end $$;

-- 서버 시계 (밀리초) — 모두 같은 순간에 시작하기 위한 기준
create or replace function public.server_now() returns double precision
language sql volatile as $$ select extract(epoch from clock_timestamp()) * 1000 $$;

-- 호스트: 테이크 시작 (지금 + lead_ms 에 모두 카운트 시작) / 정지
create or replace function public.start_take(sid uuid, lead_ms int default 4000) returns public.sessions
language plpgsql security definer set search_path = public as $$
declare s sessions;
begin
  update sessions set take = take + 1, state = 'recording',
         start_at = clock_timestamp() + make_interval(secs => greatest(1500, least(lead_ms, 15000)) / 1000.0)
   where id = sid and host_id = auth.uid() returning * into s;
  if not found then raise exception 'host only'; end if;
  return s;
end $$;
create or replace function public.stop_take(sid uuid) returns public.sessions
language plpgsql security definer set search_path = public as $$
declare s sessions;
begin
  update sessions set state = 'lobby' where id = sid and host_id = auth.uid() returning * into s;
  if not found then raise exception 'host only'; end if;
  return s;
end $$;

alter table public.sessions enable row level security;
alter table public.session_members enable row level security;
alter table public.tracks enable row level security;

drop policy if exists "sessions: read" on public.sessions;
drop policy if exists "sessions: create" on public.sessions;
drop policy if exists "sessions: host update" on public.sessions;
drop policy if exists "sessions: host delete" on public.sessions;
create policy "sessions: read" on public.sessions for select to authenticated
  using (host_id = auth.uid() or public.is_member(id));
create policy "sessions: create" on public.sessions for insert to authenticated
  with check (host_id = auth.uid());
create policy "sessions: host update" on public.sessions for update to authenticated
  using (host_id = auth.uid()) with check (host_id = auth.uid());
create policy "sessions: host delete" on public.sessions for delete to authenticated
  using (host_id = auth.uid());

drop policy if exists "members: read" on public.session_members;
drop policy if exists "members: update self" on public.session_members;
drop policy if exists "members: leave or kick" on public.session_members;
create policy "members: read" on public.session_members for select to authenticated
  using (public.is_member(session_id));
create policy "members: update self" on public.session_members for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "members: leave or kick" on public.session_members for delete to authenticated
  using (user_id = auth.uid() or public.is_host(session_id));
-- 참여는 join_session() 으로만

drop policy if exists "tracks: read" on public.tracks;
drop policy if exists "tracks: add own" on public.tracks;
drop policy if exists "tracks: mix" on public.tracks;
drop policy if exists "tracks: delete" on public.tracks;
create policy "tracks: read" on public.tracks for select to authenticated
  using (public.is_member(session_id));
create policy "tracks: add own" on public.tracks for insert to authenticated
  with check (user_id = auth.uid() and public.is_member(session_id));
-- 믹스 값(gain/muted/offset_ms)은 방 멤버 누구나 고칠 수 있음 — 열 단위 권한으로 나머지는 막음
create policy "tracks: mix" on public.tracks for update to authenticated
  using (public.is_member(session_id)) with check (public.is_member(session_id));
create policy "tracks: delete" on public.tracks for delete to authenticated
  using (user_id = auth.uid() or public.is_host(session_id));
revoke update on public.tracks from authenticated, anon;
grant update (gain, muted, offset_ms) on public.tracks to authenticated;

-- ---------- 녹음 파일 버킷 ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('recordings', 'recordings', false, 52428800, array['audio/wav'])
on conflict (id) do nothing;

drop policy if exists "recordings: members read" on storage.objects;
drop policy if exists "recordings: upload own" on storage.objects;
drop policy if exists "recordings: delete own or host" on storage.objects;
create policy "recordings: members read" on storage.objects for select to authenticated
  using (bucket_id = 'recordings' and public.is_member(public.path_session(name)));
create policy "recordings: upload own" on storage.objects for insert to authenticated
  with check (bucket_id = 'recordings'
    and (string_to_array(name, '/'))[2] = auth.uid()::text
    and public.is_member(public.path_session(name)));
create policy "recordings: delete own or host" on storage.objects for delete to authenticated
  using (bucket_id = 'recordings'
    and ((string_to_array(name, '/'))[2] = auth.uid()::text or public.is_host(public.path_session(name))));

-- ---------- 실시간 변경 알림 ----------
do $$
declare t text;
begin
  foreach t in array array['libraries', 'sessions', 'session_members', 'tracks'] loop
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
