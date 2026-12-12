-- 메트로놈 방: 유튜브 영상 없이 메트로놈만으로 합주 → vid 가 비어 있을 수 있음
alter table public.sessions alter column vid drop not null;
