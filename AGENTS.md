# Agent notes

Build, test and signing are in `CONTRIBUTING.md`.

The official download is not built from this repo alone.
It is built from the private repo `taishikato/everything-shortcut-diagnostics`, which depends on this checkout by path and adds the sink that sends diagnostics to Sentry and PostHog.
When you have access, it is cloned next to this checkout at `../everything-shortcut-diagnostics`.
Read its `AGENTS.md` before you touch diagnostics, `scripts/release.sh`, or a release.

## Rules and what enforces them

Each rule below names what catches a break: a script, the compiler through a type, a test, or judgment.
Judgment means only a careful reader catches it.
When you add a rule, add its row.
When a script, a type or a test starts to enforce a rule, change its row in the same change.

| Rule | Enforced by |
| --- | --- |
| No `@unchecked` in `Sources` or `Tests`. | `scripts/check-invariants.sh` |
| `HintCore` imports nothing. | `scripts/check-invariants.sh` |
| AX role strings appear only in `Sources/HintCore/RoleTable.swift`. | `scripts/check-invariants.sh` |
| No `kAX...Role` constants; roles come from the role table. | `scripts/check-invariants.sh` |
| The AppKit coordinate flip appears only in `Sources/HintCore/Geometry.swift`. | `scripts/check-invariants.sh` |
| AX IPC calls appear only in `Sources/EverythingShortcutApp/Scan.swift`. | `scripts/check-invariants.sh` |
| The system Accessibility prompt is called only from `Sources/EverythingShortcutApp/SettingsWindow.swift`. | `scripts/check-invariants.sh` |
| A `DiagnosticRecord` is built only in `Sources/Diagnostics/UsageEvent.swift`. | The compiler: its init is `fileprivate` and its properties have private setters |
| `Diagnostics` imports only `HintCore` and `Foundation`. | `scripts/check-invariants.sh` |
| The build, the tests, the invariants and the path check pass with their self-tests, and the release binary has no DEBUG automation hook. | `scripts/check.sh`, which CI runs on every push to `main` and every pull request |
| A release starts from a clean, untagged tree that passes `scripts/check.sh`. | `scripts/release.sh` |
| A version bump changes only the `CFBundleShortVersionString` line of `Support/Info.plist`. | `scripts/bump-version.sh`; using it instead of `plutil -replace` is judgment |
| This repo has no network code; only the private package sends anything. | `scripts/check-invariants.sh`, for transport APIs, web URL literals and package dependencies; a URL or command built at run time is judgment |
| Nothing derived from Accessibility goes into a diagnostics record. | Judgment, in review of `Sources/Diagnostics/UsageEvent.swift` |
| Every AX read during a scan respects the scan deadline. | `LimitedReader` in `Sources/HintCore/Traversal.swift` for the walk, which cannot reach the raw reader, and `TraversalTests`; `WindowMatching.pair` in `Sources/HintCore/WindowMatching.swift` for the window id (`_AXUIElementGetWindow`, a Mach round trip bounded by the messaging timeout) and frame reads, and `WindowMatchingTests`; the root attribute reads and web accessibility writes in `Sources/EverythingShortcutApp/Scan.swift` are judgment |
| The automation wire's phase, stop reason and surface names match on both ends. | The compiler, through `SessionPhase` and the exhaustive `wireName` switches for `StopReason` and `Surface` in `Sources/AutomationWire/AutomationWire.swift`, and the golden tests in `Tests/AutomationWireTests` |
| A decision that can be tested lives in `HintCore`, not in AppKit or shell code. | Judgment; `swift test` covers `HintCore` |
| A new check or test fails once on a planted break before you trust it. | `scripts/check-invariants-selftest.sh` and `scripts/check-doc-paths-selftest.sh`, each of which fails on a rule with no plant; judgment for other checks and tests |
| Docs and comments say what the code does. | `scripts/check-doc-paths.sh` for a named `Sources`, `Tests`, `scripts` or `Support` path that is not tracked; judgment for the rest |
| A fact an agent needs lives in a tracked file, not in a harness's memory. | Judgment |
| The design notes and plans folders stay untracked, and no tracked doc, script or source file names them as paths. | `scripts/check-doc-paths.sh` for the names; judgment for keeping the folders untracked |
