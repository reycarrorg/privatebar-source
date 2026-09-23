# Contributing

PrivateBar welcomes focused fixes and privacy-preserving improvements.

Before submitting a change:

1. Preserve the Dwarves Foundation MIT notice and independent PrivateBar brand.
2. Run `./scripts/validate.sh`.
3. Run `./scripts/build-app.sh` when the change affects packaging or resources.
4. Explain any capability, entitlement, dependency, persistence, or background
   behavior change in the pull request.
5. Never add a network fetch to Local Quotes under an offline-sounding label.
6. Keep menu-bar geometry tests separate from claims about physical interactive
   behavior on a particular macOS/display configuration.

Changes that add a new entitlement, helper, service, account, remote dependency,
or automatic data import require an explicit privacy design review before code.
