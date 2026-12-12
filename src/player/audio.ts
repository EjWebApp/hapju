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
  // 첫 박은 한 옥타브 이상 높고, 더 크고, 더 길게 울려 확실히 구분되게
  o.frequency.value = accent ? 2093 : 1047;
  const vol = parseFloat(el.vol.value);
  const v = vol * (accent ? 0.8 : 0.35);
  const len = accent ? 0.12 : 0.06;
  g.gain.setValueAtTime(0.0001, at);
  g.gain.exponentialRampToValueAtTime(Math.max(v, 0.0002), at + 0.003);
  g.gain.exponentialRampToValueAtTime(0.0001, at + len);
  o.connect(g).connect(ctx.destination);
  o.start(at);
  o.stop(at + len + 0.02);
  if (accent) {
    // 낮은 바디음을 겹쳐 '쿵' 하는 무게감 추가 (o 를 멈추면 같이 멈추도록 onended 로 묶음)
    const b = ctx.createOscillator(),
      bg = ctx.createGain();
    b.type = 'triangle';
    b.frequency.value = 880;
    bg.gain.setValueAtTime(0.0001, at);
    bg.gain.exponentialRampToValueAtTime(Math.max(vol * 0.6, 0.0002), at + 0.003);
    bg.gain.exponentialRampToValueAtTime(0.0001, at + len);
    b.connect(bg).connect(ctx.destination);
    b.start(at);
    b.stop(at + len + 0.02);
    o.addEventListener('ended', () => {
      try {
        b.stop();
      } catch {}
    });
  }
  return o;
}
