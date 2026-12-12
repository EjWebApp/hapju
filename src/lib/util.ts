export const clamp = (v: number, lo: number, hi: number): number => Math.min(hi, Math.max(lo, v));

/** '90' · '1:30' · '1m30s' → 초 */
export function parseTime(input: unknown): number {
  const str = String(input || '').trim();
  if (!str) return 0;
  if (str.includes(':')) {
    return str.split(':').reduce((acc, p) => acc * 60 + (parseFloat(p) || 0), 0);
  }
  const m = str.match(/^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+(?:\.\d+)?)s?)?$/i);
  if (m && (m[1] || m[2] || m[3])) return (+m[1] || 0) * 3600 + (+m[2] || 0) * 60 + (+m[3] || 0);
  return parseFloat(str) || 0;
}

/** 초 → '분:초' */
export const fmtTime = (sec: number): string => {
  const s = Math.round(sec);
  return Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0');
};

/** pos(초)가 속한 마디의 첫 박 시간(초). iv = 박 간격(초), n = 한 마디 박 수 */
export const barStart = (pos: number, iv: number, n: number): number => Math.max(0, Math.floor(pos / (iv * n) + 1e-6)) * iv * n;

export const uid = (): string => Date.now().toString(36) + Math.random().toString(36).slice(2, 7);

/** 유튜브 영상 ID (11자) */
export const isVid = (v: unknown): v is string => typeof v === 'string' && /^[\w-]{11}$/.test(v);

/** 키를 정렬한 JSON — DB(jsonb)는 키 순서를 바꿔 돌려주므로 비교할 때 사용 */
export const canon = (v: unknown): string =>
  Array.isArray(v)
    ? '[' + v.map(canon).join(',') + ']'
    : v && typeof v === 'object'
      ? '{' +
        Object.keys(v)
          .sort()
          .filter((k) => (v as Record<string, unknown>)[k] !== undefined)
          .map((k) => JSON.stringify(k) + ':' + canon((v as Record<string, unknown>)[k]))
          .join(',') +
        '}'
      : JSON.stringify(v === undefined ? null : v);

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export const errText = (e: any): string => (e && (e.message || e.code)) || String(e);
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export const isPermErr = (e: any): boolean => !!e && (e.code === '42501' || /row-level security|permission denied/i.test(e.message || ''));
