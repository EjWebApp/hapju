// ----- 마이크 -----
import { emit } from '../lib/bus';
import { $, $select } from '../lib/dom';
import { clamp } from '../lib/util';
import { audio } from '../player/audio';
import { onRecMsg, recAbort, recStop } from './recorder';
import workletUrl from './recorder.worklet.js?url&no-inline';
import { R, sessMsg, setMyStatus } from './state';

export async function listMics(): Promise<void> {
  if (!navigator.mediaDevices || !navigator.mediaDevices.enumerateDevices) return;
  const sel = $select('micSel'),
    keep = sel.value;
  const devs = (await navigator.mediaDevices.enumerateDevices().catch(() => [] as MediaDeviceInfo[])).filter((d) => d.kind === 'audioinput');
  sel.textContent = '';
  const o0 = document.createElement('option');
  o0.value = '';
  o0.textContent = '기본 마이크';
  sel.appendChild(o0);
  devs.forEach((d, i) => {
    if (!d.deviceId || d.deviceId === 'default') return;
    const o = document.createElement('option');
    o.value = d.deviceId;
    o.textContent = d.label || '마이크 ' + (i + 1);
    sel.appendChild(o);
  });
  sel.value = [...sel.options].some((o) => o.value === keep) ? keep : '';
}

export async function micOn(): Promise<void> {
  const a = audio();
  if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia || !a.audioWorklet)
    throw new Error('이 브라우저는 녹음을 지원하지 않습니다 (https 주소인지 확인)');
  if (!R.mod) {
    await a.audioWorklet.addModule(workletUrl);
    R.mod = true;
  }
  const dev = $select('micSel').value;
  // 악기 녹음: 에코 제거·잡음 제거·자동 볼륨은 끔
  R.stream = await navigator.mediaDevices.getUserMedia({
    audio: { deviceId: dev ? { exact: dev } : undefined, echoCancellation: false, noiseSuppression: false, autoGainControl: false, channelCount: 1 },
  });
  R.src = a.createMediaStreamSource(R.stream);
  R.node = new AudioWorkletNode(a, 'countin-rec', { numberOfInputs: 1, numberOfOutputs: 1, outputChannelCount: [1] });
  R.sink = a.createGain();
  R.sink.gain.value = 0;
  R.an = a.createAnalyser();
  R.an.fftSize = 1024;
  R.src.connect(R.node);
  R.node.connect(R.sink).connect(a.destination);
  R.src.connect(R.an);
  R.node.port.onmessage = onRecMsg;
  R.stream.getAudioTracks().forEach((t) =>
    t.addEventListener('ended', () => {
      if (R.rec) recStop();
      micOff();
      sessMsg('마이크 연결이 끊겼습니다.');
    }),
  );
  listMics();
  meter();
  setMyStatus('마이크 준비');
}

export function micOff(): void {
  if (R.rec) recAbort();
  cancelAnimationFrame(R.raf);
  try {
    if (R.stream) R.stream.getTracks().forEach((t) => t.stop());
  } catch {}
  try {
    if (R.src) R.src.disconnect();
    if (R.node) R.node.disconnect();
    if (R.sink) R.sink.disconnect();
  } catch {}
  R.stream = R.src = R.node = R.sink = R.an = null;
  $('micLvl').style.width = '0';
  setMyStatus('대기');
  emit('sess:render');
}

/** 입력 레벨 표시 */
function meter(): void {
  cancelAnimationFrame(R.raf);
  const buf = new Float32Array(1024);
  const tick = () => {
    if (!R.an) return;
    R.an.getFloatTimeDomainData(buf);
    let pk = 0;
    for (let i = 0; i < buf.length; i++) pk = Math.max(pk, Math.abs(buf[i]));
    const db = pk > 0 ? 20 * Math.log10(pk) : -100;
    const w = clamp((db + 60) / 60, 0, 1);
    const bar = $('micLvl');
    bar.style.width = (w * 100).toFixed(1) + '%';
    bar.classList.toggle('hot', pk > 0.98);
    R.raf = requestAnimationFrame(tick);
  };
  tick();
}
