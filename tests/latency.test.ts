import { describe, expect, it } from 'vitest';
import { chainShift, lateMs, oneWayMs, PACKET_MS, slackMs, tuneOpus } from '../src/rtc/latency';

describe('oneWayMs', () => {
  it('입력 + 패킷 + 편도 네트워크 + 버퍼 + 출력', () => {
    expect(oneWayMs({ capture: 10, rtt: 16, jitter: 30, output: 20 })).toBe(10 + PACKET_MS + 8 + 30 + 20);
  });
});

describe('chainShift', () => {
  it('앞사람이 없으면 늦추지 않음', () => {
    expect(chainShift(1, [{ ord: 1, shift: 0, d: 60 }])).toBe(0);
  });
  it('두 사람: 뒤 사람은 지연만큼 늦춤 → 앞사람이 박자에 맞게 들림', () => {
    const lead = { ord: 1, shift: 0, d: 60 };
    const s = chainShift(2, [lead]);
    expect(s).toBe(60);
    expect(lateMs(s, lead)).toBe(0);
  });
  it('세 사람: 가장 늦게 도착하는 앞사람에 맞춤, 나머지는 남는 만큼 붙잡아 둠', () => {
    const a = { ord: 1, shift: 0, d: 50 },
      b = { ord: 2, shift: 60, d: 40 };
    const s = chainShift(3, [a, b]);
    expect(s).toBe(100);
    expect(slackMs(s, a)).toBe(50);
    expect(slackMs(s, b)).toBe(0);
  });
  it('아직 지연을 모르는 사람은 빼고 계산', () => {
    expect(chainShift(2, [{ ord: 1, shift: 0, d: -1 }])).toBe(0);
    expect(slackMs(80, { ord: 1, shift: 0, d: -1 })).toBe(0);
  });
  it('지연의 합은 그대로: 한쪽이 0 이면 반대쪽은 두 배', () => {
    const d = 60,
      s = chainShift(2, [{ ord: 1, shift: 0, d }]);
    // 리드가 듣는 뒤 사람: 뒤 사람의 늦춘 양 + 지연
    expect(lateMs(0, { ord: 2, shift: s, d })).toBe(2 * d);
  });
});

describe('tuneOpus', () => {
  const sdp = [
    'v=0',
    'm=audio 9 UDP/TLS/RTP/SAVPF 111 0',
    'a=rtpmap:111 opus/48000/2',
    'a=fmtp:111 minptime=20;useinbandfec=1',
    'a=rtpmap:0 PCMU/8000',
    '',
  ].join('\r\n');
  it('10ms 패킷 · DTX 끔 · 기존 값 덮어쓰기', () => {
    const out = tuneOpus(sdp);
    expect(out).toContain('a=fmtp:111 minptime=10;useinbandfec=1;ptime=10;usedtx=0;stereo=0;maxaveragebitrate=128000\r\na=ptime:10\r\n');
    expect(out).toContain('a=rtpmap:0 PCMU/8000');
  });
  it('fmtp 줄이 없으면 만들어 넣음', () => {
    const out = tuneOpus(sdp.replace('a=fmtp:111 minptime=20;useinbandfec=1\r\n', ''));
    expect(out).toContain('a=rtpmap:111 opus/48000/2\r\na=fmtp:111 minptime=10;');
  });
  it('여러 번 적용해도 같음 · Opus 가 없으면 그대로', () => {
    expect(tuneOpus(tuneOpus(sdp))).toBe(tuneOpus(sdp));
    expect(tuneOpus('v=0\r\n')).toBe('v=0\r\n');
  });
});
