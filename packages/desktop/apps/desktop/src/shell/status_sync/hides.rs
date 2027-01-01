//! Hidden sessions in the local server's shared status space.

use opencode_kit::servers::ServerKey;
use opencode_sidebar::Entries;

use super::with_shared;
use crate::App;
use crate::session_menu::preferences;

/// Session `(server, id)` was hidden or shown locally.
pub fn changed(s: &mut App, server: &ServerKey, id: &str) {
    let now = *s.now_ms;
    let mut local = preferences::hides(server);
    local.retain(|_, hide| !hide.ran_out(now));
    let hide = local.get(id).copied();
    with_shared(|shared| {
        let Some(joined) = shared.servers.get(server) else { return };
        let entries = joined.shown();
        let shared_hide = opencode_sidebar::hides(&entries, now).get(id).copied();
        if shared_hide == hide {
            return;
        }
        let change = match hide {
            Some(hide) => opencode_sidebar::hide(&entries, id, hide, now),
            None => opencode_sidebar::unhide(&entries, id, now),
        };
        shared.edit(server, vec![change]);
    });
}

/// The first time `server` is followed: local hidden sessions it doesn't know about go in.
pub(super) fn join(_s: &App, server: &ServerKey, now: i64) {
    let mut own = preferences::hides(server);
    own.retain(|_, hide| !hide.ran_out(now));
    with_shared(|shared| {
        let Some(joined) = shared.servers.get(server) else { return };
        let entries = joined.shown();
        let changes: Vec<_> = own
            .into_iter()
            .filter(|(id, _)| !opencode_sidebar::knows_hide(&entries, id))
            .map(|(id, hide)| opencode_sidebar::hide(&entries, &id, hide, now))
            .collect();
        shared.edit(server, changes);
    });
}

/// Hides what the shared status space hides. Whether anything changed.
pub(super) fn follow(s: &mut App, server: &ServerKey, entries: &Entries, now: i64) -> bool {
    let shared = opencode_sidebar::hides(entries, now);
    preferences::hides_landed(s, server, &shared)
}
