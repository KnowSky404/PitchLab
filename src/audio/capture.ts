import worklet from "./processor.ts?worker&url";
import { audio } from "./engine";
import type { Frame } from "./yin";
import type { Capture } from "../domain/vocal/session";

let active: Microphone | undefined;
const installed = new WeakSet<AudioContext>();
export class Microphone {
  private stream?: MediaStream;
  private source?: MediaStreamAudioSourceNode;
  private node?: AudioWorkletNode;
  private context?: AudioContext;
  private generation = 0;
  private timer?: ReturnType<typeof setTimeout>;
  private closed = false;
  private interrupted = () => {
    if (!this.closed) this.fail();
  };
  private state = () => {
    if (this.context?.state !== "running") this.interrupted();
  };
  constructor(private fail: () => void) {}
  private deadline(ms: number) {
    clearTimeout(this.timer);
    this.timer = setTimeout(this.interrupted, ms);
  }
  async open(): Promise<Capture> {
    if (active || !navigator.mediaDevices?.getUserMedia || !window.AudioWorkletNode)
      throw Error("unsupported");
    active = this;
    this.deadline(30000);
    const [ctx, stream] = await Promise.all([
      audio.unlock(),
      navigator.mediaDevices
        .getUserMedia({
          audio: {
            echoCancellation: false,
            autoGainControl: false,
            noiseSuppression: false,
            channelCount: 1,
          },
        })
        .then((stream) => {
          if (this.closed) {
            for (const track of stream.getTracks()) track.stop();
            throw Error("cancelled");
          }
          this.stream = stream;
          return stream;
        }),
    ]);
    if (this.closed) throw Error("cancelled");
    this.context = ctx;
    ctx.addEventListener("statechange", this.state);
    const track = stream.getAudioTracks()[0];
    track.onended = track.onmute = this.interrupted;
    if (!installed.has(ctx)) {
      await ctx.audioWorklet.addModule(worklet);
      installed.add(ctx);
    }
    if (this.closed || track.readyState !== "live" || track.muted || ctx.state !== "running")
      throw Error("interrupted");
    this.source = ctx.createMediaStreamSource(stream);
    this.node = new AudioWorkletNode(ctx, "pitchlab-yin", {
      channelCount: 1,
      channelCountMode: "explicit",
      numberOfOutputs: 1,
      outputChannelCount: [1],
    });
    this.node.onprocessorerror = this.interrupted;
    this.source.connect(this.node);
    this.node.connect(ctx.destination);
    const s = track.getSettings?.() ?? {};
    clearTimeout(this.timer);
    return {
      rateHz: ctx.sampleRate,
      sampleRate: s.sampleRate ?? null,
      channelCount: s.channelCount ?? null,
      echoCancellation: s.echoCancellation ?? null,
      autoGainControl: s.autoGainControl ?? null,
      noiseSuppression: s.noiseSuppression ?? null,
    };
  }
  pause() {
    clearTimeout(this.timer);
    this.generation++;
    if (this.node) {
      this.node.port.onmessage = null;
      this.node.port.postMessage(0);
    }
  }
  listen(receive: (frame: Frame) => void) {
    const id = ++this.generation;
    if (!this.node || this.closed) return;
    this.deadline(2000);
    this.node.port.onmessage = ({ data }) => {
      if (this.closed || data.generation !== id || this.generation !== id) return;
      this.deadline(2000);
      receive(data.frame);
    };
    this.node.port.postMessage(id);
  }
  close() {
    if (this.closed) return;
    this.closed = true;
    if (active === this) active = undefined;
    clearTimeout(this.timer);
    this.context?.removeEventListener("statechange", this.state);
    this.source?.disconnect();
    if (this.node) {
      this.node.port.onmessage = null;
      this.node.port.postMessage(-1);
      this.node.port.close();
      this.node.disconnect();
    }
    for (const track of this.stream?.getTracks() ?? []) {
      track.onended = track.onmute = null;
      track.stop();
    }
  }
}
