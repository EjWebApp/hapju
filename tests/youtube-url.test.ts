import { describe, expect, it } from 'vitest';
import { parseYouTube } from '../src/lib/youtube-url';

const ID = 'dQw4w9WgXcQ';

describe('parseYouTube', () => {
  it.each([
    ID,
    `https://www.youtube.com/watch?v=${ID}`,
    `youtube.com/watch?v=${ID}&list=abc`,
    `https://youtu.be/${ID}`,
    `https://m.youtube.com/watch?v=${ID}`,
    `https://music.youtube.com/watch?v=${ID}`,
    `https://www.youtube.com/shorts/${ID}`,
    `https://www.youtube.com/embed/${ID}`,
    `https://www.youtube-nocookie.com/embed/${ID}`,
    `https://www.youtube.com/live/${ID}`,
  ])('%s', (url) => {
    expect(parseYouTube(url)).toEqual({ id: ID, t: null });
  });

  it('시작 시간(t=)을 읽음', () => {
    expect(parseYouTube(`https://youtu.be/${ID}?t=90`)).toEqual({ id: ID, t: 90 });
    expect(parseYouTube(`https://www.youtube.com/watch?v=${ID}&t=1m5s`)).toEqual({ id: ID, t: 65 });
  });

  it.each(['', 'hello world', 'https://example.com/watch?v=' + ID, 'https://youtu.be/short'])('인식 못 함: %s', (url) => {
    expect(parseYouTube(url)).toBeNull();
  });
});
