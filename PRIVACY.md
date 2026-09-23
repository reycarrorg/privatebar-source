# PrivateBar privacy contract

PrivateBar is designed so that offline operation is enforced at several layers,
not merely promised by a preference.

## Capability ledger

| Capability | Build state | Why |
|---|---:|---|
| App Sandbox | Enabled | Limits the process to declared capabilities |
| Outgoing or incoming network | Not entitled | PrivateBar cannot act as a network client or server |
| Analytics / telemetry / crash upload | Absent | No collection or remote reporting |
| Files and folders | Not entitled | The app does not scan or import user files |
| Accessibility / Screen Recording | Not requested | The app does not inspect other apps or screen pixels |
| Apple Events / Automation | Not entitled | The app cannot script other applications |
| Camera / microphone / location | Not requested | Not used |
| Contacts / Calendar / Photos / Bluetooth / USB | Not requested | Not used |
| Login item | Off by default; user controlled | Implemented with visible, revocable `SMAppService.mainApp` registration |
| Global shortcut | Optional registered combination | Carbon delivers only the registered combination; no general key monitor |
| Pointer movement | Optional and off by default | Checks only whether the cursor enters a menu-bar band; coordinates/events are discarded |
| Local persistence | App-private UserDefaults | Settings, shortcut data, and manually entered quote cards |

The app contains no helper executable, login helper, XPC service, widget
extension, embedded framework, web view, updater, shell command, or remote
package dependency.

## Local Quotes are deliberately not live

A real-time stock price must come from a network or external feed. PrivateBar's
hard offline guarantee is more important than hidden network behavior, so Local
Quotes accepts only text the user deliberately enters in Settings. It does not
read the clipboard, watch folders, contact a market API, infer market status, or
give trading advice. Notes can be used to record the value's source or timestamp.

## Data lifecycle

PrivateBar stores:

- Reveal/conceal and timer preferences.
- An optional global shortcut specification.
- Up to 20 Local Quote cards containing the text the user typed.
- The first-run setup completion flag.

The focus clock is intentionally not written every second. Runtime timer state
exists in memory and is based on dates to avoid drift through sleep/wake.

The Privacy pane offers two explicit, reviewable actions:

- **Clear Local Quotes** removes only quote-card text.
- **Reset All PrivateBar Data** removes every PrivateBar-owned preference key
  and disables the app-controlled login item. It does not delete files, move
  menu-bar items, or alter another app's data.

macOS separately remembers status-item positions and login-item approval state.
Those are system-managed records, not a PrivateBar database.

## Static and package verification

Run:

```sh
./scripts/audit-privacy.sh
```

The audit rejects network APIs and entitlements, updater/telemetry frameworks,
web views, helpers, subprocess APIs, and remote package declarations. When given
a built app path it also reads the signed entitlements and requires:

```text
com.apple.security.app-sandbox = true
com.apple.security.network.client = absent
com.apple.security.network.server = absent
```

`Resources/PrivacyInfo.xcprivacy` declares no tracking and no collected data. It
lists only the UserDefaults required-reason category (`CA92.1`) used for the
app's own preferences.

Static checks and entitlements are strong evidence of the app's capability
boundary. They are distinct from an interactive UI test and from a live packet
observation. Release notes should keep those verification categories separate.
