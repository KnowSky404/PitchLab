# Adaptive pitch practice

At `/adaptive`, the next pitch gap depends on the last answers. The only end-of-run suggestion is the next gap the rule would have played. A guessing model received a suggestion in 1,256 of 4,096 simulations. A learner cannot infer ability or a hearing threshold from a suggested gap, a boundary stop or an individual answer.

## Practice rule, version 1

- Start at 100 cents. The ordered gaps are 10, 25, 50, 100, 200 and 400 cents. Hold after one correct answer. Request one step smaller after a second consecutive correct answer and one step larger after any miss. Reset the streak on **every** request.
- If the requested step is unavailable, keep the same gap. Count such blocks cumulatively across both ends. The third block ends practice without a suggestion, even on answer 16. Otherwise finish after 16 answers and suggest the resulting gap. Each new run starts at 100.
- Each gesture plays one pair. Answer higher or lower once after playback. Text feedback identifies the correct direction and gap immediately. No skip, replay, automatic retry, aggregate score, confidence interval or time pressure to answer.
- Use two original 400 ms sine tones, 200 ms apart from offset to onset, with 12 ms attack, 25 ms release and nominal digital gain 0.12 scaled by master volume. No calibrated sound pressure or equal perceived loudness is implied. Start low and stop if uncomfortable.
- For gap d, let r = 2^(d/1200). Draw a fresh fair direction independently of a lower frequency sampled uniformly in log frequency from 110 to 880/r Hz. Multiply the lower by r for the upper. Order the same unordered pair by direction. Use independent browser random draws with no forced counts. Short runs can be unbalanced.
- Uniform guessing is 50% per trial. For the ideal continuous distribution at a known gap, the two possible ranges of one tone have width 3600−d cents and overlap over 3600−2d cents. The equal-prior optimal single-position classifier is correct with probability 0.5 + d/[2(3600−d)], up to 56.25%. This says nothing about general strategies across rounds, actual listeners or device cues.
- Use the shared audio owner and its playback watchdog. Stop, volume change, hidden page, page exit, route change, observed audio interruption or playback timeout discards unfinished practice. Ignore stale completion and require a new gesture. Keep state in memory only. No microphone, record, export, identity, provider or sync. Any future save requires a new reviewed versioned validator and explicit permission.

## Separate offline experiment

[Web specification E](WEB_SPEC_0.4-0.5.md#e--adaptive-practice-and-proposed-experiment) proposes a longer procedure. Only tests run that procedure. Reproduce both synthetic reports with Bun 1.4.4 from the repository root.

```sh
bun tests/adaptive-simulation.ts
bun tests/adaptive-simulation.ts --practice
```

The first command runs 4,096 pairs per case. Reset Mulberry32 once per row at the seed shown. Within a pair, draw one uniform value per response, first for the 100-cent track, then 400, then 40 fresh responses if eligible. These models ignore sign, so balanced confirmation signs require no draws. There is no audio, learning or serial dependence in the models beyond the specified drift and response probabilities.

At gap x, define P(x,t) = 0.5 + 0.5 / (1 + √2 × (t/x)²). Numeric rows use stationary target t in cents. Lapse uses 0.9 P(x,100) + 0.05. Drift uses t = 25 for the first 12 responses of each track, then 400, including confirmation. Guess, perfect and wrong use probabilities 0.5, 1 and 0.

Tracks use the same two-correct and one-miss rule on 6.25 × 2^(i/2) cents for i = 0…14. Count reversals only when actual movement changes direction and record the pre-move index. Holds and blocks preserve the last movement. Stop in priority order at the third cumulative block, tenth reversal or 60 answers. Simulate both tracks to their own stop. A pair needs ten reversals on each. Boundary and cap counts each include either track, with zero overlap observed.

Take the geometric mean of each track’s last six reversal gaps. Disagree if the ratio of larger to smaller exceeds two (index sums differ by more than 12). For agreeing pairs only, confirm at the geometric midpoint with 40 separate fixed trials. Support requires a 95% Wilson interval (z = 1.96) entirely above 0.5 and including 1/√2, equivalent to 27–33 correct. Never apply this interval to adaptive answers.

| Case    | Seed | Both complete | Either boundary | Either cap | Disagree | Attempted | Supported | Rate of all | Of attempted |
| ------- | ---- | ------------- | --------------- | ---------- | -------- | --------- | --------- | ----------- | ------------ |
| guess   | 8701 | 54 (1.32%)    | 4042 (98.68%)   | 0          | 12       | 42        | 2         | 0.05%       | 4.76%        |
| perfect | 8702 | 0 (0.00%)     | 4096 (100.00%)  | 0          | 0        | 0         | 0         | 0.00%       | —            |
| lapse   | 8703 | 4089 (99.83%) | 0 (0.00%)       | 7          | 968      | 3121      | 1965      | 47.97%      | 62.96%       |
| drift   | 8704 | 3947 (96.36%) | 85 (2.08%)      | 64         | 2016     | 1931      | 505       | 12.33%      | 26.15%       |
| 25      | 8705 | 3992 (97.46%) | 36 (0.88%)      | 68         | 693      | 3299      | 2130      | 52.00%      | 64.57%       |
| 100     | 8706 | 4089 (99.83%) | 1 (0.02%)       | 6          | 793      | 3296      | 2076      | 50.68%      | 62.99%       |
| 400     | 8707 | 3840 (93.75%) | 253 (6.18%)     | 3          | 865      | 2975      | 1633      | 39.87%      | 54.89%       |
| wrong   | 8708 | 0 (0.00%)     | 4096 (100.00%)  | 0          | 0        | 0         | 0         | 0.00%       | —            |

Error is log₂(midpoint/target) for all completed stationary pairs, including disagreements before filtering. The other models have no specified stationary target for this analysis. Use linear interpolation at p × (n−1) on sorted values. These empirical percentiles describe this selected simulation sample only.

| Target | Mean signed error | Median absolute error | Signed p05 | Signed p95 |
| ------ | ----------------- | --------------------- | ---------- | ---------- |
| 25     | 0.0607            | 0.2500                | -0.5833    | 0.6667     |
| 100    | -0.0267           | 0.2500                | -0.7083    | 0.5833     |
| 400    | -0.3188           | 0.3125                | -1.1250    | 0.2917     |

The frozen engineering checks passed. Each stationary case completed at least 3,277 pairs (80%) with median absolute error at most 0.5 octave of the gap. Guess and perfect each had at most 204 supported pairs (5%). Yet only 39.87% of all 400-cent pairs had support, with a negative mean error among completed pairs. Even drift produced 505 supported pairs. Censoring, disagreement and variability limit interpretation. Keep estimates and assessment disabled. Reconsider only after a separate protocol review, independent repeatability and confirmation work, bias and uncertainty checks under lapses and drift, and human and device validation.

## Short practice simulation

The second command uses the actual six-gap rule, one draw per answer and 4,096 runs per case. The seed offset is +1,000. This descriptive check has no performance gate. The last six columns count suggested gaps in cents. Each row sums to 4,096 when adding boundary stops to its suggestions.

| Case    | Seed | Boundary | Suggested | 10  | 25   | 50   | 100  | 200  | 400  |
| ------- | ---- | -------- | --------- | --- | ---- | ---- | ---- | ---- | ---- |
| guess   | 9701 | 2840     | 1256      | 17  | 23   | 95   | 187  | 333  | 601  |
| perfect | 9702 | 4096     | 0         | 0   | 0    | 0    | 0    | 0    | 0    |
| lapse   | 9703 | 21       | 4075      | 154 | 286  | 931  | 1213 | 1093 | 398  |
| drift   | 9704 | 90       | 4006      | 363 | 618  | 966  | 889  | 690  | 480  |
| 25      | 9705 | 107      | 3989      | 981 | 1421 | 1275 | 287  | 24   | 1    |
| 100     | 9706 | 11       | 4085      | 166 | 345  | 1027 | 1260 | 1013 | 274  |
| 400     | 9707 | 1157     | 2939      | 22  | 67   | 227  | 500  | 955  | 1168 |
| wrong   | 9708 | 4096     | 0         | 0   | 0    | 0    | 0    | 0    | 0    |
