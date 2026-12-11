# Focusward Design

Focusward should feel like a calm, first-party Mac utility. The timer is the main object on screen; everything else stays quiet around it. Follow these rules for every screen, sheet, and component.

Tokens and components live in `Focusward/StillnessDesignSystem.swift` — the source of truth for values, while this guide defines how to use them. Reuse existing components before adding new ones.

## Colour

- **One accent.** The app icon's blue (`StillnessColor.accent`) is the only accent. Use it for the primary action, selection, "on" states, and the current focus.
- **Red means removing protection.** `red`, `redSoft`, and `redFill` are only for ending early, turning limits off, starting a break, and used-up limits. Never use red for decoration or ordinary errors in a list.
- **Neutrals for everything else.** Surfaces are `canvas` (page), `group` (lists and cards), `fill` and `fill2` (tracks, tiles, quiet buttons), and `line` (hairlines).
- **Text contrast.** Readable text uses `ink` or `ink2`. `ink3` is only for placeholders, keyboard hints, dots, and dashed outlines, never for a status or value someone needs to read.
- **Light and dark.** Every colour is adaptive. Check both appearances before shipping.

## Type

- SF Pro everywhere (`StillnessFont`). Numbers always use tabular digits, so counters and clocks never shift. No monospaced fonts.
- Sentence case for titles, labels, and buttons. No all-caps labels.
- Sizes: page title 22 bold, sheet title 15 semibold, large button 14 semibold, body 13, caption 12, micro 11. The session clock is 56 light, the popover and sheet clocks are 28, and metrics are 28 semibold. Don't add new sizes for one-off cases.

## Layout and Components

- **Pages** use `StillnessPage` and `StillnessPageHeader`: a title, an optional one-line subtitle, and an optional trailing control.
- **Lists** are `StillnessGroup`s with 46 pt rows. Each row has a `MonogramTile`, the domain in 13 medium, and its control on the right. Separators are inset to start after the tile.
- **Adding** happens inline with `StillnessAddSiteRow` as the last row of the list, not in a separate search field.
- **Controls** are native where possible: `stillnessSwitch()` for toggles, `StillnessSegmentedControl` for choices, `StillnessStepper` for allowances, and native buttons in sheets with the primary one prominent and blue.
- **Buttons** in pages use `StillnessButton`: `.primary` for the one main action on a screen, `.soft` for secondary row actions, and `.neutral` for everything else.
- **Destructive or protective actions** that remove blocking always use `StillnessHoldButton`, and the hold rule is written once, on the button ("Hold 15s to end early").
- **Remove buttons** may hide until hover, but must also appear on keyboard focus and be available from the row's context menu.
- **No guessed brand glyphs** for websites. Use the letter tile.
- **Charts** draw the data being shown in the accent, one colour only; empty bars are a short `fill` stub. Show a breakdown by previewing one item from a list (on hover and keyboard focus), never by colouring parts of a bar. Bars still counting (today, the current hour) are drawn lighter and labelled "so far".

## Motion

- Use `StillnessMotion`: a strong ease-out (`0.23, 1, 0.32, 1`) for anything entering or responding. 0.12s for presses, about 0.2s for state changes, under 0.3s for anything in the UI.
- Pressable elements scale to 0.97 (`StillnessPressStyle`).
- Holds fill at a constant linear rate and drain quickly on release.
- Don't animate keyboard-driven or frequent actions: section switching, per-second countdown ticks, or statistics timeframe changes.
- Under Reduce Motion, replace movement, scale, and blur with short fades.
- Animate only with purpose: feedback, state changes, or preventing layout jumps — never for decoration.

## Accessibility

- Every interactive element has an accessibility label. Hold buttons also offer a VoiceOver action that starts the same timed hold and stops it when activated again, so the wait still applies.
- Information is never conveyed by colour alone; pair red or blue states with words ("Used up today", "Blocking").
- Anything revealed on hover is also reachable by keyboard.

## Wording

- Names: **Block Session**, **Daily Limits**, **Statistics**, **Blocking**, **Limits on**, **Ending early**, **Take a break**, **Back tomorrow**, **Used up today**, **Time on websites**.
- Avoid jargon: no "Shield", "Friction", "Protection status", or "focus session".
- Be short and literal. Say what happens ("Websites stay blocked until the timer ends."), not how it feels.
- Privacy promises stay true and modest: "Nothing leaves this Mac."

## Blocked Page

`Focusward/Resources/blocked.html` can't read the Swift tokens, so it repeats these values. Keep them in sync with `StillnessColor` when either changes.

| Role | Light | Dark |
| --- | --- | --- |
| Accent | `#1463FF` | `#4D8DFF` |
| Accent soft | `rgba(20, 99, 255, 0.10)` | `rgba(77, 141, 255, 0.18)` |
| Red | `#D92D20` | `#FF6B61` |
| Red soft | `rgba(217, 45, 32, 0.09)` | `rgba(255, 107, 97, 0.15)` |
| Page | `#F2F2F5` | `#1A1A1C` |
| Fill | `rgba(0, 0, 0, 0.05)` | `rgba(255, 255, 255, 0.075)` |
| Ink | `#1D1D1F` | `#F5F5F7` |
| Ink 2 | `#6E6E73` | `#A1A1A6` |
| Ink 3 (non-text) | `#AEAEB2` | `#5A5A5E` |
| Hairline | `rgba(0, 0, 0, 0.085)` | `rgba(255, 255, 255, 0.085)` |

The Bosphorus halftone behind the card uses a blue duotone derived from the accent. Keep its colours in the blue family.
