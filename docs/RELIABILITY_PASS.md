# PrivateBar 1.1.0 / build 4 candidate

This source candidate builds on the hostless-validation baseline
`3d5f8c843ac1fad94e1e71595195e61d28c92964`. It is not an installed release.

## Changes

- A running or paused timer cannot be replaced by a new session. Settings explains
  the restriction; both menu entry points use the same state-aware controls.
- Settings keeps Reveal Everything Safely accessible above every tab, including
  a Command-Shift-R shortcut. Timer state and progress have descriptive labels.
- Capability copy distinguishes separator measurements from verified icon
  concealment. Existing geometry restrictions and recovery behavior remain.
- Preferences, login-item access, time scheduling, completion sound, and change
  notifications have explicit injection boundaries. Production wiring is excluded
  from the test target. Existing preference keys, defaults and JSON encoding remain.
- Normalized values are saved after normalization, including capped quote arrays.
  Quote advancement no longer resets its own timer. Its preference observer is
  retained and removed on teardown and responds only to its own preference store.
- The validator checks resolved source paths and exact compile arguments, rejects
  build hooks, and limits compilation to one worker with temporary caches.

## Verification boundary

The original 22 tests remain, with ten added definitions covering initialization
neutrality, normalized persistence, quote round trips and limits, selective reset,
shortcut reload semantics, rotation reset/self-notification behavior, active timer
replacement protection, and single completion delivery.

Source review and syntax checks precede separately queued compilation. Test bundle
execution, AppKit lifecycle, UI rendering, physical icon movement, VoiceOver,
packaging, signing and distribution are separate evidence tiers. The packaged
lifecycle harness remains disabled. No new permission, network service, account,
helper, VM, production registration or installation is part of this pass.
