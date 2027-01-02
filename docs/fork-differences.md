# Fork differences and upstreaming map

Status: 2026-12-31 · fork of [anomalyco/opencode](https://github.com/anomalyco/opencode) · fork repo [bevry-vibes/opencode-bevry](https://github.com/bevry-vibes/opencode-bevry) · plugin repo [bevry-vibes/opencode-bevry-plugin](https://github.com/bevry-vibes/opencode-bevry-plugin)

This fork tracks upstream `dev` and carries Bevry's OpenCode customisations plus fork packaging. Inherited upstream code stays under its MIT licence.

## One plugin, one fork

Bevry's OpenCode customisations live in exactly two places: this fork's built-in desktop plugins and the standalone [Bevry's plugin for OpenCode](https://github.com/bevry-vibes/opencode-bevry-plugin) (`opencode-bevry-plugin`). Each customisation is upstreamed to [anomalyco/opencode](https://github.com/anomalyco/opencode) as an individual PR and removed from both the plugin and the fork once merged. Naming matches the other Bevry forks: `opencode-bevry` for the fork, `opencode-bevry-plugin` for its plugin (like `isocast-bevry`).

## Repository layout

- `bevry-vibes/opencode-bevry` is a GitHub fork of `anomalyco/opencode`. `origin` is the fork; `upstream` is `anomalyco/opencode`.
- The fork default branch is `dev`. Daily automation merges `upstream/dev` into fork `dev` and keeps the `plugin-prototypes` PR branch current where clean.
- The companion plugin lives at `../opencode-bevry-plugin` and at [bevry-vibes/opencode-bevry-plugin](https://github.com/bevry-vibes/opencode-bevry-plugin). Its plugin id is `opencode-bevry-plugin`; shared logic is kept in sync with `packages/desktop/plugins`.
- The plugin declares `channels = ["dev", "beta", "prod"]` and excludes `local`. This fork app builds on the `local` channel (bundle id `ai.opencode.bevry`) and embeds the same features as built-ins, so the standalone plugin never duplicates them there. On upstream OpenCode Desktop channels the plugin loads, and it can also be installed as a package with `opencode plugin add github:bevry-vibes/opencode-bevry-plugin`.
- GitHub Actions, issues, wiki, projects, and discussions are disabled on the fork; secret scanning, push protection, Dependabot security updates, and vulnerability alerts are enabled.

## Desktop app

`scripts/bevry-app.sh` builds **OpenCode (Bevry).app** into `~/Applications`:

- bundle id `ai.opencode.bevry`, URL scheme `opencode-bevry`, build channel `local`
- app support/profile folder `rune-opencode.bevry` (separate from upstream `rune-opencode`)
- window/app name `OpenCode (Bevry)`
- local build defaults to the `dev-fast` profile with embedded plugins; `OPENCODE_BEVRY_PROFILE=release-thin` for a release-profile build
- bundles the official `opencode-cli` (via `fetch-cli.mjs`) so the app is standalone
- updater disabled for the fork bundle, so upstream feeds cannot replace the fork app
- `Bevry Self-Signing` signature (falls back to ad-hoc when the local identity is absent)

## Features from #76917

| Area | Fork change | Upstream readiness |
| --- | --- | --- |
| Simple Archive built-in plugin | Adds archive/restore commands, hidden-store ownership, legacy/expiry handling, and server-archived ownership refresh on reconnect. | Included in PR #76917. |
| Session Project built-in plugin | Adds **Change Project…** to session right-click menus with server project search, plus **Add project…** to pick an unlisted directory (the folder picker starts at the session's directory on same-machine servers). | Included in PR #76917. |
| Default App Open built-in plugin | Adds **Open in Default App** in the session panel tab strip using `System.OpenPath`. | Included in PR #76917. |
| Unified Hidden section | Host-hidden, plugin-owned hidden, and server-archived sessions flow into the native Hidden section instead of a second footer drawer; project hidden toggles show closed rows inline. | Included in PR #76917. |
| Native Archive action and menus | Row action, regular and pinned session menus include Archive/Unarchive and Hide in a shared order; hiding/archiving unpins the session. | Included in PR #76917. |
| Show → Icon | Persisted `showIcon` toggle (default on) controls the 16 pt project tile independently of Show → Project, keeping project names underneath. | Included in PR #76917. |
| Menu stability | Dormant built-ins expose static session-row menu items from prebuilt records. | Included in PR #76917. |
| Group by Server | Restores the Server choice in the Sessions sidebar's Group by menu and applies it (one collapsible section per server) instead of reading it as None. Upstream keeps the Server branch in `navigation/view_model.rs` but no longer offers or applies it. | Not upstreamed; GUI plugin API cannot change sidebar grouping. |
| Cross-client local session statuses | Pins, hidden sessions, mutes and closed projects sync across Rune clients of the app's own local server through the timestamped `sidebar` space; the latest timestamp wins and stale echoes are repaired. Archived sessions already sync through server state. Other servers keep local state. | Not upstreamed; related to open PRs #75502 and #75509. |

## Fork-only maintenance

- Daily upkeep runs `../update-automation/update.sh` through the single "Daily upstream sync, rebuild, install" OpenCode automation. It discovers every `~/Projects/vibes` repository with `origin` and `upstream` remotes (plus `opencode-bevry-plugin`), skips dirty worktrees, merges origin and upstream, resolves conflicts with an OpenCode session, updates open fork PR branches, and rebuilds/reinstalls actively installed apps. `scripts/bevry-daily-update.sh` remains the manual fork-specific sync entry point for this fork, `isocast-bevry`, `opencode-bevry-plugin`, open PRs, and the Tribler fork; it runs guardrails, rebuilds apps when app source changed, and flags plugin drift against the fork built-ins.
- `scripts/bevry-app.sh` is fork-only packaging and is not intended for upstream.
- Default branch `dev` follows upstream; upstream PR work stays on PR branches such as `plugin-prototypes`. When a customisation lands upstream, remove it from `packages/desktop/plugins` and from the plugin repo in the same sweep.
