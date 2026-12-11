# Focusward

Focusward is a free, local-only website blocker for macOS, supporting Safari, Google Chrome, Arc, and Firefox. It puts a deliberate pause between impulse and distraction — with no browser extensions, accounts, servers, or system file edits.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/focusward-dark.png">
    <img src="docs/images/focusward-light.png" alt="Focusward Block Session view with a 45-minute timer and four blocked websites" width="680">
  </picture>
</p>

## Features

- **Block Sessions:** Block chosen websites in Safari, Google Chrome, Arc, and Firefox for a preset or custom length (up to 12 hours).
- **Daily Limits:** Keep websites blocked all day with a per-site daily break allowance that resets at local midnight. Starting a break takes a 5-second hold.
- **Hold to unlock:** Ending a session early or turning off Daily Limits requires a 15-, 30-, or 60-second hold, chosen before you start.
- **Local blocked page:** Blocked tabs show an animated Bosphorus halftone with automatic Light/Dark mode, Reduce Motion support, and zero remote assets.
- **Menu bar popover:** Start sessions, watch countdowns, and toggle Daily Limits from the menu bar.
- **Local statistics:** See how long you spend on the websites in your lists, day by day and per website, and how many visits were blocked.
- **Relaunch recovery:** Active sessions and Daily Limits resume automatically after relaunching.
- **Native macOS design:** Built for macOS with Light/Dark mode, VoiceOver labels, Reduce Motion support, and a universal `arm64` / `x86_64` build.

## Screenshots

### Blocked page

Visiting a blocked website replaces the tab with a local page showing the session countdown or remaining break time.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/focusward-shield-dark.jpg">
    <img src="docs/images/focusward-shield-light.jpg" alt="Focusward blocked page for youtube.com over a Bosphorus halftone" width="720">
  </picture>
</p>

### Daily Limits & Menu Bar

Give each website its own daily break allowance, and start or monitor sessions from the menu bar.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/focusward-daily-limits-dark.png">
    <img src="docs/images/focusward-daily-limits-light.png" alt="Focusward Daily Limits showing four websites and an active five-minute break" width="560">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/focusward-menubar-dark.png">
    <img src="docs/images/focusward-menubar-light.png" alt="Focusward menu bar popover with a Block Session countdown" width="230">
  </picture>
</p>

## Privacy

Focusward has no backend, analytics, crash reporter, update checker, or networking code. It reads browser tab URLs only to extract hostnames in memory (all tabs while blocking is active, or the front tab for Statistics on listed websites) — full URLs, paths, query parameters, and browsing history are never saved or logged. See [Security and privacy](docs/SECURITY.md) for the full boundary and known limits.

## Install from source

Requirements:

- macOS 14 or later
- Safari, Google Chrome, Arc, or Firefox
- Xcode 26.5 (tested build configuration)

Clone or download this repository, quit Focusward if it's running, and run:

```sh
./install.sh
```

The script builds a universal Release app (`arm64` and `x86_64`), verifies its signature and architectures, and installs it at `/Applications/Focusward.app`. No paid Apple Developer membership is required. Apple Silicon is tested; physical Intel hardware has not been tested yet. macOS may show its standard administrator prompt if your account can't write to `/Applications`, though Focusward itself never runs as root or installs a privileged helper.

To update, pull the latest source and run `./install.sh` again. End any active Block Session and turn off Daily Limits first, since Focusward won't quit while blocking.

**Browser permissions:**

- **Safari, Chrome, and Arc:** Choose **Allow** when macOS asks for Automation permission. If denied, enable Focusward under **System Settings → Privacy & Security → Automation**.
- **Firefox:** Firefox doesn't expose tabs via Apple Events, so macOS asks for Accessibility permission. Enable Focusward under **System Settings → Privacy & Security → Accessibility**.

## Uninstall

Deleting this repository only removes the source code, not the installed app, its settings, or its permissions.

To uninstall, quit Focusward and move `/Applications/Focusward.app` to the Trash. To also clear its local settings and browser permissions, run:

```sh
defaults delete app.focusward.local
tccutil reset AppleEvents app.focusward.local
tccutil reset Accessibility app.focusward.local
```

## Development and testing

Open `Focusward.xcodeproj` in Xcode, select **My Mac**, and run the `Focusward` scheme.

Run the test suite from the command line:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project Focusward.xcodeproj \
  -scheme Focusward \
  -derivedDataPath /tmp/FocuswardDerived \
  -destination 'platform=macOS' \
  test
```

UI work follows the [design guide](docs/DESIGN.md). Shared tokens and components live in `Focusward/StillnessDesignSystem.swift`.

Both `Debug` (development and tests) and `Release` (installation) build configurations live in the project. `build/` and `DerivedData/` are gitignored and safe to delete.

## Enforcement limits

Focusward adds deliberate friction rather than acting as a tamper-proof lock. It reacts shortly after top-level navigation begins in Safari, Google Chrome, Arc, and Firefox (monitoring the active tab per window in Firefox). Force Quit, process termination, rebooting, deleting preferences, or changing the system clock will bypass it. See [Enforcement limits](docs/SECURITY.md#enforcement-limits) for details.

## License

Licensed under the [MIT License](LICENSE).
