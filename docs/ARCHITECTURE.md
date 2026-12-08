# Focusward architecture

## Local-only rule

Focusward never requires or contacts a backend. Every visual asset, including the local blocked page, ships inside the app bundle. The native target contains no networking code.

## Enforcement flow

1. The user starts a Block Session, turns on Daily Limits, or uses both.
2. Focusward persists each feature's state in `UserDefaults`.
3. Focusward scans each running supported browser on its own background queue:
   - **Safari, Google Chrome, and Arc** answer Apple Events for open windows, spaces (in Arc), tabs, and tab URLs. Focusward reads the browser's bundled `.sdef` scripting definition to resolve its four-character codes.
   - **Firefox** answers macOS Accessibility API queries for each open window's active tab URL and address bar.
   - Running each browser on its own queue keeps slow replies or permission prompts from blocking the UI or other browsers.
4. Full URLs exist only during a scan; Focusward extracts hostnames in memory and never logs or persists complete URLs.
5. Matching tabs are redirected to the bundled `blocked.html`.
6. Native timers remain authoritative; the countdown in `blocked.html` is display-only.

## Hold-to-unlock

Ending a Block Session early or turning off Daily Limits requires holding the button continuously for the configured delay (`15s`, `30s`, or `60s`, locked while either feature is active). Releasing early drains the progress fill and records a local save, shown as **Stayed blocked** in Statistics. Starting a Daily Limits break requires picking a length and holding for 5 seconds. VoiceOver users can start the same timed hold via an accessibility action and cancel by activating again; the full wait still applies.

While a Block Session or Daily Limits are active, ordinary quits are refused. Logout, restart, and shutdown still quit Focusward normally.

## Daily Limits

Daily Limits work independently of Block Sessions; either or both can be active at once.

While Daily Limits are on, every enabled website in the list is blocked (paused sites are skipped). Each website has its own daily break allowance (`0m` to `1440m`). A `0m` allowance leaves no break time and keeps the site blocked all day. Taking a break unblocks that one site for a chosen length up to the time remaining today.

Breaks use wall-clock time, continuing while browsers are in the background, the Mac sleeps, or Focusward is closed. Starting a break reserves its full length; ending it early charges only the minutes used, rounded up.

All break time resets and active breaks end at local midnight. Turning Daily Limits off ends active breaks and stops blocking without clearing used time. Adding or removing websites, adjusting allowances, and toggling individual sites are available only while Daily Limits are off.

Rules include subdomains, so overlapping entries aren't allowed (for example, `m.youtube.com` can't be added alongside `youtube.com`).

When both features cover the same website, Block Sessions take priority: breaks can't start while an overlapping session rule is active, and starting a session ends any overlapping break early (charging only the time used).

During a Block Session, the session block list and early-end hold delay stay locked until the session finishes or ends early.

## User interface

SwiftUI views use the shared tokens and components in `StillnessDesignSystem.swift` and hold no business logic; state and rules live in `FocuswardModel`. [DESIGN.md](DESIGN.md) defines the rules for colour, type, components, motion, accessibility, and wording. `blocked.html` mirrors the colour values since it can't read Swift tokens.

## Local statistics

Focusward stores up to 90 days of local aggregates in `UserDefaults` (`focusStatistics`): awake Block Session time per day and hour, completed sessions, cancelled hold-to-unlock saves, and blocked visit counts per normalized hostname. Full URLs, paths, query parameters, and page titles are never saved.

Block Session time excludes system sleep intervals (observed via `NSWorkspace` sleep/wake notifications and persisted while the session is active) and uses consistent second/minute/hour duration formatting across KPI totals, chart bars, and the live Block Session readout. Today bars label each 4-hour time range directly (`AM/PM` or `24h`), while 7-day and 30-day charts show their date window and calendar dates. 7-day and 30-day trend percentages prorate the prior window's final day by the elapsed fraction of today and require at least 30 minutes of prior session time.

**Most blocked** shows each website's blocked visits and its share of all blocked visits in the timeframe, so shares sum to 100% across all sites (including those beyond the top eight). Focusward doesn't estimate time saved, since a blocked visit reveals nothing about how long the stay would have lasted. Overlapping rules are rejected in both Block Sessions and Daily Limits so visits don't split across subdomains.

A blocked visit counts once per browser tab. Rapid polls seeing the same blocked site within 3 seconds (for instance, while the blocked page loads) count as one visit, as do multiple tabs on the same site in a single scan.

## Intentional limits

- Safari, Google Chrome, Arc, and Firefox only.
- Top-level tab URLs only (active tab per window in Firefox).
- Reactive after navigation begins, not a network filter.
- Force Quit, process termination, and reboot remain emergency exits.
- No watchdog or login helper.
