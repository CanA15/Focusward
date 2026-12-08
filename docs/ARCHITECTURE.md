# Focusward architecture

## Local-only rule

Focusward must not require or contact a backend. The application bundle contains every visual resource, including the local blocked page. The native target intentionally contains no networking implementation.

## Enforcement flow

1. The user starts a timed session, activates Daily Limits, or uses both features.
2. Focusward saves each feature state in `UserDefaults`.
3. Focusward scans each running supported browser on its own background queue.
   - Safari, Google Chrome, and Arc answer Apple Events for their open windows, spaces (in Arc), tabs, and tab addresses. Focusward reads the scripting definition (`.sdef`) from the browser bundle to resolve the four-character codes for each browser.
   - Firefox answers macOS Accessibility Application Programming Interface (API) queries for the active tab address and address bar of each open window.
   - Because each browser runs on a separate background queue, a slow reply or permission prompt in one browser does not block the user interface or the other browsers.
4. Complete URLs exist only for the duration of a scan. Focusward extracts hostnames and does not log or persist the original URL strings.
5. Focusward navigates a matching tab to the bundled `blocked.html` file.
6. The native timers remain authoritative. The countdown displayed by the HTML file is informational.

## Timed friction and hold-to-unlock

To end a timed Block Session early or turn off Daily Limits, the user holds the unlock button continuously for the configured unlock friction delay (`15s`, `30s`, or `60s`, locked while either a Block Session or Daily Limits are active). Releasing early drains the linear progress fill and records a local friction save, shown as "Stayed blocked" in Statistics. To start a Daily Limits break, the user selects a length and holds a button for 5 seconds. VoiceOver users can start the same timed hold with an accessibility action and stop it by activating the button again; the full wait still applies, so no input method can skip it.

While a timed session or Daily Limits are active, an ordinary quit is refused. A logout, restart, or shutdown can still quit Focusward.

## Daily Limits

Daily Limits are independent from timed sessions. The user can activate either feature or both features.

While Daily Limits are active, every enabled listed website is blocked (paused sites are skipped). Each website has a separate daily break allowance (from `0m` up to `1440m`). A site with `0m` allowance has no break time available and stays blocked all day. A break opens one website for a length that the user selects, up to the break time left for that day.

To start a break, the user selects the length and holds a button for 5 seconds. To turn off Daily Limits, the user holds for the configured unlock friction delay.

A break uses clock time. Time counts while browsers are in the background, while the Mac sleeps, and while Focusward is not running. A break reserves its full length when it starts. If the user ends a break early, Focusward charges the time used, rounded up to whole minutes.

Focusward resets all break time and ends all breaks at local midnight. Deactivation ends a break in progress and stops enforcement. Deactivation does not clear used break time. Configuration controls (adding/removing websites, `- / +` allowance steppers, and per-site toggles) are available only while Daily Limits are inactive.

Each rule also applies to its subdomains, so neither Block Sessions nor Daily Limits accept two rules that cover the same hostnames. For example, `m.youtube.com` cannot be added when `youtube.com` is in the list.

When both features apply to the same website, a timed session has priority. The user cannot start a break on a website when a session rule overlaps the Daily Limits rule. A session start ends a break on a website when a session rule overlaps that website's rule, and Focusward charges only the time used.

During a timed Block Session, the session block list and unlock friction delay are locked in the UI until the session ends or is unlocked via timed friction.

## User interface

The SwiftUI views use the shared tokens and components in `StillnessDesignSystem.swift` and contain no business logic; state and rules live in `FocuswardModel`. [DESIGN.md](DESIGN.md) records the rules for colour, type, components, motion, accessibility, and wording. `blocked.html` repeats the colour values because it cannot read the Swift tokens.

## Local Statistics

Focusward aggregates awake Block Session time, completed sessions, aborted hold-to-unlock saves, and blocked attempt counts per normalized hostname in local `UserDefaults` (`focusStatistics`), retaining at most 90 days of history. Complete URLs, paths, query parameters, and page titles are never persisted. Block Session time excludes system sleep intervals observed via `NSWorkspace` sleep/wake notifications and persisted while the session is active. 7-day and 30-day trend percentages prorate the prior window's final day by the elapsed fraction of today and require at least 30 minutes of prior session time.

"Most blocked" shows each website's blocked visits and its share of all blocked visits in the timeframe, so the shares add up to 100% across every website, including ones beyond the top eight. Focusward does not estimate time saved: a blocked tab says nothing about how long the visit would have lasted.

A blocked visit counts once per browser tab. A tab that keeps reporting the same blocked website within 3 seconds (for example, while it is still loading the blocked page) is the same visit, and several tabs on one website in a single check count as one visit.

## Intentional limits

- Safari, Google Chrome, Arc, and Firefox only.
- Top-level tab URLs only (active tab per window in Firefox).
- Reactive after navigation begins, not a network filter.
- Force Quit, process termination, and reboot remain emergency exits.
- No watchdog or login helper.
