# Validation architecture

PrivateBar uses separate evidence tiers so development checks cannot accidentally
exercise the production application identity on a normal user account.

| Tier | Normal development account | Disposable macOS VM |
| --- | --- | --- |
| Source privacy and metadata lint | Allowed | Allowed |
| Xcode project generation and topology audit | Allowed | Allowed |
| Production source type-check | Allowed | Allowed |
| Hostless logic test-bundle compilation | Allowed | Allowed |
| Logic-test bundle execution | Not authorized by the normal validation script | May be authorized separately |
| Production app launch, Finder reopen, or Launch Services testing | Prohibited | Required for final lifecycle evidence |
| Physical menu-bar concealment | Not established | Separate physical macOS evidence tier |

## Normal-account boundary

`PrivateBarLogicTests` is an unhosted unit-test bundle with the test-only identity
`dev.privatebarproject.logic-tests`. It has no dependency on `PrivateBar.app`, no
`TEST_HOST` setting, and no concrete `BUNDLE_LOADER`; Xcode's default loader
expression only references the unset host variable. It has no application
entitlements or production-application macro-expansion host. Its exact source
allowlist includes the models, preference and timer interfaces, injected preference,
focus and quote controllers, notification names, and test files. The 22 original
tests are retained alongside ten dependency tests. `ProductionDependencies.swift`
is excluded: it alone supplies standard preferences, the real login-item adapter,
the run-loop scheduler, sound, and shared controller factories.

`scripts/validate.sh` stages source in an owner-only temporary directory, regenerates
the project, runs the privacy and topology audits, lints metadata, type-checks
production sources, and compiles the hostless logic test bundle without executing
it. It does not invoke an application, execute a test bundle, inspect
normal-account PrivateBar data, inspect or signal PrivateBar processes, build
packages, or use Launch Services.

The former hosted bootstrap test remains excluded. Bootstrap behavior is
compile-only until the production app can be exercised in a disposable VM.
Preference and ticker test definitions now use memory-only storage, a fake login
manager, a private notification center and manual scheduling. No distinct
`UserDefaults` suite is used. Test definitions and compilation do not establish
passing assertions: executing any test bundle requires separate authorization.

The topology audit resolves actual build-file IDs and group paths, verifies the
test target's configuration and scheme references, rejects build scripts and
scheme execution hooks, scans every allowed source for production runtime
dependencies, and compares the compiler action with the reviewed argument list.
The compile phase uses one compiler worker and explicit temporary cache paths.
These checks catch reviewed regression patterns; they are not a sandbox against
arbitrary changes to the validation tools themselves.

## Disposable-VM runtime gate

The packaged lifecycle harness currently refuses before creating temporary files or
probing the account. A future reviewed change must provision a root-owned VM
attestation and run the production-identity candidate only in a fresh, offline,
disposable macOS VM with no prior PrivateBar installation, registration, process,
preferences, sandbox container, Application Support state, or login item. The VM
must be reverted or destroyed after collecting fixed, non-sensitive receipts.

That future tier must separately prove cold launch, delegate assignment,
`applicationDidFinishLaunching`, menu-controller construction, same-process reopen,
one visible Settings window, zero network sockets, exact-PID cleanup, and no privacy
permission workaround. It must not be described as proof of physical menu-bar
concealment.
