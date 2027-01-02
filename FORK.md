# OpenCode Bevry

**Bevry's fork for OpenCode** — a Bevry-maintained fork of [anomalyco/opencode](https://github.com/anomalyco/opencode), used for Bevry's daily OpenCode development and the **OpenCode (Bevry).app** desktop app.

Its companion plugin is [Bevry's plugin for OpenCode](https://github.com/bevry-vibes/opencode-bevry-plugin) (`bevry-vibes/opencode-bevry-plugin`), installable with `opencode plugin add github:bevry-vibes/opencode-bevry-plugin`.

## One plugin, one fork

Bevry's OpenCode customisations live in exactly two places: the fork's built-in desktop plugins and the standalone `opencode-bevry-plugin` for upstream OpenCode Desktop. Each customisation is upstreamed as an individual PR to [anomalyco/opencode](https://github.com/anomalyco/opencode), then removed from both the plugin and the fork once merged.

Current customisations, partly drafted in [anomalyco/opencode#76917](https://github.com/anomalyco/opencode/pull/76917):

- Built-in **Simple Archive**, **Session Project**, and **Default App Open** plugins (also in `opencode-bevry-plugin`).
- A single **Hidden** section for host-hidden, plugin-owned hidden, and server-archived sessions, instead of a duplicate footer drawer.
- Native **Archive**, **Unarchive/Unhide**, and **Hide** menu actions on regular and pinned session menus, with matching menu order.
- **Show → Icon** sidebar toggle, independent of **Show → Project**, so project icons can lead two-line rows with the project name underneath.
- **Group by Server** in the Sessions sidebar's List options, restored after upstream stopped offering it (upstream keeps the Server grouping code but hides the choice and reads it as None). Not possible in the standalone plugin because the GUI plugin API does not expose sidebar grouping.
- Bevry app packaging that builds and runs as **OpenCode (Bevry).app** with its own bundle id, URL scheme, profile, and bundled CLI.

## Build the desktop app

```sh
git clone https://github.com/bevry-vibes/opencode-bevry.git
cd opencode-bevry
scripts/bevry-app.sh
```

This installs `~/Applications/OpenCode (Bevry).app`. The app uses bundle id `ai.opencode.bevry`, URL scheme `opencode-bevry`, build channel `local`, and support folder `~/Library/Application Support/rune-opencode.bevry`, so it coexists with `OpenCode Dev.app` and upstream OpenCode. It bundles the matching official CLI and disables upstream app updates.

For a release-profile build, run `OPENCODE_BEVRY_PROFILE=release-thin scripts/bevry-app.sh`. The standalone plugin declares `channels = ["dev", "beta", "prod"]` so it does not load in this `local`-channel fork app and duplicate the built-ins.

## Upstream sync

- `origin` is `bevry-vibes/opencode-bevry`; `upstream` is `anomalyco/opencode`.
- `dev` is the fork's default branch. The daily automation ("Daily upstream sync, rebuild, install") fast-forwards branches from origin, merges `upstream/dev` into `dev`, updates the `plugin-prototypes` PR branch, keeps `bevry-vibes/opencode-bevry-plugin` pushed, syncs `bevry-vibes/isocast-bevry`, syncs and rebuilds the Tribler fork, checks the local plugin against the fork built-ins, rebuilds apps when app source changed, and reports conflicts instead of guessing.
- Run the same update manually with `scripts/bevry-daily-update.sh`.

See [`docs/fork-differences.md`](docs/fork-differences.md) for the technical change map and upstreaming notes. Upstream documentation remains available at [opencode.ai/docs](https://opencode.ai/docs).

## Development

Follow upstream [`AGENTS.md`](AGENTS.md) and `packages/desktop/AGENTS.md` for repository conventions. See [`docs/fork-differences.md`](docs/fork-differences.md) for fork-only rules.
