// 녹음용 오디오 워클릿: 마이크 입력을 프레임 번호와 함께 조각내어 메인 스레드로 보냅니다.
class CountinRec extends AudioWorkletProcessor {
  constructor() {
    super();
    this.on = false;
    this.buf = new Float32Array(8192);
    this.n = 0;
    this.f0 = 0;
    this.port.onmessage = (e) => {
      if (e.data === 'start') {
        this.n = 0;
        this.on = true;
      } else if (e.data === 'stop') {
        this.flush();
        this.on = false;
        this.port.postMessage({ end: true });
      }
    };
  }
  flush() {
    if (this.n) {
      this.port.postMessage({ f: this.f0, d: this.buf.slice(0, this.n) });
      this.n = 0;
    }
  }
  process(inputs) {
    const ch = inputs[0] && inputs[0][0];
    if (this.on && ch)
      for (let i = 0; i < ch.length; i++) {
        if (this.n === 0) this.f0 = currentFrame + i;
        this.buf[this.n++] = ch[i];
        if (this.n === this.buf.length) this.flush();
      }
    return true;
  }
}
registerProcessor('countin-rec', CountinRec);
