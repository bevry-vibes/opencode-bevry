# Fork differences and upstreaming map

Status: 2026-12-30 · fork of [anomalyco/opencode](https://github.com/anomalyco/opencode) · fork repo [bevry-vibes/opencode-bevry](https://github.com/bevry-vibes/opencode-bevry)

This fork tracks upstream `dev` and carries the desktop changes from [anomalyco/opencode#76917](https://github.com/anomalyco/opencode/pull/76917) plus fork packaging. Inherited upstream code stays under its MIT licence.

## Repository layout

- `bevry-vibes/opencode-bevry` is a GitHub fork of `anomalyco/opencode`. `origin` is the fork; `upstream` is `anomalyco/opencode`.
- The fork default branch is `dev`. Daily automation merges `upstream/dev` into fork `dev` and keeps the `plugin-prototypes` PR branch current where clean.
- The companion local desktop plugin lives at `../opencode-bevry-plugin` (single merged plugin titled **Bevry's plugin for OpenCode**, internal id `simple-archive` for store continuity). Its shared logic is kept in sync with `packages/desktop/plugins`.
- GitHub Actions, issues, wiki, projects, and discussions are disabled on the fork; secret scanning, push protection, Dependabot security updates, and vulnerability alerts are enabled.

## Desktop app

`scripts/bevry-app.sh` builds **OpenCode (Bevry).app** into `~/Applications`:

- bundle id `ai.opencode.bevry`, URL scheme `opencode-bevry`
- app support/profile folder `rune-opencode.bevry` (separate from upstream `rune-opencode`)
- window/app name `OpenCode (Bevry)`
- local build defaults to the `dev-fast` profile with embedded plugins; `OPENCODE_BEVRY_PROFILE=release-thin` for a release-profile build
- updater disabled for the fork bundle, so upstream feeds cannot replace the fork app
- optional `Bevry Self-Signing` signature when the local identity exists

## Features from #76917

| Area | Fork change | Upstream readiness |
| --- | --- | --- |
| Simple Archive built-in plugin | Adds archive/restore commands, hidden-store ownership, legacy/expiry handling, and server-archived ownership refresh on reconnect. | Included in PR #76917. |
| Session Project built-in plugin | Adds **Change Project…** to session right-click menus with server project search. | Included in PR #76917. |
| Default App Open built-in plugin | Adds **Open in Default App** in the session panel tab strip using `System.OpenPath`. | Included in PR #76917. |
| Unified Hidden section | Host-hidden, plugin-owned hidden, and server-archived sessions flow into the native Hidden section instead of a second footer drawer; project hidden toggles show closed rows inline. | Included in PR #76917. |
| Native Archive action and menus | Row action, regular and pinned session menus include Archive/Unarchive and Hide in a shared order; hiding/archiving unpins the session. | Included in PR #76917. |
| Show → Icon | Persisted `showIcon` toggle (default on) controls the 16 pt project tile independently of Show → Project, keeping project names underneath. | Included in PR #76917. |
| Menu stability | Dormant built-ins expose static session-row menu items from prebuilt records. | Included in PR #76917. |

## Fork-only maintenance

- `scripts/bevry-daily-update.sh` is the daily sync entry point for this fork, `isocast-bevry`, the local plugin, and open PRs. It merges cleanly or aborts and reports conflicts, runs guardrails, pushes merged branches, rebuilds apps when app source changed, and flags local-plugin drift against the fork built-ins.
- `scripts/bevry-app.sh` is fork-only packaging and is not intended for upstream.
- Default branch `dev` follows upstream; upstream PR work stays on PR branches such as `plugin-prototypes`.
