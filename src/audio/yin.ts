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
    let best = 0,
      depth = 1;
    // Inspect shorter periods too. Discard out-of-range F0 instead of
    // returning a longer multiple of its period inside the target band.
    for (let i = 2; i < limit; i++) {
      if (diff[i] > 1 - detector.minConfidence || diff[i] > diff[i - 1] || diff[i] >= diff[i + 1])
        continue;
      // A weak fundamental may leave an early, shallower harmonic trough.
      const valley =
        diff[i] -
        (diff[i - 1] - diff[i + 1]) ** 2 / (8 * (diff[i - 1] + diff[i + 1] - 2 * diff[i]));
      if (!best || (Math.abs(i - 2 * best) <= 1 && depth > 0.035 && valley < depth * 0.35)) {
        best = i;
        depth = valley;
      }
    }
    if (!best) return missing;
    const a = raw[best - 1],
      b = raw[best],
      c = raw[best + 1];
    const hz = fs / (best + (0.5 * (a - c)) / (a + c - 2 * b));
    if (!(hz >= minHz && hz <= maxHz)) return missing;
    return { ms, hz, confidence: 1 - diff[best], rms, voiced: true };
  };
}
