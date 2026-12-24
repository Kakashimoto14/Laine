# Laine design system

Version 0.12.0. The rules here are the ones the app follows today. Those marked **(gate)** fail the build when broken.

## What the design is for
Laine should feel calm, private and dependable. Each screen answers one question first, offers one main action, and says plainly what is an estimate.

| Principle | What it means in Laine |
| --- | --- |
| Jakob's law | Standard Android patterns: bottom navigation, bottom sheets, back closes. |
| Fitts's law | Main actions are full-width. Targets are 48 dp **(gate)**. |
| Hick's law | One solid button per screen. Everything else is a tonal button or a row in a list. |
| Proximity | 8 inside a group, 16 inside a card, 12 to 24 between groups. |
| Visibility of status | The chosen category, day and stage are always on screen. Saves and errors are spoken. |
| Error prevention | Deleting asks first. Removing a bookmark offers Undo. |

## Colour
Tokens live in `lib/theme/laine_theme.dart` (`LaineColors.dawn`, `LaineColors.dusk`). No raw colours in screens, apart from illustrations.

- Text is at least 4.5:1 on every surface token **(gate)**.
- Marks, rings and field outlines are at least 3:1 **(gate)**.
- Colour never carries meaning alone: predicted days are dashed, fertile days have a bar, selected chips are filled.

## Layout
- The page title is large and on the left. Text starts on one left edge; only the lock screen is centred.
- Panels (`LaineCard`) are white and borderless on a plum-grey canvas. A tint means "special", so use it once per screen or not at all.
- Links that belong together share one `ListPanel` with `LinkRow`s, not one card each. Icons are plain, without a circle behind them.
- `PageHeading` names a group of panels.
- Radii come from `LaineRadius`: panel 20, tile 18, control 14.

## The cycle ribbon
`lib/ui/cycle_ribbon.dart` is the one picture of a cycle: solid bar for logged period, slim bar for likely fertile days, dashed outline for the expected period, and a dot for the selected day. The words next to it always say the same thing with dates.

## Sample data
"Look around with sample data" on the welcome screen opens the real app on generated entries, held in memory only. The peach bar stays on every tab, so made-up entries are never mistaken for real ones, and it holds the way out. Anything that needs the real vault says so instead of showing a dead switch.

## Type
Figtree, bundled in `assets/fonts` (SIL Open Font License), so text looks the same offline. The peso sign falls back to the phone's font.

Steps: 13, 14, 15, 16, 17, 18, 20, 22, 24, 26, 28, 30, 32, 40, 44 **(gate)**. Nothing is smaller than 13. Every screen must lay out without overflow at 200% system text **(gate)**.

## Components
Use the shared widgets in `lib/ui/widgets.dart` before writing a new one: `PillButton`, `LaineChip`, `LaineCard`, `ListPanel`, `LinkRow`, `PageHeading`, `RoundIconButton`, `LaineSwitchRow`, `SheetHeader`, `StickyActions`.

### Custom buttons
```dart
Semantics(
  button: true,
  label: 'Save log',
  excludeSemantics: true,
  onTap: save,              // required: excludeSemantics hides the child's own tap action
  child: LaineFocusable(    // the one keyboard stop, with a visible ring
    onActivate: save,
    child: GestureDetector(onTap: save, child: ...),
  ),
)
```
Without `onTap`, screen readers announce a button that Switch Access and Voice Access cannot press. Up to v0.8.0 this affected all 35 custom buttons. The gate opens every main screen and sheet and rejects it.

## Motion
180 to 260 ms, used only for feedback or continuity, such as the ribbon's marker sliding to the day she picked. The one exception is the welcome screen, where the marker walks to the example day once in 1.1 seconds. `context.motion()` returns zero when the system asks for reduced motion.

## Still needs people
Automated checks cannot confirm these: a TalkBack pass on a phone, usability sessions (target: 90% task success, SUS 80), and review of the Filipino copy.
