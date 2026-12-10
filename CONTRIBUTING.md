# Contributing

Issues and pull requests are welcome.
For a larger change, open an issue first so we can agree on the approach.

## Requirements

- macOS 15 or later.
- Xcode with Swift 6.2 or later.
- Optionally, an Apple Development signing identity, so the Accessibility grant survives rebuilds.

## Build and test

```sh
swift build
swift test
scripts/check-invariants.sh
scripts/check-invariants-selftest.sh
scripts/check-doc-paths.sh
scripts/check-doc-paths-selftest.sh
scripts/bundle.sh debug      # or release
open build/EverythingShortcut.app
```

`swift test` covers the pure core and needs no permissions.
`scripts/check-invariants.sh` fails when a single-source-of-truth rule breaks, such as AX role strings appearing outside `RoleTable.swift`.
A rule also fails when a path it names is missing, so a rename cannot make it pass on nothing.
`scripts/check-invariants-selftest.sh` plants violations in a copy of the tree and fails unless each one fails exactly the rules it should.
It also fails when a rule has no plant, so add one when you add a rule.
`scripts/check-doc-paths.sh` fails when a tracked file names a `Sources`, `Tests`, `scripts` or `Support` path that is not tracked, or names a folder that stays out of the repo.
It reads the working tree, so stage a new file before you run it.
`scripts/check-doc-paths-selftest.sh` proves it the same way, with uncommitted plants in a scratch repo.
`scripts/check.sh` runs those six, compiles a release build, and fails if that binary contains the DEBUG automation hook.
`scripts/release.sh` runs it before it builds the download.
GitHub Actions runs it on every push to `main` and on every pull request.
`scripts/bundle.sh` writes `build/EverythingShortcut.app` and signs it last.
Its icon comes from `es-dev icon`, which draws the app icon from the badge code on every build.

## Code signing and Accessibility

The app reads other apps' interfaces and posts clicks, so it needs Accessibility.
macOS ties that grant to the bundle id and the signing identity.

`scripts/bundle.sh` signs with `ES_SIGNING_IDENTITY` when it is set, else with the first Apple Development identity in your keychain.
Either keeps the grant across rebuilds.
With neither, it signs ad hoc and warns, and macOS asks for Accessibility again after every build.

## Check it end to end

```sh
scripts/e2e.sh
```

The script bundles the DEBUG app, starts it with `--automation`, and runs `es-dev e2e` against two fixture windows, then against the app's own window.
It prints `VERIFIED` or `NOT VERIFIED` for each check and saves a screenshot of the badges under `build/e2e/`.
The first run needs Accessibility granted to `build/EverythingShortcut.app` in System Settings.
Run it unlocked, on a desktop Space, because a full-screen Space hides the fixture windows, and es-dev stops early with exit 2 when it sees either.
When it stops that way, do not debug: ask the person at the Mac to unlock the screen or switch to a desktop Space, then run it again.
It types real keystrokes, so leave the keyboard and mouse alone while it runs.
The automation hook exists only in DEBUG builds.

These hold for the e2e run and for any check that drives the app through the automation hook:

- Posted keys and clicks land in whatever window is frontmost, so they can edit or submit someone else's work.
  Check the frontmost app with `lsappinfo info -only name $(lsappinfo front)` before you post Escape or Return.
  Take a screenshot right before each automated click, to confirm the target window is still in front.
- This was seen once, with the Claude desktop app full-screen and in front: an app started with `open` put its windows on that full-screen Space, and an automated action could switch Spaces.
  Keep the frontmost app off a full-screen Space before you start the app.
- A locked screen or a full-screen Space shows up in the fixture checks as `listed: false` and `phase stayed idle`.
  Letting the fixture windows join all Spaces does not help.
  When you see either, do not debug: ask the person at the Mac to unlock the screen or switch to a desktop Space.
- This was seen once, from an agent's sandboxed shell tool: an app started there with `open` never wrote its `UserDefaults`, and nothing reported an error.
  The same build, started with the sandbox off, saved its settings.
  Check persisted settings with the sandbox off, and clean up with `defaults delete com.taishikato.EverythingShortcut`.
- The check "no app's scan stopped on the budget" has failed once and passed twice on the same Mac.
  The failed scan took 302 ms while helper processes were unresponsive, and the passing scans took 209 ms and 221 ms.
  That ties the failure to the unresponsive helpers by correlation only, not by a measured cause.
  Rerun it on an idle machine before you debug the scan.

## Release

```sh
scripts/release.sh
```

The script builds a universal (Apple silicon and Intel) release bundle with `scripts/bundle.sh dist`, signs it with a Developer ID Application identity and the hardened runtime, notarizes it, staples the ticket, and writes `build/release/EverythingShortcut-<version>.zip`.
It takes the version from `CFBundleShortVersionString` in `Support/Info.plist`, so bump that first with `scripts/bump-version.sh 0.1.1`, and commit the change.
`scripts/bump-version.sh` edits that one line, and refuses a version that is not `MAJOR.MINOR.PATCH` or that equals the current one.
Do not use `plutil -replace`, because it rewrites the whole file in its own key order.
`scripts/bundle.sh` copies the same value into `CFBundleVersion`, so there is no separate build number.
`ES_DIST_IDENTITY` picks another signing identity.
The script refuses to start with uncommitted changes or when the tag `v<version>` already exists, and it runs `scripts/check.sh` before it builds.
The download's binary is stripped, and its dSYM is written beside the zip as `EverythingShortcut-<version>.dSYM.zip`.
Keep that file and do not publish it, because it is what makes a crash report from that build readable.
At the end the script tags the commit `v<version>`.
The tag is local, so publish it with `git push origin v<version>`.

Notarization needs a notarytool keychain profile, stored once per machine:

```sh
xcrun notarytool store-credentials everything-shortcut --team-id <your team id>
```

`ES_NOTARY_PROFILE` names another profile.

### Diagnostics in the download

This repo has no network code.
`scripts/check-invariants.sh` fails on a transport API, a web URL literal or a package dependency.
The app takes an optional `DiagnosticsSink` through `runEverythingShortcut(diagnostics:)`, and the build from this repo passes none, so it shows no Diagnostics setting and sends nothing.
The official download is built from a private package that depends on this checkout by path and passes a sink that sends to Sentry and PostHog:

```sh
ES_APP_PACKAGE=../everything-shortcut-diagnostics scripts/release.sh
```

`scripts/bundle.sh` then builds the app binary from that package's `EverythingShortcutDistribution` product, and refuses a package that depends on another checkout.
`scripts/release.sh` also requires that package to be a clean git work tree, writes its commit into the tag message, and runs its `scripts/release-hook.sh` with the version and the dSYM zip.
The sink sends the records the app hands it and adds no events of its own.
Every record is built in `Sources/Diagnostics/UsageEvent.swift`, the only file that can call `DiagnosticRecord`'s init, so that file is the complete list of usage events and their fields.
Nothing derived from Accessibility goes into a record: no label text, element or window titles, window ids, app names or keystrokes.
The analytics SDK adds the macOS version, the processor type and its own version to each event, and crash reports carry the crash reporter's device details.
README.md says so too, so update both when the sink changes what it adds.

The zip is published only on [everythingshortcut.com](https://everythingshortcut.com), not on GitHub Releases.
