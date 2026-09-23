# Architecture

PrivateBar is one sandboxed macOS process with no helper, extension, daemon,
network entitlement, remote dependency, or IPC endpoint.

```text
AppDelegate
├── GlobalHotKey              Carbon registered combination only
├── MenuBarController
│   ├── arrow NSStatusItem
│   ├── primary separator NSStatusItem
│   ├── optional always-hidden NSStatusItem
│   ├── visual timer NSStatusItem
│   └── Local Quotes NSStatusItem
├── FocusTimerController      date-derived in-memory state machine
├── LocalTickerController     rotates bounded UserDefaults snapshots
├── PreferencesStore          typed ObservableObject facade
├── CompatibilityStore        reports geometry evidence
└── SettingsWindowController  SwiftUI hosted in a single AppKit window
```

## Conceal/reveal mechanism

macOS provides no supported API for hiding a different application's status
item. PrivateBar adapts the MIT-licensed Hidden Bar geometry mechanism:

- Expanded separator length: 20 points.
- Collapsed length: twice the widest attached screen, bounded to 500–10,000.
- Collapsed state: `separator.length > expandedLength + 1`, not equality.
- Display changes recompute and reapply the live length while collapsed.
- The arrow and separators use unique autosave names and force `isVisible` at
  launch for self-recovery.

The controller observes its own button-window width after the first collapse.
A narrow measured window means the OS ignored the requested length and is marked
Restricted. A geometrically honored request on macOS 27 or later remains marked
Unverified because the backing window alone cannot prove that SystemUIServer
moved third-party items.

## State and events

`PreferencesStore` registers safe defaults and writes only to its app-private
UserDefaults domain. Property setters publish narrow NotificationCenter events
so AppKit controllers update without polling.

The focus timer's model has four states (idle, running, paused, completed) and
two modes (countdown, stopwatch). It stores an anchor date and accumulated
elapsed interval. The one-second runtime timer only triggers redraw/recalculation;
it is not the source of truth.

Local Quotes filters out empty cards, rotates over usable snapshots with one
timer only when at least two exist, and stops its timer when disabled.

Auto-collapse is a one-shot timer. Hover tracking is installed dynamically only
when enabled and matches only `mouseMoved`. The callback discards the event.

## Security boundary

The entitlement file contains one key:

```xml
<key>com.apple.security.app-sandbox</key>
<true/>
```

The app cannot make normal outgoing/incoming network connections because it has
no network client/server entitlement. No target is allowed to add a file,
Accessibility, Screen Recording, Apple Events, sensor, personal-information, or
hardware capability without changing the published privacy contract.

The only linked frameworks ship with macOS. The in-tree global hotkey wrapper
replaces Hidden Bar's remote HotKey package, eliminating clean-build downloads.

## Resource and energy behavior

- No continuous work while the focus timer is idle.
- No ticker timer while disabled or while fewer than two cards exist.
- No global mouse monitor while hover-to-expand is off.
- Auto-collapse uses one invalidated/rearmed timer.
- Screen geometry recalculates only on display-change notifications.
- No state is written on every focus tick.

## Compatibility boundary

Deterministic tests prove geometry math, state machines, sanitization, and local
preference behavior. They cannot prove that a specific SystemUIServer build
honors the oversized status-item technique. Physical interactive validation is
required for macOS 27, notches, full-screen spaces, RTL, VoiceOver, crowded bars,
and multi-display layouts.
