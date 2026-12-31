# PitchLab design system

PitchLab should look like one product across Web and Apple, while using familiar controls on each platform. This file defines the shared intent and the reference colors; it does not require identical pixel geometry or replace platform accessibility behavior.

## Approved S0 destination model

This is the implementation target from the approved design review, based on [Web 0.5 and Apple before the redesign](https://github.com/KnowSky404/PitchLab/tree/09bd2f097a177b6cdf21984962ee2558aab7f700c237dbc0c3b44dcee0608f78). S0 changes specifications only. Web currently has a header and direct exercise routes. Regular iPad currently uses a text capsule. Track technical acceptance and user acceptance separately from design approval.

Use [KDS 1.6.0 at Manifest f03bbcad1e5f98545ed41ae538aa7b5f6974adcb](https://github.com/KnowSky404/Manifest/tree/f03bbcad1e5f98545ed41ae538aa7b5f6974adcb/tools/kds) with the local Iris Violet roles below. No runtime design service. For new solid primary actions pair Accent with white in light mode and `#201333` in dark mode. Retain the existing gradient only as a localized brand exception during rollout. Require 3:1 for essential boundaries and control states against adjacent colors. The neutral Border alone is insufficient. Start short transitions at 160 ms and remove motion on request. Never gate playback, capture or scoring on animation.

### Navigation and entry points

Use four icon-first destinations in this order. Provide localized names, selected state, visible focus, and a text fallback where necessary. Keep text for permission, destructive, exit and ambiguous actions. Preserve the following [Web routes](src/app/main.tsx) on direct entry, reload and browser back/forward. Shortcuts lead to the same module. The Train catalog is a new destination, independent of Direction.

| Destination and native symbol | Canonical contents and existing Web addresses                                                                                                                                                 |
| ----------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 首页 Home · `house`           | Today `/`, Direction as primary, unscored pause where supported, up to three recent records, latest assessment access and compact Apple daily A4/A5 shortcut                                  |
| 训练 Train · `headphones`     | Listening — Direction `/direction`, adaptive `/adaptive`, reference notes `/notes`, relative distance `/distance`, intervals `/intervals`, pitch and digital amplitude comparisons `/compare` |
| Train                         | Voice — pitch control `/control`, pitch matching `/matching`                                                                                                                                  |
| Train                         | Rhythm — beat `/beat`, pattern comparison `/patterns`                                                                                                                                         |
| Train                         | Free tools — note explorer `/explorer`, pitch monitor `/monitor`. Both unscored                                                                                                               |
| 记录 Records · `clock`        | History `/history`, separate comparison results `/comparisons`, filtered detail and file actions                                                                                              |
| 设置 Settings · `gearshape`   | `/settings`, appearance and language, audio and practice defaults, data and privacy, about                                                                                                    |

Use the same semantics for native routes and Web line icons. Keep one-line task descriptions. At normal width allow at most two destination selections to reach a module. Keep the core action visible without hover. Restore route, filters, selection and position on return or resize. Theme and language changes must not restart audio or lose safety decisions.

- Web uses a 64–72 CSS px desktop rail with hover and focus labels and `aria-current`, title/back/volume above content, and a safe-area bottom bar on narrow screens. Keep browser history, lazy loading and failure recovery.
- iPhone and compact iPad use system bottom tabs. Regular wide iPad uses a centered top capsule, no sidebar. Follow available width in split view. Use native back stacks per tab and system material on iPadOS 26+ with opaque fallback on older versions or Reduce Transparency. Prefer accessible native labels if icon-only tabs cannot preserve semantics.
- Active Focus hides global navigation while retaining exit and stop. Setup shows mode, conditions, volume, storage choices and consequences before Start. Focus orders progress, neutral playback status, prompt, equal answers, feedback and explicit replay/next. Result shows valid count, conditions, final feedback, save status, repeat and review where available.

### Contract boundaries

[Measurement](docs/MEASUREMENT.md), [adaptive rules](docs/ADAPTIVE_PRACTICE.md), [direction exchange](docs/DIRECTION_EXCHANGE.md), [exercise records](docs/EXERCISE_RECORDS.md) and [sync](docs/SYNC.md) remain authoritative. Preserve versions, clocks, tuning, generation, scoring, confidence guards and eligible comparisons. No migrations, new aggregation, default opt-ins or inferred measurements.

- Direction keeps 10 practice or 20 assessment trials. Wait for actual playback completion, accept one answer, replay only the same pair where allowed and advance by gesture. No assessment clues in text, color, curves, status or accessibility trees before completion. Preserve interruption, unscored pause and restart rules.
- Stop playback and capture on existing lifecycle boundaries. Require explicit foreground microphone activation, handle denied and late permissions, release tracks and never retain or transmit PCM. Separate guided, delayed and unassisted results. Missing reliable input cannot yield a score. Keep rest and low-volume guidance.
- Distinguish unsaved, saved but stale, unretained answers and unscored states. Preserve independent consent, preview, archive and deletion scopes. Retry writes idempotently. After commit retry only the read. Keep current-session review available without fabricating persisted history.

### Acceptance by stage

Each stage is separately reversible. Use [workflow gates](docs/WORKFLOW.md) and [validation](docs/VALIDATION.md) with matched synthetic before/after inputs, exact revisions, tools, viewport, appearance and input method. Include empty, failure, retry, cancellation and return. Report simulator, physical device, audio, microphone and provider coverage separately.

| Stage      | Required evidence before advancing                                                                                                                                                                                                                                                                                                                                                                          |
| ---------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| W0 · P0    | At 375×812 anchor comparison deletion to its trigger, name object, scope and irreversible effect, default to Cancel, support Escape and restore focus with ≤1 CSS px scroll drift. Reject stale confirmation. At 320×568 expose Start and Next above safe areas. Quota warnings must not shift content or duplicate writes. Explain volume interruption before adjustment without delaying silence or stop. |
| W1 · P0    | Verify all addresses, navigation and catalog with pointer, keyboard and touch. At 160 CSS px equivalent zoom keep scrolling local to wide tables. Scope musical shortcuts to the instrument.                                                                                                                                                                                                                |
| W2 · P0/P1 | Verify Focus, results, records and settings in three engines. With mode, gap, volume and storage explicit, Web default Start is one gesture, or two via Setup. Target 20 actions through practice result, 21 through detail and 42 through assessment result. Repeat and session-specific review each take one action. Never auto-play on navigation.                                                       |
| A1 · P0    | Verify tabs, catalog and one-tap Home to Setup on iPhone and iPad, rotation, split view and largest Dynamic Type.                                                                                                                                                                                                                                                                                           |
| A2 · P0    | Prove Direction end to end before extending the shell to listening, comparisons and rhythm. Test rapid input, exit, interruptions, concealment and failed saves.                                                                                                                                                                                                                                            |
| A3 · P0/P1 | Verify voice and tools with synthetic pitch gaps, signal loss, permission cancellation and cleanup. Check physical routes and foreground capture separately.                                                                                                                                                                                                                                                |
| A4 · P1    | Verify record filters, settings, file preview, duplicates, old records, deletion scope and return with isolated providers.                                                                                                                                                                                                                                                                                  |

For both platforms test Chinese and English, light and dark, keyboard, screen reader and reduced motion. At fixed normal size target ≤8 pt or CSS px answer-center movement after answering. Document reflow exceptions for accessibility. Verify no navigation occlusion, no duplicate input and no implicit resume.

## Color roles

The Web values in [the current stylesheet](src/styles/app.css) are the baseline. Values are opaque sRGB unless marked as a gradient. Resolve appearance at runtime; do not derive semantic backgrounds by applying opacity over a system default.

| Role                    | Light                                   | Dark                  | Use                                                 |
| ----------------------- | --------------------------------------- | --------------------- | --------------------------------------------------- |
| Page                    | `#F8F9FC`                               | `#13131C`             | Outside panels and under scroll content             |
| Surface                 | `#FFFFFF`                               | `#1F202D`             | Cards, grouped rows and the iPad tab capsule        |
| Foreground              | `#171822`                               | `#F6F5FC`             | Titles, body, labels and controls                   |
| Muted                   | `#5F6474`                               | `#BDC0D3`             | Descriptions, metadata and helper copy              |
| Border                  | `#DFE1E9`                               | `#3A3D4C`             | Panel outlines and neutral separation               |
| Accent                  | `#7234DF`                               | `#C39BFF`             | Links, selected text, focus and pitch graphics      |
| Accent surface          | `#F3EDFF`                               | `#35294A`             | Selected controls and secondary actions             |
| Positive                | `#04795B`                               | `#56E3BD`             | Confirmed, correct or successful states             |
| Negative                | `#B42939`                               | `#FF959E`             | Errors and incorrect states                         |
| Hero                    | `#EEE8FF` → `#F2EAFF` (40%) → `#EBDDFF` | `#352651`             | Editorial lavender introduction, not a default card |
| Hero foreground / muted | `#171422` / `#454356`                   | `#F6F5FC` / `#E5E4F5` | Copy on the lavender hero                           |
| Legacy primary action   | `#7132E4` → `#8035DC`                   | `#7132E4` → `#8035DC` | Stable branded gradient, with `#FFFFFF` text        |

Use text or symbols as well as color to indicate selection and outcomes. Neutral boundaries do not carry meaning by themselves. Use visible focus and at least 4.5:1 contrast for ordinary text; avoid applying opacity to canonical text tokens for normal states. Keep native pressed, keyboard-focus, disabled and destructive behaviors. System keyboard, permission prompts, switches, pickers and navigation materials can keep platform chrome; never force global appearance or hide native accessibility settings. Do not replace scoring semantics, disclose assessment answers, or mark simulated data as actual measurements.

## Layout and hierarchy

- Use a simple hierarchy: one platform page title, clear section headings, one strongest action per group, body descriptions, then quiet helper text. Use platform text styles, Dynamic Type or browser scaling, and localized labels. Do not hard-code text heights.
- Work on a 4-unit rhythm, typically 8–12 within groups, 16–24 for sections and 16–24 for panel padding. Allow larger spacing at wide widths. Web schedules its column breakpoints; Apple responds to window width and Dynamic Type. Grouped forms may use the OS's spacing and corner treatment.
- Use at least 44×44 pt Apple controls (44×44 CSS px as the Web target). Respect larger fonts, VoiceOver, increased contrast, and keyboard focus; allow wraps or scroll before clipping. Keep waveform decoration separate from the source announcement and ensure it does not carry training feedback alone.
- A hero is used sparingly. Use neutral surfaces on Training, History, Settings and detailed tools; selected controls use accent surface, not a second page background. Present safety reminders and provider privacy disclosures where the task requires them.

## Change and verification

1. Agree on the role and update this document before intentionally changing a canonical color. Apply changes to [Web CSS](src/styles/app.css) and the [native palette](apps/apple/PitchLab/App/PitchPalette.swift) in the same approved scope, or record a staged exception. A title/hero/primary-action exception should remain localized to its component.
2. Compare semantic values and sample rendered colors, not just constants. Check Home, Training, History, Settings and one detail in both appearances, plus iPhone and iPad navigation. Use synthetic state for screenshots; do not capture accounts, credentials or actual learner data.
3. Verify default and larger text within supported window sizes, contrast, focus and behavior when changing appearance/rotating. Record simulator/real-device coverage separately. A matching hex value does not establish pixel parity, device behavior, or App Store readiness.
