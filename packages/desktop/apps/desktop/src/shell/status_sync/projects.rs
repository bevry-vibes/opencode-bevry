//! Closed projects in the local server's shared status space.

use opencode_kit::servers::ServerKey;
use opencode_sidebar::{Entries, PROJECT_CLOSED};

use super::with_shared;
use crate::App;
use crate::servers::runtime;

fn stored_closed(s: &App, server: &ServerKey) -> Vec<String> {
    let _ = s;
    let Some(v) = crate::storage::json("opencode.global.dat", "server") else { return Vec::new() };
    let scope = server.scope().to_string();
    v["closedProjectIDs"]
        .get(&scope)
        .and_then(serde_json::Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|x| x.as_str().map(str::to_owned))
        .collect()
}

/// Projects of the active local server were closed or reopened. `before` were closed.
pub fn closed(s: &App, before: &[String]) {
    let server = runtime::active(s);
    let now = *s.now_ms;
    let after = s.project_state.closed.to_vec();
    with_shared(|shared| {
        let Some(joined) = shared.servers.get(server) else { return };
        let entries = joined.shown();
        let mut changes = Vec::new();
        for id in before.iter().filter(|id| !after.contains(id)) {
            changes.push(PROJECT_CLOSED.take_back(&entries, id, now));
        }
        for id in after.iter().filter(|id| !before.contains(id)) {
            changes.push(PROJECT_CLOSED.set(&entries, id, now));
        }
        shared.edit(server, changes);
    });
}

/// The first time `server` is followed: locally closed projects it doesn't know about go in.
pub(super) fn join(s: &App, server: &ServerKey, now: i64) {
    let mut own = stored_closed(s, server);
    let current = if *runtime::active(s) == *server {
        s.project_state.closed.to_vec()
    } else {
        s.checkout.with_parked_nav(server, |_, closed, _, _, _| closed.to_vec()).unwrap_or_default()
    };
    for id in current {
        if !own.contains(&id) {
            own.push(id);
        }
    }
    with_shared(|shared| {
        let Some(joined) = shared.servers.get(server) else { return };
        let entries = joined.shown();
        let changes: Vec<_> = own
            .into_iter()
            .filter(|id| !PROJECT_CLOSED.knows(&entries, id))
            .map(|id| PROJECT_CLOSED.set(&entries, &id, now))
            .collect();
        shared.edit(server, changes);
    });
}

/// Applies the shared closed projects to `server`. Whether anything changed.
pub(super) fn follow(s: &mut App, server: &ServerKey, entries: &Entries, _now: i64) -> bool {
    let mut ids: Vec<String> = PROJECT_CLOSED
        .items(server.as_str(), entries)
        .into_iter()
        .map(|item| item.id)
        .collect();
    ids.sort();
    if *runtime::active(s) == *server {
        return opencode_feature_projects::set_closed_projects(s, &ids);
    }
    runtime::with_server(s, server, |s| opencode_feature_projects::set_closed_projects(s, &ids)).unwrap_or(false)
}
