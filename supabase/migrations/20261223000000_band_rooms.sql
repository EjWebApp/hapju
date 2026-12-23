-- Hapju 앱 — 밴드 합주방
-- 적용: Supabase 대시보드 → SQL Editor 에 전체를 붙여 넣고 [Run]. 여러 번 실행해도 안전합니다.
-- 20261217000000_bands.sql 을 먼저 적용해야 합니다.
-- 기존 웹이 쓰는 테이블(sessions, session_members, tracks)은 바꾸지 않습니다.
--
--   band_rooms  밴드의 합주방. 웹의 합주방(sessions) 한 줄에 밴드와 리더의 설정을 붙인다.
--               녹음은 웹과 같은 tracks · recordings 저장소에 쌓인다.
--   리더(밴드를 만든 사람)만 방을 만들고 고치고 지운다. 밴드 멤버는 누구나 들어가 녹음한다.

create table if not exists public.band_rooms (
  session_id uuid primary key references public.sessions on delete cascade,
  band_id    uuid not null references public.bands on delete cascade,
  settings   jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
create index if not exists band_rooms_band_idx on public.band_rooms (band_id, updated_at desc);

alter table public.band_rooms enable row level security;
drop policy if exists "band rooms: members read" on public.band_rooms;
create policy "band rooms: members read" on public.band_rooms for select to authenticated
  using (public.is_band_member(band_id));
-- 쓰기는 아래 함수로만 한다.
revoke insert, update, delete on public.band_rooms from authenticated, anon;
grant select on public.band_rooms to authenticated;

-- ---------- 방 목록 (아직 들어가 보지 않은 방도 보이게) ----------
create or replace function public.list_band_rooms(p_band uuid)
returns table (
  id uuid, code text, host_id uuid, vid text, title text, bpm real, beats int,
  start_sec real, created_at timestamptz, settings jsonb, updated_at timestamptz,
  track_count int
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_band_member(p_band) then raise exception 'not a band member'; end if;
  return query
    select s.id, s.code, s.host_id, s.vid, s.title, s.bpm, s.beats, s.start_sec, s.created_at,
           r.settings, r.updated_at,
           (select count(*)::int from tracks t where t.session_id = s.id)
    from band_rooms r join sessions s on s.id = r.session_id
    where r.band_id = p_band
    order by r.updated_at desc;
end $$;

-- ---------- 방 만들기 (리더만) ----------
create or replace function public.create_band_room(
  p_band uuid, p_settings jsonb, p_vid text, p_title text, p_bpm real, p_beats int, p_start real
) returns public.sessions
language plpgsql security definer set search_path = public as $$
declare s sessions;
begin
  if auth.uid() is null then raise exception 'login required'; end if;
  if not public.is_band_owner(p_band) then raise exception 'leader only'; end if;
  for i in 1..3 loop
    begin
      -- host_id 는 기본값 auth.uid(). 트리거가 리더를 방 멤버로 넣는다.
      insert into sessions (vid, title, bpm, beats, start_sec)
      values (nullif(p_vid, ''), coalesce(p_title, ''), p_bpm, p_beats, coalesce(p_start, 0))
      returning * into s;
      exit;
    exception when unique_violation then
      -- 방 코드가 우연히 겹쳤으면 다시 만든다.
      if i = 3 then raise; end if;
    end;
  end loop;
  insert into band_rooms (session_id, band_id, settings) values (s.id, p_band, coalesce(p_settings, '{}'::jsonb));
  return s;
end $$;

-- ---------- 방 설정 고치기 (리더만) ----------
-- 웹에서 같은 방을 열어도 같게 보이도록 sessions 의 곡 정보도 함께 바꾼다.
create or replace function public.update_band_room(
  p_session uuid, p_settings jsonb, p_vid text, p_title text, p_bpm real, p_beats int, p_start real
) returns void
language plpgsql security definer set search_path = public as $$
declare b uuid;
begin
  select band_id into b from band_rooms where session_id = p_session;
  if not found then raise exception 'room not found'; end if;
  if not public.is_band_owner(b) then raise exception 'leader only'; end if;
  update sessions set vid = nullif(p_vid, ''), title = coalesce(p_title, ''), bpm = p_bpm,
                      beats = p_beats, start_sec = coalesce(p_start, 0)
  where id = p_session;
  update band_rooms set settings = coalesce(p_settings, '{}'::jsonb), updated_at = now()
  where session_id = p_session;
end $$;

-- ---------- 방에 들어가기 (밴드 멤버면 누구나) ----------
-- 방 멤버(session_members)가 되어야 기존 규칙대로 트랙을 읽고 올릴 수 있다.
create or replace function public.enter_band_room(p_session uuid) returns public.sessions
language plpgsql security definer set search_path = public as $$
declare
  b uuid;
  s sessions;
begin
  if auth.uid() is null then raise exception 'login required'; end if;
  select band_id into b from band_rooms where session_id = p_session;
  if not found then raise exception 'room not found'; end if;
  if not public.is_band_member(b) then raise exception 'not a band member'; end if;
  insert into session_members (session_id, user_id, name)
  values (p_session, auth.uid(), coalesce(public.my_name(), ''))
  on conflict do nothing;
  select * into s from sessions where id = p_session;
  return s;
end $$;

-- 방 지우기: 리더(= 방을 만든 사람)가 sessions 를 지우면 band_rooms 와 트랙도 함께 지워진다.

revoke execute on function public.list_band_rooms(uuid) from public, anon;
revoke execute on function public.create_band_room(uuid, jsonb, text, text, real, int, real) from public, anon;
revoke execute on function public.update_band_room(uuid, jsonb, text, text, real, int, real) from public, anon;
revoke execute on function public.enter_band_room(uuid) from public, anon;
grant execute on function public.list_band_rooms(uuid) to authenticated;
grant execute on function public.create_band_room(uuid, jsonb, text, text, real, int, real) to authenticated;
grant execute on function public.update_band_room(uuid, jsonb, text, text, real, int, real) to authenticated;
grant execute on function public.enter_band_room(uuid) to authenticated;
