// ---------- 오디오 (클릭음 · 녹음 · 믹서가 함께 쓰는 AudioContext) ----------
import { el } from '../lib/dom';

export const au = { ctx: null as AudioContext | null };

/** AudioContext 를 (필요하면 만들고) 깨워서 돌려줍니다. 사용자 조작 안에서 불러야 소리가 납니다. */
export function audio(): AudioContext {
  if (!au.ctx) {
    const Ctor: typeof AudioContext = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
    au.ctx = new Ctor();
  }
  if (au.ctx.state === 'suspended') au.ctx.resume();
  return au.ctx;
}

/** 클릭음 한 번 예약 (at: AudioContext 시간) */
export function click(at: number, accent: boolean): OscillatorNode {
  const ctx = au.ctx!;
  const o = ctx.createOscillator(),
    g = ctx.createGain();
  o.type = 'square';
  o.frequency.value = accent ? 1568 : 1047;
  const v = parseFloat(el.vol.value) * 0.5;
  g.gain.setValueAtTime(0.0001, at);
  g.gain.exponentialRampToValueAtTime(Math.max(v, 0.0002), at + 0.003);
  g.gain.exponentialRampToValueAtTime(0.0001, at + 0.07);
  o.connect(g).connect(ctx.destination);
  o.start(at);
  o.stop(at + 0.09);
  return o;
}
