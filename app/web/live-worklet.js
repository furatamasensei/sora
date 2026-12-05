// Voice mode's microphone: downsamples the input to 16 kHz mono PCM16 and posts ~100 ms frames with their loudness.
class LiveCapture extends AudioWorkletProcessor {
  constructor() {
    super();
    this.ratio = sampleRate / 16000;
    this.pos = 0; // input samples counted toward the next output sample
    this.sum = 0;
    this.n = 0;
    this.frame = 1600; // 100 ms at 16 kHz
    this.out = new Int16Array(this.frame);
    this.i = 0;
    this.sq = 0;
  }

  process(inputs) {
    const ch = inputs[0][0];
    if (!ch) return true;
    for (let k = 0; k < ch.length; k++) {
      this.sum += ch[k];
      this.n++;
      if (++this.pos < this.ratio) continue;
      this.pos -= this.ratio;
      // the mean of the input samples in this step is the low-pass that keeps the downsampling from aliasing
      const v = Math.max(-1, Math.min(1, this.sum / this.n));
      this.sum = 0;
      this.n = 0;
      this.sq += v * v;
      this.out[this.i++] = v < 0 ? v * 32768 : v * 32767;
      if (this.i === this.frame) {
        this.port.postMessage({ pcm: this.out, level: Math.sqrt(this.sq / this.frame) }, [this.out.buffer]);
        this.out = new Int16Array(this.frame);
        this.i = 0;
        this.sq = 0;
      }
    }
    return true;
  }
}

registerProcessor('live-capture', LiveCapture);
