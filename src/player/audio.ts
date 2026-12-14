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
  // 첫 박: 일반 박(도 1047Hz)보다 완전5도 위(솔 1568Hz)의 같은 짧은 클릭.
  // 어울리는 음이라 거슬리지 않으면서 높이로 확실히 구분되고, 날카로운 배음은 걸러 냄
  o.frequency.value = accent ? 1568 : 1047;
  const vol = parseFloat(el.vol.value);
  const v = vol * (accent ? 0.5 : 0.35);
  const len = accent ? 0.07 : 0.06;
  g.gain.setValueAtTime(0.0001, at);
  g.gain.exponentialRampToValueAtTime(Math.max(v, 0.0002), at + 0.003);
  g.gain.exponentialRampToValueAtTime(0.0001, at + len);
  if (accent) {
    const f = ctx.createBiquadFilter();
    f.type = 'lowpass';
    f.frequency.value = 3500;
    o.connect(f).connect(g);
  } else o.connect(g);
  g.connect(ctx.destination);
  o.start(at);
  o.stop(at + len + 0.02);
  return o;
}
