import { createDetector, detector } from "./yin";
declare const sampleRate: number;
declare class AudioWorkletProcessor {
  port: MessagePort;
}
declare function registerProcessor(name: string, processor: typeof AudioWorkletProcessor): void;

class VoiceProcessor extends AudioWorkletProcessor {
  private frame = new Float32Array(Math.round((sampleRate * detector.frameMs) / 1000));
  private hop = Math.round((sampleRate * detector.hopMs) / 1000);
  private analyze = createDetector(sampleRate);
  private count = 0;
  private elapsed = 0;
  private generation = 0;
  private alive = true;
  constructor() {
    super();
    this.port.onmessage = ({ data }) => {
      this.generation = data;
      this.elapsed = this.count = 0;
      if (data < 0) this.alive = false;
    };
  }
  process(inputs: Float32Array[][], outputs: Float32Array[][]) {
    const input = inputs[0]?.[0];
    if (!this.alive || !this.generation) return this.alive;
    // Browsers may represent digital silence as zero input channels.
    // Use the render quantum for timing and never write to the output.
    const size = outputs[0][0].length;
    for (let i = 0; i < size; i++) {
      this.frame[this.count++] = input?.[i] ?? 0;
      this.elapsed++;
      if (this.count === this.frame.length) {
        this.port.postMessage({
          generation: this.generation,
          frame: this.analyze(this.frame, Math.round((this.elapsed * 1000) / sampleRate)),
        });
        this.frame.copyWithin(0, this.hop);
        this.count -= this.hop;
      }
    }
    return true;
  }
}
registerProcessor("pitchlab-yin", VoiceProcessor);
