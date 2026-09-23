# Security policy

## Supported version

The current source and latest packaged release are supported.

## Security properties that must remain true

- The app target is sandboxed and has no network entitlement.
- No target silently adds telemetry, analytics, an updater, remote logging, or a
  network-backed quote provider.
- No Accessibility, Screen Recording, Apple Events, broad file, camera,
  microphone, location, Contacts, Calendar, Photos, Bluetooth, or USB capability
  is added without a new public review and privacy-boundary decision.
- Hover monitoring remains off by default, mouse-move-only, and non-persistent.
- The global shortcut receives only its registered combination.
- Recovery never moves, deletes, or modifies another app's data.
- Local quote text is bounded and stored only in the app preference domain.
- No secret, credential, API key, or notarization credential is committed.

## Reporting

Please open a private security report with the repository maintainer. Include the
affected version, reproduction steps, and the property above that is violated.
Do not include personal quote-card contents or unrelated system logs.
