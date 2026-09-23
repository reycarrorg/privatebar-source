# PrivateBar manual

## First setup

1. Launch PrivateBar. Settings opens and automatic collapse remains disabled.
2. Hold Command and drag the PrivateBar arrow to the right of its separator.
3. Command-drag the icons you want hidden to the separator's left.
4. Keep the timer and Local Quotes items to the arrow's right if you want them
   always visible.
5. Use **Test Collapse**, then **Reveal Everything Safely**.
6. Select **Finish Setup** only after the arrow remains reachable.

macOS, not PrivateBar, performs Command-drag reordering and remembers the result.
PrivateBar cannot read the names or contents of another app's menu-bar item.

## Core gestures

| Gesture | Result |
|---|---|
| Left-click arrow | Conceal or reveal the hidden group |
| Right-click arrow | Open the command menu |
| Click separator | Open the same command menu |
| Option-click arrow | Toggle separator visibility and reveal first if necessary |
| Command-drag | Reorder menu-bar items using macOS |
| Recorded shortcut | Conceal or reveal from anywhere |
| Hover menu bar | Reveal after 0.45s only when explicitly enabled |

## Recovery

Choose **Reveal Everything Safely** from either the command menu or Settings.
This expands the separator, shows both separators, and snoozes auto-collapse for
five minutes.

If layout is badly configured, quit PrivateBar and launch it while holding
Option. PrivateBar starts in the same recovery state.

PrivateBar also refuses to collapse if it can see that its arrow is on the wrong
side of its separator. It restores visibility for each of its own status items
at launch if one was accidentally Command-dragged off the menu bar.

## Auto-collapse

Auto-collapse uses a one-shot timer. When it fires, it checks the pointer against
the menu-bar band of every attached display and checks whether Settings is open.
If either is true, it re-arms rather than closing mid-interaction. No pointer
coordinates or event objects are saved.

**Snooze Auto-Collapse for 5 Minutes** keeps the group expanded temporarily.

## Visual timer

The timer status item appears while active and can optionally remain visible
while idle. Its ring and text show state without relying on color.

- Start the configurable Focus, Short Break, or Long Break preset.
- Start a stopwatch.
- Pause or resume.
- Add five minutes to a countdown.
- Stop and return to idle.

Countdown completion remains visible as **Done** until stopped. A local alert
sound is optional and disabled by default. PrivateBar does not request
notification permission.

The timer derives elapsed time from dates instead of decrementing a persisted
counter, so sleep/wake gaps do not introduce drift. Timer state is intentionally
session-local in version 1.0 and does not resume after the app is quit.

## Local Quotes

Local Quotes is an offline glance display, not a market-data service.

1. Open Settings > Local Quotes.
2. Add a card.
3. Enter a short symbol, price/value, change, and optional note or timestamp.
4. Enable **Show in menu bar**.
5. Set a rotation interval between 2 and 60 seconds.

Symbols are normalized to at most 10 letters/numbers/dots/dashes. Other fields
are flattened to a single line and bounded before rendering. PrivateBar never
fetches, validates, recommends, or labels a value as live.

## Start at login

The switch uses `SMAppService.mainApp`, the macOS-native registration for the
main app. The current state appears below the switch. System Settings may require
approval, and the registration is visible under General > Login Items.

## macOS 27 and notches

PrivateBar uses the only non-invasive public technique available to this class
of utility: status-item length inflation. The upstream Hidden Bar project reports
that macOS 27 can ignore it. PrivateBar reports **Unverified** or **Restricted**
when the system does not provide reliable evidence. It will not silently request
Accessibility or Screen Recording as a workaround.

A notch can also limit the amount of usable menu-bar space. Test recovery before
placing critical items into the always-hidden group.
