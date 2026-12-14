export const detector = {
  algorithm: "YIN",
  version: 1,
  minHz: 60,
  maxHz: 1050,
  frameMs: 64,
  hopMs: 40,
  minRms: 0.003,
  minConfidence: 0.87,
  smoothing: "none",
} as const;
export type Frame = {
  ms: number;
  hz: number | null;
  confidence: number;
  rms: number;
  voiced: boolean;
};

// Reuse buffers, decimate by box averaging and compare equal-length windows.
export function createDetector(
  rate: number,
  minHz: number = detector.minHz,
  maxHz: number = detector.maxHz,
) {
  const factor = Math.max(1, Math.floor(rate / 12000)),
    fs = rate / factor;
  const size = Math.round((rate * detector.frameMs) / 1000);
  const samples = new Float32Array(Math.floor(size / factor));
  const limit = Math.ceil(fs / minHz) + 1,
    start = Math.floor(fs / maxHz);
  if (!(start >= 2 && limit > start && limit * 2 < samples.length))
    throw RangeError("Unsupported analysis range");
  const raw = new Float64Array(limit + 1);
  const diff = new Float64Array(limit + 1);
  return (input: Float32Array, ms: number): Frame => {
    if (input.length !== size) throw RangeError("Wrong frame size");
    let energy = 0,
      peak = 0;
    for (let i = 0; i < samples.length; i++) {
      let sum = 0;
      for (let j = 0; j < factor; j++) {
        const x = input[i * factor + j];
        peak = Math.max(peak, Math.abs(x));
        energy += x * x;
        sum += x;
      }
      samples[i] = sum / factor;
    }
    const rms = Math.sqrt(energy / (samples.length * factor));
    const missing = {
      ms,
      rms: Number.isFinite(rms) ? rms : 0,
      hz: null,
      confidence: 0,
      voiced: false,
    };
    if (!(rms >= detector.minRms && peak < 0.999)) return missing;
    let total = 0;
    diff[0] = 1;
    for (let lag = 1; lag <= limit; lag++) {
      let sum = 0;
      for (let j = 0; j < samples.length - limit; j++) {
        const delta = samples[j] - samples[j + lag];
        sum += delta * delta;
      }
      raw[lag] = sum;
      total += sum;
      diff[lag] = total ? (sum * lag) / total : 1;
    }
    function period(i: number) {
      const a = raw[i - 1],
        b = raw[i],
        c = raw[i + 1];
      return i + (0.5 * (a - c)) / (a + c - 2 * b);
    }
    // Compare fractional periods against the original samples. Using integer
    // trough depths alone can favor 2T simply because it rounds more closely.
    function residual(lag: number) {
      const offset = lag * factor,
        k = Math.floor(offset),
        u = offset - k;
      let error = 0;
      const length = input.length - k - 2;
      for (let j = 0; j < length; j += factor) {
        const i = j + k,
          a = input[i - 1],
          b = input[i],
          c = input[i + 1],
          d = input[i + 2];
        const interpolated =
          b + 0.5 * u * (c - a + u * (2 * a - 5 * b + 4 * c - d + u * (3 * (b - c) + d - a)));
        error += (input[j] - interpolated) ** 2;
      }
      return error / (2 * rms * rms * Math.ceil(length / factor));
    }
    let best = 0;
    for (let i = 2; i < limit; i++) {
      if (diff[i] > 1 - detector.minConfidence || diff[i] > diff[i - 1] || diff[i] >= diff[i + 1])
        continue;
      if (!best) {
        best = i;
        continue;
      }
      if (i > best * 2 + 3) break;
      if (Math.abs(i - 2 * best) <= 3) {
        const full = period(i);
        const halfError = residual(full / 2);
        if (halfError > 0.002 && residual(full) < halfError * 0.25) best = i;
        break;
      }
    }
    if (!best) return missing;
    const lag = period(best);
    const hz = fs / lag;
    if (hz * 2 > maxHz && hz <= maxHz && residual(lag / 2) < 0.001) return missing;
    if (!(hz >= minHz && hz <= maxHz)) return missing;
    return { ms, hz, confidence: 1 - diff[best], rms, voiced: true };
  };
}
