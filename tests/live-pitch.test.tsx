import { expect, test } from "bun:test";
import { renderToStaticMarkup } from "react-dom/server";
import { transpose } from "../src/domain/music";
import { match, type Point } from "../src/domain/vocal/score";
import { Live } from "../src/features/PitchPlot";

function guidance(offset: number, tolerance: number) {
  const hz = transpose(440, offset);
  const points = Array.from({ length: 125 }, (_, i): Point => [i * 40, hz]);
  const html = renderToStaticMarkup(
    <Live
      frame={{ ms: 4960, hz, rms: 0.1, confidence: 1, voiced: true }}
      points={points}
      target={440}
      tolerance={tolerance}
      control={false}
    />,
  );
  return { html, inTune: match(points, 440, tolerance, 1000).inTuneFraction };
}

for (const tolerance of [10, 25, 50, 100]) {
  test(`live guidance agrees with matching at both ±${tolerance} cent limits`, () => {
    for (const sign of [-1, 1]) {
      const edge = guidance(sign * tolerance, tolerance);
      expect(edge.inTune).toBe(1);
      expect(edge.html).toContain("在目标区间内");
      const outside = guidance(sign * (tolerance + 0.001), tolerance);
      expect(outside.inTune).toBe(0);
      expect(outside.html).toContain(sign > 0 ? "偏高，轻轻降低" : "偏低，轻轻升高");
    }
  });
}
