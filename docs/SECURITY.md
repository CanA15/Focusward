# Security and privacy notes

## What Focusward can see

While protection is active, each running supported browser supplies Focusward with tab addresses. Safari, Google Chrome, and Arc supply the address of every open tab through Apple Events. Firefox supplies the address of the active tab in each open window through the macOS Accessibility Application Programming Interface (API). Focusward extracts the hostname in memory to compare it with the active rules. Focusward does not log or save complete addresses, paths, query parameters, page titles, or page contents.

## What Focusward stores

Focusward stores the timed-session settings and the Daily Limits state in the app's local `UserDefaults` container. The Daily Limits state contains normalized domains, the daily break time, the used break time, the current day boundary, the start and end times of a break in progress, and the number of breaks on the current day. If Focusward cannot read the saved Daily Limits, it moves the unreadable data to a separate key in the same container and starts with empty Daily Limits. A later save does not replace that copy. The bundled shield is a local HTML file with a restrictive Content Security Policy and no remote assets.

## Permissions and process boundary

- Focusward never runs as root and does not install a privileged helper.
- Installing into `/Applications` can trigger macOS's standard one-time administrator authorization; this grants no ongoing privilege to Focusward.
- Focusward does not edit `/etc/hosts`, DNS settings, proxies, firewall rules, or protected system files.
- macOS asks for Automation permission for each running scriptable browser (Safari, Google Chrome, and Arc) because Focusward reads and replaces tab addresses through Apple Events.
- macOS asks for Accessibility permission when Firefox is running because Firefox does not expose tabs through Apple Events. Focusward uses the Accessibility API to read the active tab address of each Firefox window and to submit the shield page address in the Firefox address bar.
- Focusward is not App-Sandboxed while browser Apple Event and Accessibility integrations are used. Focusward runs only with the signed-in user's permissions, and its source contains no general file-scanning or networking implementation.

## Enforcement limits

Focusward is a deliberate-friction tool, not a tamper-proof security boundary. Focusward checks running supported browsers approximately twice each second. A blocked page can begin to load briefly before the browser navigates away. Navigating away normally stops that tab's audio and video. In Firefox, Focusward inspects only the active tab of each open window because the Accessibility API does not expose background tabs in the same window. Switching to a blocked background tab in Firefox redirects that tab on the next check. Picture-in-Picture, downloads already started, browser updates, and Private or Incognito windows require manual regression testing before a stable release.

Force Quit, Activity Monitor, Terminal process termination, and reboot remain recovery paths. Deleting the app's local preferences or changing the system clock can also weaken a session. These limits are intentional consequences of staying free, local, unprivileged, and extension-free.
