export const tuningHz = 440;
function hz(n: number) {
  if (!Number.isFinite(n) || n <= 0) throw new RangeError("Invalid frequency");
  return n;
}
export function midiToHz(midi: number, tuning = tuningHz) {
  return hz(hz(tuning) * 2 ** ((midi - 69) / 12));
}
export function hzToMidi(frequency: number, tuning = tuningHz) {
  return 69 + 12 * Math.log2(hz(frequency) / hz(tuning));
}
export function cents(actual: number, target: number) {
  return 1200 * Math.log2(hz(actual) / hz(target));
}
export function transpose(frequency: number, offsetCents: number) {
  return hz(hz(frequency) * 2 ** (offsetCents / 1200));
}
export function semitones(frequency: number, steps: number) {
  return transpose(frequency, steps * 100);
}
const names = "C C♯ D D♯ E F F♯ G G♯ A A♯ B".split(" ");
const labels = "Do Do♯ Re Re♯ Mi Fa Fa♯ Sol Sol♯ La La♯ Si".split(" ");
export function note(midi: number, tuning = tuningHz) {
  if (!Number.isInteger(midi) || midi < 0 || midi > 127) throw new RangeError("Invalid MIDI note");
  const pitchClass = midi % 12;
  const octave = Math.floor(midi / 12) - 1;
  return {
    midi,
    pitchClass,
    octave,
    name: names[pitchClass] + octave,
    solfege: labels[pitchClass],
    frequency: midiToHz(midi, tuning),
  };
}
export function nearest(frequency: number, tuning = tuningHz) {
  const midi = hzToMidi(frequency, tuning);
  const ref = note(Math.round(midi), tuning);
  return { ...ref, continuousMidi: midi, errorCents: cents(frequency, ref.frequency) };
}
