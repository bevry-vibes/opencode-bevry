# OpenCode Bevry

**Bevry's fork for OpenCode** — a Bevry-maintained fork of [anomalyco/opencode](https://github.com/anomalyco/opencode), used for Bevry's daily OpenCode development and desktop app, alongside the local plugin bundle [Bevry's plugin for OpenCode](../opencode-bevry-plugin).

The fork keeps upstream's CLI, server, and desktop architecture and adds the desktop changes developed in [anomalyco/opencode#76917](https://github.com/anomalyco/opencode/pull/76917):

- Built-in **Simple Archive**, **Session Project**, and **Default App Open** plugins.
- A single **Hidden** section for host-hidden, plugin-owned hidden, and server-archived sessions, instead of a duplicate footer drawer.
- Native **Archive**, **Unarchive/Unhide**, and **Hide** menu actions on regular and pinned session menus, with matching menu order.
- **Show → Icon** sidebar toggle, independent of **Show → Project**, so project icons can lead two-line rows with the project name underneath.
- Bevry app packaging that builds and runs as **OpenCode (Bevry).app** with its own bundle id, URL scheme, and profile.

## Build the desktop app

```sh
git clone https://github.com/bevry-vibes/opencode-bevry.git
cd opencode-bevry
scripts/bevry-app.sh
```

This installs `~/Applications/OpenCode (Bevry).app`. The app uses bundle id `ai.opencode.bevry`, URL scheme `opencode-bevry`, and support folder `~/Library/Application Support/rune-opencode.bevry`, so it coexists with `OpenCode Dev.app` and upstream OpenCode.

For a release-profile build, run `OPENCODE_BEVRY_PROFILE=release-thin scripts/bevry-app.sh`.

## Upstream sync

- `origin` is `bevry-vibes/opencode-bevry`; `upstream` is `anomalyco/opencode`.
- `dev` is the fork's default branch. The daily automation merges `upstream/dev` into `dev`, keeps PR branches and `bevry-vibes/isocast-bevry` current, checks the local plugin against the fork built-ins, rebuilds apps when app source changed, and reports conflicts instead of guessing.
- Run the same update manually with `scripts/bevry-daily-update.sh`.

See [`docs/fork-differences.md`](docs/fork-differences.md) for the technical change map and upstreaming notes. Upstream documentation remains available at [opencode.ai/docs](https://opencode.ai/docs).

## Development

Follow upstream [`AGENTS.md`](AGENTS.md) and `packages/desktop/AGENTS.md` for repository conventions. See [`docs/fork-differences.md`](docs/fork-differences.md) for fork-only rules.
