// ---------- 내 노래 ----------
export interface Folder {
  id: string;
  name: string;
}
/** 구간 (초) */
export interface Section {
  s: number;
  e: number;
}
export interface SongSettings {
  bpm: number;
  beats: number;
  start: number;
  /** 구간반복 끝 위치(초). 0 또는 없음 = 끝까지 */
  end?: number;
  /** 저장해 둔 구간들 */
  sections?: Section[];
  offset: number;
  score: string;
  bar: number;
}
export interface Song extends SongSettings {
  id: string;
  vid: string;
  title: string;
  folderId: string | null;
  addedAt?: number;
}
export interface LastPlayed extends SongSettings {
  vid: string;
  songId: string | null;
  title: string;
}
export interface Library {
  folders: Folder[];
  songs: Song[];
  last: LastPlayed | null;
}
export type LibraryBody = Pick<Library, 'folders' | 'songs'>;

// ---------- 악보 파일 ----------
export interface ScoreEntry {
  vid: string;
  name: string;
  /** MusicXML 텍스트, 또는 .mxl(압축)의 바이너리 문자열 */
  data: string;
  updatedAt?: number;
}

// ---------- 합주방 (supabase/migrations 의 테이블과 같은 모양) ----------
export interface SessionRow {
  id: string;
  code: string;
  host_id: string;
  /** 유튜브 영상 ID. 메트로놈 방이면 null */
  vid: string | null;
  title: string;
  bpm: number;
  beats: number;
  start_sec: number;
  bar: number;
  state: 'lobby' | 'recording';
  take: number;
  start_at: string | null;
  created_at: string;
}
export interface MemberRow {
  user_id: string;
  name: string;
  instrument: string;
  joined_at: string;
}
export interface TrackRow {
  id: string;
  session_id: string;
  user_id: string;
  take: number;
  name: string;
  instrument: string;
  path: string;
  duration: number;
  sample_rate: number;
  /** 녹음 첫 샘플이 곡(영상 또는 메트로놈)의 몇 초 지점인지 */
  song_start: number;
  gain: number;
  muted: boolean;
  /** 믹서에서 손으로 맞추는 싱크 */
  offset_ms: number;
  created_at: string;
}
export type NewTrack = Pick<TrackRow, 'id' | 'session_id' | 'take' | 'name' | 'instrument' | 'duration' | 'sample_rate' | 'song_start' | 'path'>;
