import { parseTime } from './util';

/** 유튜브 링크(또는 영상 ID)에서 영상 ID와 시작 시간(t=)을 꺼냅니다. */
export function parseYouTube(raw: string): { id: string; t: number | null } | null {
  const input = raw.trim();
  if (/^[\w-]{11}$/.test(input)) return { id: input, t: null };
  let u: URL;
  try {
    u = new URL(/^https?:\/\//i.test(input) ? input : 'https://' + input);
  } catch {
    return null;
  }
  const host = u.hostname.replace(/^(www\.|m\.|music\.)/, '');
  let id: string | null = null;
  if (host === 'youtu.be') id = u.pathname.slice(1).split('/')[0];
  else if (host === 'youtube.com' || host === 'youtube-nocookie.com') {
    if (u.pathname === '/watch') id = u.searchParams.get('v');
    else {
      const m = u.pathname.match(/^\/(?:embed|shorts|live|v)\/([\w-]{11})/);
      if (m) id = m[1];
    }
  }
  if (!id || !/^[\w-]{11}$/.test(id)) return null;
  const t = u.searchParams.get('t') || u.searchParams.get('start');
  return { id, t: t ? parseTime(t) : null };
}
