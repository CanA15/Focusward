# Security and privacy notes

## What Focusward can see

While protection is active, each running supported browser supplies Focusward with tab addresses. Safari, Google Chrome, and Arc supply the address of every open tab through Apple Events. Firefox supplies the address of the active tab in each open window through the macOS Accessibility Application Programming Interface (API); Focusward never traverses inside web page content (`AXWebArea`) and restricts field inspection to toolbar address-bar inputs. Focusward extracts the hostname in memory to compare it with the active rules. Focusward does not log or save complete addresses, paths, query parameters, page titles, or page contents. Navigating a blocked tab to the local shield page can still appear in the browser's own local history with the blocked hostname and session end time.

## What Focusward stores

Focusward stores the timed-session settings and the Daily Limits state in the app's local `UserDefaults` container. The Daily Limits state contains normalized domains, the daily break time, the used break time, the current day boundary, the start and end times of a break in progress, and the number of breaks on the current day. Decoded preference values and timestamps are bounded on load. If Focusward cannot read the saved Daily Limits, it moves the unreadable data to a separate key in the same container and starts with empty Daily Limits. A later normal save does not replace that copy. The bundled shield is a local HTML file with a Content Security Policy (`default-src 'none'`) that blocks all remote network loads and allows only inline script/style and local bundled images.

## Permissions and process boundary

- Focusward never runs as root and does not install a privileged helper.
- Installing into `/Applications` can trigger macOS's standard one-time administrator authorization; this grants no ongoing privilege to Focusward.
- Focusward does not edit `/etc/hosts`, DNS settings, proxies, firewall rules, or protected system files.
- Release builds are ad-hoc signed locally with Hardened Runtime enabled (`com.apple.security.automation.apple-events` only, without `com.apple.security.get-task-allow`), blocking `DYLD_INSERT_LIBRARIES` injection and debugger attachment on the installed app.
- macOS asks for Automation permission for each running scriptable browser (Safari, Google Chrome, and Arc) because Focusward reads and replaces tab addresses through Apple Events. Focusward also reads each browser's bundled `.sdef` scripting definition (bounded to regular files inside the browser's `Resources` directory, with XML external entity resolution disabled).
- macOS asks for Accessibility permission when Firefox is running because Firefox does not expose tabs through Apple Events. Focusward may enable `AXManualAccessibility` and `AXEnhancedUserInterface` on Firefox if its accessibility tree is not yet built, reads the active tab address of each Firefox window, writes the shield page address into the verified address bar, and submits it via `AXConfirm` or (only after confirming window/address-bar focus and value) a synthetic `Return` keypress targeted to Firefox's process ID.
- Focusward registers the `focusward://` URL scheme and a `DistributedNotificationCenter` notification for single-instance activation; both ignore payloads and only bring the main window forward.
- Focusward is not App-Sandboxed while browser Apple Event and Accessibility integrations are used. Focusward runs only with the signed-in user's permissions, and its source contains no general file-scanning or networking implementation.

## Enforcement limits

Focusward is a deliberate-friction tool, not a tamper-proof security boundary. Focusward checks one running instance per supported browser approximately twice each second. A blocked page can begin to load briefly before the browser navigates away. Navigating away normally stops that tab's audio and video. In Firefox, Focusward inspects only the active tab of each open window because the Accessibility API does not expose background tabs in the same window. Switching to a blocked background tab in Firefox redirects that tab on the next check. Picture-in-Picture, downloads already started, browser updates, and Private or Incognito windows require manual regression testing before a stable release.

Force Quit, Activity Monitor, Terminal process termination, and reboot remain recovery paths. Deleting the app's local preferences or changing the system clock can also weaken a session. These limits are intentional consequences of staying free, local, unprivileged, and extension-free.
