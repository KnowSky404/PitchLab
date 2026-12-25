# PitchLab design system

PitchLab should look like one product across Web and Apple, while using familiar controls on each platform. This file defines the shared intent and the reference colors; it does not require identical pixel geometry or replace platform accessibility behavior.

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
| Primary action          | `#7132E4` → `#8035DC`                   | `#7132E4` → `#8035DC` | Stable branded gradient, with `#FFFFFF` text        |

Use text or symbols as well as color to indicate selection and outcomes. Neutral boundaries do not carry meaning by themselves. Use visible focus and at least 4.5:1 contrast for ordinary text; avoid applying opacity to canonical text tokens for normal states. Keep native pressed, keyboard-focus, disabled and destructive behaviors. System keyboard, permission prompts, switches, pickers and navigation materials can keep platform chrome; never force global appearance or hide native accessibility settings. Do not replace scoring semantics, disclose assessment answers, or mark simulated data as actual measurements.

## Layout and hierarchy

- Use a simple hierarchy: one platform page title, clear section headings, one strongest action per group, body descriptions, then quiet helper text. Use platform text styles, Dynamic Type or browser scaling, and localized labels. Do not hard-code text heights.
- Work on a 4-unit rhythm, typically 8–12 within groups, 16–24 for sections and 16–24 for panel padding. Allow larger spacing at wide widths. Web schedules its column breakpoints; Apple responds to window width and Dynamic Type. Grouped forms may use the OS's spacing and corner treatment.
- Web navigation stays in its header. Keep iPhone system bottom tabs and native back navigation. Regular-width iPad uses the centered top text capsule for the same four destinations, with native back navigation and no sidebar. Use the system Liquid Glass surface on iPadOS 26 and newer. Keep an opaque semantic capsule for older versions and Reduce Transparency. Compact iPad uses native tabs. Preserve independent navigation state while rotating or resizing.
- Use at least 44×44 pt Apple controls (44×44 CSS px as the Web target). Respect larger fonts, VoiceOver, increased contrast, and keyboard focus; allow wraps or scroll before clipping. Keep waveform decoration separate from the source announcement and ensure it does not carry training feedback alone.
- A hero is used sparingly. Use neutral surfaces on Training, History, Settings and detailed tools; selected controls use accent surface, not a second page background. Present safety reminders and provider privacy disclosures where the task requires them.

## Change and verification

1. Agree on the role and update this document before intentionally changing a canonical color. Apply changes to [Web CSS](src/styles/app.css) and the [native palette](apps/apple/PitchLab/App/PitchPalette.swift) in the same approved scope, or record a staged exception. A title/hero/primary-action exception should remain localized to its component.
2. Compare semantic values and sample rendered colors, not just constants. Check Home, Training, History, Settings and one detail in both appearances, plus iPhone and iPad navigation. Use synthetic state for screenshots; do not capture accounts, credentials or actual learner data.
3. Verify default and larger text within supported window sizes, contrast, focus and behavior when changing appearance/rotating. Record simulator/real-device coverage separately. A matching hex value does not establish pixel parity, device behavior, or App Store readiness.
