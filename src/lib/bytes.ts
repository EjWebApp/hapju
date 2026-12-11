// 악보 파일: 바이트 → (gzip) → base64 로 scores 행 하나에 저장

/** 바이트 → 바이너리 문자열 (한 글자 = 한 바이트) */
export function binStr(u8: Uint8Array): string {
  let s = '';
  for (let i = 0; i < u8.length; i += 0x8000) s += String.fromCharCode.apply(null, u8.subarray(i, i + 0x8000) as unknown as number[]);
  return s;
}
export function b64ToBytes(b: string): Uint8Array {
  const s = atob(b),
    u8 = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) u8[i] = s.charCodeAt(i);
  return u8;
}
/** 바이너리 문자열이 .mxl(zip, 이미 압축됨)인지 */
export const isZip = (data: string): boolean => data.charCodeAt(0) === 0x50 && data.charCodeAt(1) === 0x4b;

const pipeBytes = (u8: Uint8Array, stream: ReadableWritablePair<Uint8Array, BufferSource>): Promise<Uint8Array> =>
  new Response(new Blob([u8 as BlobPart]).stream().pipeThrough(stream as ReadableWritablePair<Uint8Array, Uint8Array>))
    .arrayBuffer()
    .then((b) => new Uint8Array(b));

export interface PackedScore {
  kind: 'txt' | 'bin';
  gz: boolean;
  b64: string;
}

export async function packScore(data: string): Promise<PackedScore> {
  const bin = isZip(data);
  let u8: Uint8Array;
  if (bin) {
    u8 = new Uint8Array(data.length);
    for (let i = 0; i < data.length; i++) u8[i] = data.charCodeAt(i);
  } else u8 = new TextEncoder().encode(data);
  const gz = !bin && typeof CompressionStream === 'function';
  if (gz) u8 = await pipeBytes(u8, new CompressionStream('gzip'));
  return { kind: bin ? 'bin' : 'txt', gz, b64: btoa(binStr(u8)) };
}

export async function unpackScore(d: PackedScore): Promise<string> {
  let u8 = b64ToBytes(d.b64);
  if (d.gz) u8 = await pipeBytes(u8, new DecompressionStream('gzip'));
  return d.kind === 'bin' ? binStr(u8) : new TextDecoder().decode(u8);
}
