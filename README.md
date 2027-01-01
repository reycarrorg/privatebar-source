<div align="center">
  <h1>PrivateBar</h1>
  <p><strong>Tuck away menu bar icons and bring them back with a click.</strong></p>
  <p>macOS 13+ · Public source preview · 1.1.0</p>
  <p><a href="#quick-start">Quick start</a> · <a href="#features">Features</a> · <a href="#honest-platform-limit">Honest platform limit</a> · <a href="#requirements">Requirements</a> · <a href="#build-test-and-package">Build, test, and package</a></p>
</div>

## Quick start

After [building locally](#build-test-and-package), follow the [placement guide](docs/MANUAL.md) before turning on automatic collapse.

1. Hold **Command** and drag the arrow to the right of the separator. Move one nonessential icon to the left of the separator.
2. Choose **Test Collapse**. The icon should disappear while the arrow stays within reach. Choose **Reveal Everything Safely** to bring it back.
3. Select **Finish Setup** once the arrow stays visible. Keep the timer or Local Quotes to its right to leave them in view.

If the bar is crowded or has a notch, test on the display you use most. Reopen PrivateBar to reach Settings if its controls disappear.

## Current status — public source preview

This is a fresh public source export of the in-progress 1.1.0 reliability
candidate. It contains no private repository history or local build package.
The September 22 source privacy and hostless-test topology checks were earlier
evidence, not a validation of this public export. Compilation, test execution,
packaging, and native runtime results must be reported separately. See
[the earlier verification checkpoint](docs/VERIFICATION_BLOCKER_2026-09-05.md)
and [validation boundaries](docs/VALIDATION_ARCHITECTURE.md).

PrivateBar is an open-source, offline-first macOS menu-bar organizer. It
reproduces Hidden Bar's proven separator-based conceal/reveal behavior and adds
a visual countdown/stopwatch, recovery controls, an opt-in hover gesture, and a
rotating Local Quotes display for values you enter yourself.

It is a native menu-bar application, not a Notification Center widget. The
timer and quote modules appear as independent menu-bar items, so you can
Command-drag them wherever they are most useful.

## Development and review

The [reproducible local macOS build proposal (PR #1)](https://github.com/reycarrorg/privatebar-source/pull/1) remains open. Its goal is to make Xcode/project selection and local packaging verification explicit. It is not an approved release or evidence that a fresh public-export executable passes native validation. Build this source locally and inspect the exact ZIP/DMG verification before relying on a candidate.

## Why this fork exists

The original [Hidden Bar](https://github.com/dwarvesf/hidden) is already open
source under the MIT License and has a strong privacy posture. PrivateBar keeps
that narrow model while making the guarantees easier to inspect:

- One sandboxed app process.
- No network client or server entitlement.
- No network implementation, telemetry, analytics, updater, ads, or account.
- No helper, daemon, XPC service, web view, or subprocess.
- No Accessibility, Screen Recording, Apple Events, microphone, camera,
  location, Contacts, Calendar, Photos, or broad file permission.
- No third-party or remotely fetched package dependency.
- Preferences and manually entered quote text are the only persisted data.

Read [PRIVACY.md](PRIVACY.md) for the capability ledger and verification model.

## Features

### Hidden Bar parity

- Left-click the arrow to conceal or reveal grouped menu-bar items.
- Right-click the arrow, or click the separator, for the command menu.
- Hold Command and drag other menu-bar icons across the separator.
- Option-click the arrow to show or hide separators.
- Optional always-hidden section with explicit recovery guidance.
- Configurable auto-collapse that defers while the pointer is in the menu bar
  or Settings is open.
- Opt-in hover-to-expand, exposed in Settings rather than hidden in Terminal.
- Custom global shortcut using the macOS registered-hotkey API.
- Start at login with `SMAppService.mainApp`—no helper application.
- Widest-display geometry, display hot-plug updates, RTL arrows, and restoration
  of PrivateBar's own status items if they are Command-dragged away.

### Practical additions

- First-run guided placement; no automatic collapse until setup is finished.
- **Reveal Everything Safely** recovery command and Option-launch recovery.
- Reopening PrivateBar always reveals its own controls and presents Settings,
  even when the Dock-less menu-bar agent was already running invisibly.
- Five-minute auto-collapse snooze.
- Accessible control values and an eventless action path for VoiceOver presses.
- Visual focus countdown with configurable focus/short-break/long-break values.
- Stopwatch, pause/resume, add five minutes, and completion state.
- Date-derived timing that stays correct through sleep and wake.
- Optional local completion sound; no notification permission request.
- **Local Quotes** status item for manually entered symbols, values, changes,
  notes, or timestamps. It rotates locally and never claims the data is live.
- In-app privacy capability ledger and explicit local-data reset controls.

## Honest platform limit

macOS does not publish an API for one app to hide another app's status item.
Like Hidden Bar, PrivateBar uses geometry: it expands its separator to push the
items on one side off-screen. The length is:

```text
max(500, min(widest attached screen width × 2, 10,000))
```

The upstream project documents that macOS 27's redesigned menu bar can ignore
this technique. PrivateBar checks the observed separator geometry and reports
the result. Missing or rejected geometry now fails closed: PrivateBar expands
and restores its own controls, suppresses further automatic concealment, and
keeps Settings reachable. On a new/unverified menu-bar generation it does not
add an invasive Accessibility or Screen Recording fallback. Timer, stopwatch,
Local Quotes, settings, and recovery remain usable.

Notched Macs and extremely crowded bars are also limited by the system's layout.
Do not place irreplaceable controls in the always-hidden area until you have
tested **Reveal Everything Safely**.

## Requirements

- macOS 13 Ventura or later.
- Xcode 15 or later to build; this project was validated with Xcode 27 beta and
  Swift 6.4.
- XcodeGen 2.46 or later at `/opt/homebrew/bin/xcodegen`. Both validation and
  packaging call this path directly.
- ripgrep (`rg`) on your `PATH` for the privacy audit.

There are no source packages to resolve and no network connection is required
to build once these tools are installed.

## Build, test, and package

The workspace may be backed by a file-provider folder, so scripts copy the
source to a fresh temporary staging directory before invoking Xcode. This also
keeps generated and intermediate data out of the project.

```sh
./scripts/validate.sh
./scripts/build-app.sh
```

`validate.sh` regenerates the Xcode project in an owner-only temporary stage,
lints metadata, runs the privacy and hostless-test topology contracts,
type-checks production sources, and compiles the 32 deterministic and injected-dependency tests
without executing their bundle.
It intentionally does not execute an application or test bundle on the normal
development account. See [the validation architecture](docs/VALIDATION_ARCHITECTURE.md)
for the disposable-VM runtime gate and in-memory preference coverage.

`build-app.sh` creates a universal `arm64 + x86_64` Release app, ad-hoc signs it
with the hardened runtime and the sandbox entitlement, verifies the signature
and packaged entitlements, embeds the MIT license and upstream notice in the app
bundle, then creates a ZIP, DMG, and SHA-256 manifest under `dist/`.

Ad-hoc packages are intended for local inspection and use. Public direct
distribution still requires the maintainer's Developer ID Application
certificate and Apple notarization credentials.

## Project layout

```text
PrivateBar/
├── Config/                 Info.plist and the one-key sandbox entitlement
├── Resources/              app icon asset and privacy manifest
├── Sources/App/            AppKit/SwiftUI app source
├── Tests/                  hostless deterministic logic tests
├── docs/                   architecture, manual, and verification notes
├── scripts/                project generation, audit, validation, packaging
├── project.yml             XcodeGen source of truth
├── LICENSE                 retained upstream MIT notice + derivative notice
└── THIRD_PARTY_NOTICES.md  upstream attribution
```

## License and attribution

PrivateBar is MIT licensed. Its core behavior is derived from Hidden Bar by
Dwarves Foundation. The original notice is preserved in `LICENSE` and detailed
in `THIRD_PARTY_NOTICES.md`. PrivateBar is independently branded and is not an
official Hidden Bar release.
