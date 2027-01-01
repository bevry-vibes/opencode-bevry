//! Muted sessions in the local server's shared status space.

use opencode_kit::servers::ServerKey;
use opencode_sidebar::{Entries, MUTE};

use super::with_shared;
use crate::App;
use crate::session_menu::preferences;

/// Session `(server, id)` was muted or unmuted locally.
pub fn changed(s: &App, server: &ServerKey, id: &str) {
    let now = *s.now_ms;
    let local = preferences::muted(server, id);
    with_shared(|shared| {
        let Some(joined) = shared.servers.get(server) else { return };
        let entries = joined.shown();
        let shared_muted = opencode_sidebar::mutes(&entries).contains(id);
        if shared_muted == local {
            return;
        }
        let change = if local {
            MUTE.set(&entries, id, now)
        } else {
            MUTE.take_back(&entries, id, now)
        };
        shared.edit(server, vec![change]);
    });
}

/// The first time `server` is followed: local mutes it doesn't know about go in.
pub(super) fn join(_s: &App, server: &ServerKey, now: i64) {
    let own = preferences::mutes(server);
    with_shared(|shared| {
        let Some(joined) = shared.servers.get(server) else { return };
        let entries = joined.shown();
        let changes: Vec<_> = own
            .into_iter()
            .filter(|id| !MUTE.knows(&entries, id))
            .map(|id| MUTE.set(&entries, &id, now))
            .collect();
        shared.edit(server, changes);
    });
}

/// Applies what the shared status space mutes. Whether anything changed.
pub(super) fn follow(s: &mut App, server: &ServerKey, entries: &Entries, _now: i64) -> bool {
    let shared = opencode_sidebar::mutes(entries);
    preferences::mutes_landed(s, server, &shared)
}
