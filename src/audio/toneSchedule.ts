export const leadMs = 35;
export type ToneEvent = Readonly<{
  waveform: "sine";
  onsetMs: number;
  durationMs: number;
  attackMs: number;
  releaseMs: number;
  frequencyHz: number;
  peakGain: number;
}>;

function positive(value: number) {
  return Number.isFinite(value) && value > 0;
}

// Snapshot the entire list before awaiting a gesture-triggered context resume.
export function prepareTones(events: readonly ToneEvent[], volume: number, finishMs?: number) {
  return prepare(events, volume, false, finishMs);
}

export type Sound = Pick<ToneEvent, "durationMs" | "attackMs" | "releaseMs" | "peakGain"> & {
  gapMs: number;
};

// Explorer and vocal references extend outside the explicit exercise band.
// Preserve the original v1 arithmetic, including its floating-point operation order.
export function prepareLegacy(frequencies: readonly number[], volume: number, sound: Sound) {
  if (
    !Array.isArray(frequencies) ||
    frequencies.length > 32 ||
    !Number.isFinite(sound.gapMs) ||
    sound.gapMs < 0
  )
    throw new RangeError("Invalid sequence");
  const { durationMs, gapMs, attackMs, releaseMs, peakGain } = sound;
  return prepare(
    frequencies.map((frequencyHz, i) => ({
      waveform: "sine",
      onsetMs: i * (durationMs + gapMs),
      durationMs,
      attackMs,
      releaseMs,
      peakGain,
      frequencyHz,
    })),
    volume,
    true,
  );
}

function prepare(events: readonly ToneEvent[], volume: number, legacy: boolean, finishMs?: number) {
  if (!Array.isArray(events) || events.length < 1 || events.length > 32)
    throw new RangeError("Expected 1–32 tones");
  if (!Number.isInteger(volume) || volume < 1 || volume > 100)
    throw new RangeError("Invalid master volume");

  const count = events.length;
  const tones: {
    onsetMs: number;
    length: number;
    endMs: number;
    attackMs: number;
    releaseMs: number;
    frequencyHz: number;
    peak: number;
  }[] = [];
  let durationMs = 0;
  for (let i = 0; i < count; i++) {
    const event: ToneEvent = events[i];
    if (!Object.hasOwn(events, i) || !event) throw new RangeError("Missing tone");
    const {
      waveform,
      onsetMs,
      durationMs: length,
      attackMs,
      releaseMs,
      frequencyHz,
      peakGain,
    } = event;
    if (
      waveform !== "sine" ||
      !Number.isFinite(onsetMs) ||
      onsetMs < durationMs ||
      !positive(length) ||
      !positive(attackMs) ||
      !positive(releaseMs) ||
      attackMs + releaseMs > length ||
      onsetMs + length > 20_000 ||
      !positive(frequencyHz) ||
      !positive(Math.fround(frequencyHz)) ||
      (!legacy && (frequencyHz < 110 || frequencyHz > 880)) ||
      !positive(peakGain) ||
      peakGain > 0.16
    )
      throw new RangeError("Invalid tone");
    const peak = (peakGain * volume) / 100;
    if (Math.fround(peak) === 0) throw new RangeError("Unrepresentable gain");
    durationMs = onsetMs + length;
    tones.push({ onsetMs, length, endMs: durationMs, attackMs, releaseMs, frequencyHz, peak });
  }

  // Optional common deadline from the first scheduled origin, never a shorter pulse.
  if (
    finishMs !== undefined &&
    (!Number.isFinite(finishMs) || finishMs < durationMs || finishMs > 20_000)
  )
    throw new RangeError("Invalid playback deadline");

  // Resolve against one running audio clock. Return nothing to the caller until
  // every oscillator frequency and ramp can be represented on this clock.
  function scheduleAt(currentTime: number, sampleRate: number) {
    const origin = currentTime + leadMs / 1000;
    if (
      !Number.isFinite(currentTime) ||
      currentTime < 0 ||
      origin <= currentTime ||
      !positive(sampleRate)
    )
      throw new RangeError("Invalid audio clock");
    return Object.freeze(
      tones.map(({ onsetMs, length, endMs, attackMs, releaseMs, frequencyHz, peak }, i) => {
        if (Math.max(frequencyHz, Math.fround(frequencyHz)) >= sampleRate / 2)
          throw new RangeError("Frequency reaches Nyquist");
        const at = origin + onsetMs / 1000;
        const end = legacy ? at + length / 1000 : origin + endMs / 1000;
        const attackEnd = legacy ? at + attackMs / 1000 : origin + (onsetMs + attackMs) / 1000;
        const releaseStart = legacy ? end - releaseMs / 1000 : origin + (endMs - releaseMs) / 1000;
        if (!(at < attackEnd && attackEnd <= releaseStart && releaseStart < end))
          throw new RangeError("Unrepresentable envelope");
        const pad = i === count - 1 && finishMs !== undefined && finishMs > endMs;
        const stopAt = pad ? origin + finishMs / 1000 : end;
        if (pad && !(Number.isFinite(stopAt) && stopAt > end))
          throw new RangeError("Unrepresentable playback deadline");
        return Object.freeze({
          frequencyHz,
          peak,
          at,
          attackEnd,
          releaseStart,
          end,
          stopAt,
        });
      }),
    );
  }
  return Object.freeze({ durationMs: finishMs ?? durationMs, scheduleAt });
}
