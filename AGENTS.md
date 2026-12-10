# Agent notes

Build, test and signing are in `CONTRIBUTING.md`.

The official download is not built from this repo alone.
It is built from the private repo `taishikato/everything-shortcut-diagnostics`, which depends on this checkout by path and adds the sink that sends diagnostics to Sentry and PostHog.
When you have access, it is cloned next to this checkout at `../everything-shortcut-diagnostics`.
Read its `AGENTS.md` before you touch diagnostics, `scripts/release.sh`, or a release.
