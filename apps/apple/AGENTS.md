# PitchLab for Apple

Follow the root privacy, measurement, review and delivery rules. See [development](../../docs/apple/DEVELOPMENT.md) for commands.

- Keep iPhone and iPad on the shared PitchLab scheme. Check in project changes and keep signing personal and local.
- Keep Swift 6 domain logic in PitchLabCore free of UI, audio and storage. Test shared behavior against the repository fixtures. Introduce a new package only for an independent responsibility.
- Own playback on the main actor. Stop on navigation, scene inactivity and route loss. Avoid implicit restarts and overlapping tones. No capture permissions or background playback in this milestone.
- Keep Simplified Chinese as the initial language and provide English in the String Catalog. Exercise compact and regular widths, large text, accessible names and both appearances.
- Run host package tests and simulator tests. Document any untested hardware or OS combinations separately from numerical evidence.
