# Focusward

Focusward is a free, local-only website blocker for macOS. It supports Safari, Google Chrome, Arc, and Firefox. It adds deliberate friction between an impulse and a distracting website without a browser extension, server, account, or protected-system modification.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/focusward-dark.png">
    <img src="docs/images/focusward-light.png" alt="The Focusward window with a 45-minute session and four blocked websites" width="680">
  </picture>
</p>

## Features

- Blocks configured websites in Safari, Google Chrome, Arc, and Firefox during timed sessions.
- Preset and custom session lengths up to 30 days.
- Blocks Daily Limits websites all day. A break opens one website for a set length.
- Gives each Daily Limits website a separate daily break time.
- Starts a break only after a confirmation and a 5-second hold.
- Resets daily break time at local midnight.
- Local animated halftone Bosphorus shield page with automatic Light/Dark mode, reduced-motion support, and no remote resources.
- Menu bar popover for starting sessions, monitoring countdowns, and ending active breaks quickly.
- Ends a session early or turns off Daily Limits only after a confirmation and a 30-second hold.
- Local session recovery after relaunching the app.
- Local daily-limit recovery after relaunching the app.
- Universal `arm64` and `x86_64` build.

## Screenshots

### Focus Shield

When you visit a blocked website, Focusward replaces the tab locally with an animated Bosphorus halftone shield that adapts to macOS Light and Dark appearance and shows your remaining countdown or Daily Limits break balance.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/focusward-shield-dark.jpg">
    <img src="docs/images/focusward-shield-light.jpg" alt="The Focusward Bosphorus halftone shield page blocking youtube.com" width="720">
  </picture>
</p>

### Daily Limits & Menu Bar

Keep distracting websites blocked all day with separate per-site break allowances, and check or start sessions directly from the macOS menu bar.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/focusward-daily-limits-dark.png">
    <img src="docs/images/focusward-daily-limits-light.png" alt="Focusward Daily Limits showing four websites and an active five-minute break" width="560">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/focusward-menubar-dark.png">
    <img src="docs/images/focusward-menubar-light.png" alt="Focusward menu bar popover with an active session countdown" width="230">
  </picture>
</p>

## Privacy

Focusward has no backend, analytics, crash uploader, update checker, or networking implementation. Running supported browsers supply tab URLs while protection is active, but Focusward extracts only the hostname in memory and does not persist or log browsing history, paths, or query parameters. See [Security and privacy notes](docs/SECURITY.md) for the complete boundary and known limitations.

## Install from source

Requirements:

- macOS 14 or later to run Focusward
- Safari, Google Chrome, Arc, or Firefox
- Xcode 26.5 to build from source (tested configuration)

Clone or download this repository, quit Focusward if it is already running, and run:

```sh
./install.sh
```

The script builds a universal Release app locally, verifies its code signature and architectures, and installs it at `/Applications/Focusward.app`. The build contains native Apple Silicon and Intel slices; Apple Silicon is tested, while execution on physical Intel hardware has not yet been tested. No paid Apple Developer membership or prebuilt binary is required. macOS may show its standard one-time administrator prompt if your account cannot write to the system Applications folder; Focusward itself never runs as root or installs a privileged helper.

To update, pull the latest source and run `./install.sh` again.

Focusward does not quit during a focus session or while Daily Limits are on. Before you install or update, end the session and turn off Daily Limits.

The first time Focusward checks Safari, Google Chrome, or Arc, macOS asks whether Focusward may control that browser. Choose **Allow**. If permission was denied, enable Focusward under **System Settings → Privacy & Security → Automation**.

The first time Focusward checks Firefox, macOS asks for Accessibility permission because Firefox does not expose tabs through Apple Events. Enable Focusward under **System Settings → Privacy & Security → Accessibility**.

## Uninstall

The repository is only the source used to build Focusward. You may delete it after installation, but doing so does not remove the installed app, its settings, or its permissions. You will need to clone it again to build future updates.

To uninstall Focusward, quit it and move `/Applications/Focusward.app` to the Trash. That is sufficient for a normal uninstall. To also erase its local settings and Automation and Accessibility permissions, run:

```sh
defaults delete app.focusward.local
tccutil reset AppleEvents app.focusward.local
tccutil reset Accessibility app.focusward.local
```

## Development and testing

Open `Focusward.xcodeproj` in Xcode, select **My Mac**, and run the `Focusward` scheme.

Command-line tests:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project Focusward.xcodeproj \
  -scheme Focusward \
  -derivedDataPath /tmp/FocuswardDerived \
  -destination 'platform=macOS' \
  test
```

Xcode's **Debug** and **Release** configurations are project settings and remain in the repository. Debug is used for development and tests; Release is optimized for installation. Generated apps and intermediate files under `build/` and `DerivedData/` are ignored by Git and can be deleted safely.

## Enforcement limits

Focusward is a deliberate-friction tool, not a tamper-proof security boundary. It supports Safari, Google Chrome, Arc, and Firefox, and reacts shortly after top-level navigation begins. In Firefox, it monitors the active tab of each open window. Force Quit, process termination, reboot, preference deletion, and system-clock changes remain recovery paths. See [the security notes](docs/SECURITY.md#enforcement-limits) for additional caveats.

## License

Focusward is available under the [MIT License](LICENSE).
