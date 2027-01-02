#!/usr/bin/env bash
# Daily upstream sync, rebuild, and install for Bevry's OpenCode fork, Isocast fork,
# opencode-bevry-plugin, open PRs, and the Tribler fork.
# Run manually or via the "Daily upstream sync, rebuild, install" OpenCode automation.
# It fast-forwards branches from origin, fetches upstream, merges cleanly or aborts
# conflicts, runs checks, pushes merged branches, rebuilds/installs fork apps when
# source changed, syncs and builds/installs the Tribler fork, syncs and checks
# opencode-bevry-plugin against the fork built-ins, and prints a summary.
# Exit status is non-zero when a sync, check, build, or PR issue needs attention.
# If the local plugin has been updated to match changed fork built-ins, run with
# --mark-plugin-synced to refresh the recorded fingerprints.
set -o pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:/Users/balupton/.cargo/bin:/Users/balupton/.nvm/versions/node/v24.13.1/bin:$HOME/.local/bin:$PATH"
export GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes -o ConnectTimeout=20}"

ROOT="${BEVRY_PROJECTS_ROOT:-/Users/balupton/Projects/vibes}"
OPENCODE="$ROOT/opencode-bevry"
ISOCAST="$ROOT/isocast-bevry"
TRIBLER="$ROOT/tribler"
PLUGIN="$ROOT/opencode-bevry-plugin"
PLUGIN_LINK="$HOME/Library/Application Support/rune-opencode/plugins/opencode-bevry-plugin"
STATE="${OPENCODE_BEVRY_STATE:-$HOME/Library/Caches/opencode-bevry}"
LOGS="${OPENCODE_BEVRY_LOGS:-$HOME/Library/Logs/opencode-bevry}"
mkdir -p "$STATE" "$LOGS"
LOG_FILE="$LOGS/daily-$(date +%Y-%m-%d).log"
exec > >(tee -a "$LOG_FILE") 2>&1

PROBLEMS=()
WARNINGS=()
MARK_PLUGIN_SYNCED=0
for arg in "$@"; do
  case "$arg" in
    --mark-plugin-synced) MARK_PLUGIN_SYNCED=1 ;;
  esac
done

ok() { printf 'ok: %s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*"; WARNINGS+=("$*"); }
problem() { printf 'PROBLEM: %s\n' "$*"; PROBLEMS+=("$*"); }

repo_clean() { [ -z "$(git -C "$1" status --porcelain 2>/dev/null)" ]; }
current_branch() { git -C "$1" symbolic-ref --short HEAD 2>/dev/null || true; }

# Merge an upstream ref into a branch, switching to it only when the worktree
# is clean. Fast-forwards local branch refs that only lag origin first, so
# commits pushed elsewhere are kept before the upstream merge. Returns 0 when
# already up to date, 10 when it merged, 2 on failure.
merge_upstream() {
  local repo="$1" label="$2" branch="$3" upstream="$4"
  shift 4
  local cur ref
  cur=$(current_branch "$repo")
  if [ "$cur" != "$branch" ]; then
    if ! repo_clean "$repo"; then
      problem "$label: dirty worktree on $cur; left unchanged"
      return 2
    fi
    if ! git -C "$repo" switch "$branch" >/dev/null 2>&1; then
      problem "$label: could not switch to $branch"
      return 2
    fi
  fi
  if ! repo_clean "$repo"; then
    problem "$label: dirty worktree on $branch; skipped sync"
    return 2
  fi
  for ref in "$@"; do
    git -C "$repo" rev-parse --verify --quiet "$ref^{commit}" >/dev/null || continue
    if git -C "$repo" merge-base --is-ancestor "$branch" "$ref" 2>/dev/null; then
      if [ "$(git -C "$repo" rev-parse "$branch")" != "$(git -C "$repo" rev-parse "$ref")" ]; then
        if git -C "$repo" merge --ff-only "$ref" >/dev/null 2>&1; then
          ok "$label: fast-forwarded $branch to $ref"
        else
          problem "$label: could not fast-forward $branch to $ref"
          return 2
        fi
      fi
    elif ! git -C "$repo" merge-base --is-ancestor "$ref" "$branch" 2>/dev/null; then
      problem "$label: $branch diverged from $ref; resolve manually"
      return 2
    fi
  done
  if ! git -C "$repo" rev-parse --verify --quiet "$upstream^{commit}" >/dev/null; then
    problem "$label: missing upstream ref $upstream"
    return 2
  fi
  if git -C "$repo" merge-base --is-ancestor "$upstream" "$branch" 2>/dev/null; then
    ok "$label: $branch already contains $upstream"
    return 0
  fi
  local before after
  before=$(git -C "$repo" rev-parse --short=12 HEAD)
  if git -C "$repo" merge --no-edit --no-gpg-sign "$upstream" >/dev/null 2>&1; then
    after=$(git -C "$repo" rev-parse --short=12 HEAD)
    ok "$label: merged $upstream into $branch ($before -> $after)"
    return 10
  fi
  local files
  files=$(git -C "$repo" diff --name-only --diff-filter=U | tr '\n' ' ')
  git -C "$repo" merge --abort >/dev/null 2>&1 || true
  problem "$label: merge conflict merging $upstream into $branch (${files:-unknown files}); aborted"
  return 2
}

run_guardrails() {
  local repo="$1" label="$2" name="$3"
  if (cd "$repo" && bash packages/desktop/scripts/guardrails.sh) >"$LOGS/$name.log" 2>&1; then
    ok "$label: guardrails passed"
    return 0
  fi
  problem "$label: guardrails failed (see $LOGS/$name.log)"
  return 1
}

sync_opencode() {
  echo
  echo "-- opencode-bevry --"
  if [ ! -d "$OPENCODE/.git" ]; then
    problem "opencode-bevry: repository missing at $OPENCODE"
    return
  fi
  git -C "$OPENCODE" fetch --prune --quiet upstream || problem "opencode-bevry: fetch upstream failed"
  git -C "$OPENCODE" fetch --prune --quiet origin || problem "opencode-bevry: fetch origin failed"

  local rc=0
  merge_upstream "$OPENCODE" "opencode-bevry" dev upstream/dev origin/dev || rc=$?
  if [ "$rc" -ne 2 ]; then
    if run_guardrails "$OPENCODE" "opencode-bevry" "guardrails-opencode"; then
      local ahead
      ahead=$(git -C "$OPENCODE" rev-list --count origin/dev..dev 2>/dev/null || echo 0)
      if [ "$ahead" -gt 0 ]; then
        if git -C "$OPENCODE" push origin dev >/dev/null 2>&1; then
          ok "opencode-bevry: pushed origin/dev ($ahead commit(s))"
        else
          problem "opencode-bevry: push origin/dev failed"
        fi
      else
        ok "opencode-bevry: origin/dev is up to date"
      fi
    fi
  fi

  local pr_rc=0
  merge_upstream "$OPENCODE" "opencode-bevry PR #76917" plugin-prototypes upstream/dev balupton/plugin-prototypes origin/plugin-prototypes || pr_rc=$?
  if [ "$pr_rc" -ne 2 ]; then
    if run_guardrails "$OPENCODE" "opencode-bevry PR #76917" "guardrails-opencode-pr"; then
      local pr_head balupton_head origin_head
      pr_head=$(git -C "$OPENCODE" rev-parse HEAD)
      balupton_head=$(git -C "$OPENCODE" rev-parse --verify --quiet balupton/plugin-prototypes 2>/dev/null || true)
      origin_head=$(git -C "$OPENCODE" rev-parse --verify --quiet origin/plugin-prototypes 2>/dev/null || true)
      if [ "$pr_head" != "$balupton_head" ]; then
        if git -C "$OPENCODE" push balupton plugin-prototypes >/dev/null 2>&1; then
          ok "opencode-bevry: pushed balupton/plugin-prototypes (PR #76917)"
        else
          problem "opencode-bevry: push balupton plugin-prototypes failed"
        fi
      else
        ok "opencode-bevry: PR #76917 branch is current"
      fi
      if [ "$pr_head" != "$origin_head" ]; then
        if git -C "$OPENCODE" push origin plugin-prototypes >/dev/null 2>&1; then
          ok "opencode-bevry: pushed origin/plugin-prototypes"
        else
          problem "opencode-bevry: push origin plugin-prototypes failed"
        fi
      fi
    fi
  fi

  if repo_clean "$OPENCODE" && [ "$(current_branch "$OPENCODE")" != "dev" ]; then
    git -C "$OPENCODE" switch dev >/dev/null 2>&1 || warn "opencode-bevry: could not switch back to dev"
  fi

  if command -v gh >/dev/null 2>&1; then
    local pr_json mergeable
    pr_json=$(gh pr view 76917 -R anomalyco/opencode --json mergeable,mergeStateStatus,headRefOid,state 2>/dev/null || true)
    if [ -n "$pr_json" ]; then
      mergeable=$(printf '%s' "$pr_json" | python3 -c 'import json,sys
try:
    d=json.load(sys.stdin); print(d.get("mergeable",""))
except Exception:
    print("")' 2>/dev/null)
      case "$mergeable" in
        MERGEABLE) ok "PR #76917 is MERGEABLE" ;;
        CONFLICTING) problem "PR #76917 is CONFLICTING" ;;
        *) warn "PR #76917 mergeability: ${mergeable:-unknown}" ;;
      esac
    else
      warn "PR #76917 status unavailable from gh"
    fi
  else
    warn "gh not found; skipped PR #76917 status"
  fi

  if [ "$rc" -ne 2 ]; then
    maybe_build_opencode_app
  else
    warn "opencode-bevry: skipped app build because dev sync failed"
  fi
}

maybe_build_opencode_app() {
  local app="$HOME/Applications/OpenCode (Bevry).app"
  local last head build=0 changes
  last=$(cat "$STATE/opencode-built.commit" 2>/dev/null || true)
  head=$(git -C "$OPENCODE" rev-parse HEAD 2>/dev/null || true)
  [ -n "$head" ] || return
  if [ ! -d "$app" ]; then
    warn "OpenCode (Bevry).app missing at $app; rebuilding"
    build=1
  elif [ -z "$last" ]; then
    build=1
  elif [ "$last" != "$head" ]; then
    changes=$(git -C "$OPENCODE" diff --name-only "$last" "$head" -- packages/desktop scripts/bevry-app.sh 2>/dev/null || echo unknown)
    if [ -n "$changes" ]; then
      build=1
    fi
  fi
  if [ "$build" = 1 ]; then
    echo "building OpenCode (Bevry).app for $head ..."
    if (cd "$OPENCODE" && scripts/bevry-app.sh) > "$LOGS/opencode-bevry-build.log" 2>&1; then
      printf '%s\n' "$head" > "$STATE/opencode-built.commit"
      ok "OpenCode (Bevry).app: built and installed ($head)"
    else
      problem "OpenCode (Bevry).app: build failed (see $LOGS/opencode-bevry-build.log; $(tail -1 "$LOGS/opencode-bevry-build.log" 2>/dev/null))"
    fi
  elif [ -n "$last" ] && [ "$last" != "$head" ]; then
    printf '%s\n' "$head" > "$STATE/opencode-built.commit"
    ok "OpenCode (Bevry).app: no app source changes since $last; marker updated to $head"
  else
    ok "OpenCode (Bevry).app is current ($head)"
  fi
}

sync_isocast() {
  echo
  echo "-- isocast-bevry --"
  if [ ! -d "$ISOCAST/.git" ]; then
    problem "isocast-bevry: repository missing at $ISOCAST"
    return
  fi
  git -C "$ISOCAST" fetch --prune --quiet upstream || problem "isocast-bevry: fetch upstream failed"
  git -C "$ISOCAST" fetch --prune --quiet origin || problem "isocast-bevry: fetch origin failed"

  local rc=0
  merge_upstream "$ISOCAST" "isocast-bevry" main upstream/main origin/main || rc=$?
  if [ "$rc" -ne 2 ]; then
    local ahead
    ahead=$(git -C "$ISOCAST" rev-list --count origin/main..main 2>/dev/null || echo 0)
    if [ "$ahead" -gt 0 ]; then
      if git -C "$ISOCAST" push origin main >/dev/null 2>&1; then
        ok "isocast-bevry: pushed origin/main ($ahead commit(s))"
      else
        problem "isocast-bevry: push origin/main failed"
      fi
    else
      ok "isocast-bevry: origin/main is up to date"
    fi
  fi
  if [ "$rc" -ne 2 ]; then
    maybe_build_isocast_app
  else
    warn "isocast-bevry: skipped app build because main sync failed"
  fi
}

maybe_build_isocast_app() {
  local app="$HOME/Applications/Isocast (Bevry).app"
  local last head build=0 changes
  last=$(cat "$STATE/isocast-built.commit" 2>/dev/null || true)
  head=$(git -C "$ISOCAST" rev-parse HEAD 2>/dev/null || true)
  [ -n "$head" ] || return
  if [ ! -d "$app" ]; then
    warn "Isocast (Bevry).app missing at $app; rebuilding"
    build=1
  elif [ -z "$last" ]; then
    build=1
  elif [ "$last" != "$head" ]; then
    changes=$(git -C "$ISOCAST" diff --name-only "$last" "$head" -- crates Cargo.toml Cargo.lock scripts/bevry-app.sh scripts/release.sh 2>/dev/null || echo unknown)
    if [ -n "$changes" ]; then
      build=1
    fi
  fi
  if [ "$build" = 1 ]; then
    echo "building Isocast (Bevry).app for $head ..."
    if (cd "$ISOCAST" && scripts/bevry-app.sh) > "$LOGS/isocast-bevry-build.log" 2>&1; then
      printf '%s\n' "$head" > "$STATE/isocast-built.commit"
      ok "Isocast (Bevry).app: built and installed ($head)"
    else
      problem "Isocast (Bevry).app: build failed (see $LOGS/isocast-bevry-build.log; $(tail -1 "$LOGS/isocast-bevry-build.log" 2>/dev/null))"
    fi
  elif [ -n "$last" ] && [ "$last" != "$head" ]; then
    printf '%s\n' "$head" > "$STATE/isocast-built.commit"
    ok "Isocast (Bevry).app: no app source changes since $last; marker updated to $head"
  else
    ok "Isocast (Bevry).app is current ($head)"
  fi
}

sync_plugin_repo() {
  echo
  echo "-- opencode-bevry-plugin repo --"
  if [ ! -d "$PLUGIN/.git" ]; then
    warn "local plugin is not a git repository at $PLUGIN"
    return
  fi
  if ! git -C "$PLUGIN" fetch --prune --quiet origin; then
    problem "opencode-bevry-plugin: fetch origin failed"
    return
  fi
  local cur ahead behind
  cur=$(current_branch "$PLUGIN")
  if [ -n "$(git -C "$PLUGIN" status --porcelain 2>/dev/null)" ]; then
    warn "opencode-bevry-plugin: uncommitted changes in $PLUGIN; skipped repo sync"
    return
  fi
  if [ "$cur" != "main" ]; then
    warn "opencode-bevry-plugin: on branch ${cur:-detached} (expected main); skipped repo sync"
    return
  fi
  ahead=$(git -C "$PLUGIN" rev-list --count origin/main..main 2>/dev/null || echo 0)
  behind=$(git -C "$PLUGIN" rev-list --count main..origin/main 2>/dev/null || echo 0)
  if [ "$ahead" -gt 0 ] && [ "$behind" -gt 0 ]; then
    problem "opencode-bevry-plugin: diverged from origin/main (ahead $ahead, behind $behind); resolve manually"
  elif [ "$behind" -gt 0 ]; then
    if git -C "$PLUGIN" merge --ff-only origin/main >/dev/null 2>&1; then
      ok "opencode-bevry-plugin: fast-forwarded origin/main ($behind commit(s))"
    else
      problem "opencode-bevry-plugin: behind origin/main by $behind and could not fast-forward"
    fi
  elif [ "$ahead" -gt 0 ]; then
    if git -C "$PLUGIN" push origin main >/dev/null 2>&1; then
      ok "opencode-bevry-plugin: pushed origin/main ($ahead commit(s))"
    else
      problem "opencode-bevry-plugin: push origin/main failed"
    fi
  else
    ok "opencode-bevry-plugin: repo is up to date"
  fi
}

check_local_plugin() {
  echo
  echo "-- opencode-bevry-plugin --"
  if [ ! -d "$PLUGIN" ]; then
    problem "local plugin missing at $PLUGIN"
    return
  fi

  local plugin_id
  plugin_id=$(sed -n 's/^id *= *"\([^"]*\)".*/\1/p' "$PLUGIN/plugin.toml" 2>/dev/null | head -1)
  if [ "$plugin_id" = "opencode-bevry-plugin" ]; then
    ok "local plugin id is opencode-bevry-plugin"
  else
    problem "local plugin id is '${plugin_id:-missing}' (expected opencode-bevry-plugin)"
  fi

  if [ -e "$PLUGIN_LINK" ] || [ -L "$PLUGIN_LINK" ]; then
    warn "old folder plugin entry exists at $PLUGIN_LINK; package install via opencode plugin add is canonical and a folder copy causes duplicate Settings entries"
  else
    ok "local plugin folder install is absent (package install is canonical)"
  fi
  if grep -qs 'github:bevry-vibes/opencode-bevry-plugin' "$HOME/.config/opencode/opencode.jsonc" "$HOME/.config/opencode/opencode.json"; then
    ok "opencode-bevry-plugin is in the global OpenCode config"
  else
    warn "opencode-bevry-plugin is not in the global OpenCode config; install it with: opencode plugin add github:bevry-vibes/opencode-bevry-plugin"
  fi

  local types="$OPENCODE/packages/desktop/plugins"
  if command -v tsc >/dev/null 2>&1 && [ -f "$types/tsconfig.json" ] && [ -f "$types/opencode.d.ts" ]; then
    local tmp
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/opencode-bevry-plugin-check.XXXXXX")
    cp "$PLUGIN/init.ts" "$tmp/init.ts"
    cp "$types/tsconfig.json" "$tmp/tsconfig.json"
    cp "$types/opencode.d.ts" "$tmp/opencode.d.ts"
    cp -R "$types/types" "$tmp/types"
    if (cd "$tmp" && tsc -p tsconfig.json --noEmit) > "$LOGS/plugin-tsc.log" 2>&1; then
      ok "local plugin typechecks against fork plugin types"
    else
      problem "local plugin typecheck failed (see $LOGS/plugin-tsc.log)"
    fi
    rm -rf "$tmp"
  else
    warn "tsc or fork plugin types unavailable; skipped local plugin typecheck"
  fi

  local builtin_hash local_hash saved_builtin saved_local
  builtin_hash=$(shasum -a 256     "$types/simple-archive/init.js" "$types/simple-archive/plugin.toml"     "$types/session-project/init.js" "$types/session-project/plugin.toml"     "$types/default-open/init.js" "$types/default-open/plugin.toml" | shasum -a 256 | awk '{print $1}')
  local_hash=$(shasum -a 256 "$PLUGIN/init.ts" "$PLUGIN/plugin.toml" | shasum -a 256 | awk '{print $1}')
  saved_builtin=$(cat "$STATE/plugin-builtins.sha256" 2>/dev/null || true)
  saved_local=$(cat "$STATE/plugin-local.sha256" 2>/dev/null || true)

  if [ "$MARK_PLUGIN_SYNCED" = 1 ] || [ -z "$saved_builtin" ]; then
    printf '%s\n' "$builtin_hash" > "$STATE/plugin-builtins.sha256"
    printf '%s\n' "$local_hash" > "$STATE/plugin-local.sha256"
    ok "local plugin sync fingerprints recorded"
  elif [ "$builtin_hash" != "$saved_builtin" ]; then
    if [ "$local_hash" != "$saved_local" ]; then
      printf '%s\n' "$builtin_hash" > "$STATE/plugin-builtins.sha256"
      printf '%s\n' "$local_hash" > "$STATE/plugin-local.sha256"
      ok "fork built-ins and local plugin both changed; refreshed sync fingerprints"
    else
      problem "fork built-in plugins changed since local plugin sync (${saved_builtin:0:12} -> ${builtin_hash:0:12}); update $PLUGIN, then rerun with --mark-plugin-synced"
    fi
  elif [ "$local_hash" != "$saved_local" ]; then
    printf '%s\n' "$local_hash" > "$STATE/plugin-local.sha256"
    ok "local plugin changed; refreshed sync fingerprint"
  else
    ok "local plugin matches recorded fork built-in baseline"
  fi
}

sync_tribler() {
  echo
  echo "-- tribler --"
  if [ ! -d "$TRIBLER/.git" ]; then
    problem "tribler: repository missing at $TRIBLER"
    return
  fi
  if ! repo_clean "$TRIBLER"; then
    problem "tribler: dirty worktree; skipped sync, rebuild, and install"
    return
  fi
  local rc=0
  /bin/bash "$TRIBLER/scripts/daily_update_build_install.sh" || rc=$?
  if [ "$rc" -eq 0 ]; then
    ok "tribler: synced, rebuilt, and installed when changed"
  else
    problem "tribler: sync, rebuild, or install failed (exit $rc)"
  fi
}

echo "== Daily upstream sync, rebuild, install — $(date '+%Y-%m-%d %H:%M:%S %Z') =="

# Only run when every local worktree is clean; otherwise make no changes at all.
DIRTY=()
for pair in "opencode-bevry|$OPENCODE" "opencode-bevry-plugin|$PLUGIN" "isocast-bevry|$ISOCAST"; do
  label="${pair%%|*}"
  repo="${pair#*|}"
  if [ ! -d "$repo/.git" ]; then
    problem "$label: repository missing at $repo"
    continue
  fi
  status=$(git -C "$repo" status --porcelain 2>/dev/null)
  if [ -n "$status" ]; then
    DIRTY+=("$label")
    echo "dirty: $label"
    printf '%s\n' "$status" | sed 's/^/  /'
  fi
done
if [ "${#DIRTY[@]}" -gt 0 ]; then
  echo "SKIPPED: local changes present in ${DIRTY[*]}; no updates performed."
  if [ "${#PROBLEMS[@]}" -gt 0 ]; then exit 1; fi
  exit 0
fi
if [ "${#PROBLEMS[@]}" -gt 0 ]; then
  for p in "${PROBLEMS[@]}"; do printf '  - %s\n' "$p"; done
  exit 1
fi

sync_opencode
sync_isocast
sync_plugin_repo
check_local_plugin
sync_tribler

echo
echo "== Summary =="
if [ "${#PROBLEMS[@]}" -gt 0 ]; then
  printf 'problems: %d\n' "${#PROBLEMS[@]}"
  for p in "${PROBLEMS[@]}"; do printf '  - %s\n' "$p"; done
else
  echo "all good"
fi
if [ "${#WARNINGS[@]}" -gt 0 ]; then
  printf 'warnings: %d\n' "${#WARNINGS[@]}"
  for w in "${WARNINGS[@]}"; do printf '  - %s\n' "$w"; done
fi
if [ "${#PROBLEMS[@]}" -gt 0 ]; then
  exit 1
fi
exit 0
