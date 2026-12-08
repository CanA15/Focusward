# Security and privacy

## What Focusward can see

While blocking is active, running supported browsers supply Focusward with tab URLs:

- **Safari, Google Chrome, and Arc** supply every open tab URL via Apple Events.
- **Firefox** supplies the active tab URL of each open window via the macOS Accessibility API. Focusward never traverses inside web page content (`AXWebArea`) and restricts field inspection to toolbar address-bar inputs.

Focusward extracts only the hostname in memory to match active rules. It never logs or saves full URLs, paths, query parameters, page titles, or page contents. Navigating a blocked tab to the local blocked page may still appear in the browser's own history with the blocked hostname and end time.

## What Focusward stores

All data stays in the app's local `UserDefaults` container:

- **Block Session:** Normalized domain rules with blocked/allowed state, preferred duration, early-end hold delay (`15s`, `30s`, or `60s`), active session start and end times, and system sleep intervals during the active session (cleared when the session ends).
- **Daily Limits:** Normalized domains, per-site enabled state, daily break allowance (down to `0m`), used break time, current day boundary, active break start and end times, and today's break count.
- **Statistics:** Up to 90 days of local aggregates — awake Block Session seconds per day and hour, completed sessions, cancelled hold-to-unlock counts, and per-domain blocked visit counts keyed strictly by normalized hostname — plus the `AM/PM` / `24h` chart clock preference. Saved-time totals and open blocked spans from earlier versions are ignored and dropped on the next save.

Decoded values, counts, and timestamps are bounded on load. If Focusward can't read saved Daily Limits, session site rules, or Statistics, it moves the unreadable data to a backup key in the same container and starts cleanly so a later save won't overwrite it.

The bundled blocked page is a local HTML file with a Content Security Policy (`default-src 'none'`) that blocks all remote requests and allows only inline script/style and local bundled images.

## Permissions and process boundary

- Focusward never runs as root and installs no privileged helper.
- Installing into `/Applications` may trigger macOS's standard one-time administrator prompt; this grants no ongoing privilege.
- Focusward doesn't edit `/etc/hosts`, DNS settings, proxies, firewall rules, or protected system files.
- Release builds are ad-hoc signed locally with Hardened Runtime enabled (`com.apple.security.automation.apple-events` only, without `com.apple.security.get-task-allow`), preventing `DYLD_INSERT_LIBRARIES` injection and debugger attachment.
- macOS requests Automation permission for each running scriptable browser (Safari, Google Chrome, and Arc) so Focusward can read and replace tab URLs via Apple Events. Focusward also reads each browser's bundled `.sdef` scripting definition, restricted to regular files inside the browser's `Resources` directory with XML external entity resolution disabled.
- macOS requests Accessibility permission when Firefox is running because Firefox doesn't expose tabs via Apple Events. Focusward may enable `AXManualAccessibility` and `AXEnhancedUserInterface` on Firefox if its accessibility tree isn't built yet, reads the active tab URL of each window, writes the blocked page URL into the verified address bar, and submits via `AXConfirm` or (only after verifying window focus, address-bar focus, and value) a synthetic `Return` keypress targeted to Firefox's process ID.
- Focusward registers the `focusward://` URL scheme and a `DistributedNotificationCenter` notification for single-instance activation; both ignore payloads and only bring the main window forward.
- Focusward isn't App-Sandboxed while browser Apple Event and Accessibility integrations are used. It runs solely with the signed-in user's permissions and contains no general file-scanning or networking code.

## Enforcement limits

Focusward is a deliberate-friction tool, not a tamper-proof security boundary. It checks one running instance per supported browser roughly twice a second, so a blocked page may briefly start loading before redirecting away (which normally stops tab audio and video). In Firefox, only the active tab per open window is visible via Accessibility; switching to a blocked background tab redirects it on the next check. Picture-in-Picture, in-progress downloads, browser updates, and Private or Incognito windows need manual regression testing before a stable release.

Force Quit, Activity Monitor, Terminal process termination, and reboot remain emergency exits. Deleting local preferences or changing the system clock can also bypass a session. These are intentional trade-offs of staying free, local, unprivileged, and extension-free.
