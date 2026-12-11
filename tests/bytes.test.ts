import { describe, expect, it } from 'vitest';
import { packScore, unpackScore } from '../src/lib/bytes';

describe('packScore / unpackScore', () => {
  it('MusicXML 텍스트는 gzip 후 그대로 복원', async () => {
    const xml = '<?xml version="1.0"?><score-partwise>' + '<measure/>'.repeat(500) + '한글 제목</score-partwise>';
    const p = await packScore(xml);
    expect(p.kind).toBe('txt');
    expect(p.gz).toBe(true);
    expect(p.b64.length).toBeLessThan(xml.length);
    expect(await unpackScore(p)).toBe(xml);
  });

  it('.mxl(zip 바이너리 문자열)은 압축하지 않고 그대로 복원', async () => {
    const bin = 'PK\u0003\u0004' + String.fromCharCode(...Array.from({ length: 300 }, (_, i) => i % 256));
    const p = await packScore(bin);
    expect(p.kind).toBe('bin');
    expect(p.gz).toBe(false);
    expect(await unpackScore(p)).toBe(bin);
  });
});
