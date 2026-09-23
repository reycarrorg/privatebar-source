# Verification model

PrivateBar reports verification in separate categories so a successful compile
is never mistaken for proof of live menu-bar behavior.

## Deterministic

- Metadata and privacy-manifest lint.
- Unit tests for geometry, timer state, quotes, and isolated preferences.
- Release static analyzer.
- Static privacy contract scan.
- No remote package references.
- Clean staged build from a temporary local filesystem.

## Package

- Universal `arm64 + x86_64` binary inventory.
- Hardened-runtime ad-hoc signature verification.
- Signed-entitlement extraction from the exact packaged app.
- Privacy manifest present in the app bundle.
- ZIP extraction and DMG mount verification.
- SHA-256 checksums.

## Runtime smoke

- Launch the packaged app, confirm the process remains alive, inspect crash and
  sandbox logs, and terminate only the test-launched process.
- Confirm no TCP/UDP socket is observed as supplemental evidence.

## Interactive / physical configuration

Still requires a person to observe and operate the actual menu bar:

- Whether macOS 27 moves third-party status items after separator inflation.
- Command-drag feel and recovery on the user's current status-item arrangement.
- Notched display behavior.
- Multiple physical displays and full-screen spaces.
- VoiceOver announcement order.
- High contrast, Reduce Motion, and every menu-bar appearance.
- System Settings login-item approval.

## Distribution

The local ZIP and DMG are ad-hoc signed. Public direct distribution requires a
Developer ID Application certificate, notarization credentials, an accepted
notary result, stapling, and Gatekeeper assessment. Those account-controlled
steps are not represented by a local package pass.
