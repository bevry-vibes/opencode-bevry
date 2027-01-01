//! Pinned sessions in the local server's shared status space.

use opencode_kit::servers::ServerKey;
use opencode_sidebar::{Change, Entries, Item, PIN};

use super::with_shared;
use crate::App;
use crate::tabs::pins::{self, PinRef};

fn pinned(s: &App, server: &ServerKey) -> Vec<PinRef> {
    pins::state(s)
        .doc
        .refs()
        .filter(|r| r.server == *server)
        .cloned()
        .collect()
}

fn refs(list: &[Item], server: &ServerKey) -> Vec<PinRef> {
    list.iter().map(|item| PinRef::new(server.clone(), item.id.as_str())).collect()
}

fn pairs(sessions: &[PinRef]) -> Vec<(&str, &str)> {
    sessions.iter().map(|session| (session.server.as_str(), session.session_id.as_str())).collect()
}

fn merge<T: Clone + PartialEq>(shared: Vec<T>, mine: &[T], kept: impl Fn(&T) -> bool) -> Vec<T> {
    let mut result = shared;
    for (at, item) in mine.iter().enumerate() {
        if result.contains(item) || !kept(item) {
            continue;
        }
        let place = |other: &T| result.iter().position(|r| r == other);
        let after = mine[..at].iter().rev().find_map(place).map(|i| i + 1);
        let before = || mine[at + 1..].iter().find_map(place);
        let index = after.or_else(before).unwrap_or(result.len());
        result.insert(index, item.clone());
    }
    result
}

fn arrange(entries: &Entries, list: &[Item], wanted: &[PinRef], now: i64) -> Vec<Change> {
    let wanted_pairs = pairs(wanted);
    opencode_sidebar::arrange(list, &wanted_pairs)
        .into_iter()
        .map(|item| PIN.put(entries, &item.id, &item.order, now))
        .collect()
}

/// The window changed its pins, which were `before`.
pub fn changed(s: &App, before: &[PinRef]) {
    let now = *s.now_ms;
    let servers = with_shared(|shared| shared.servers.keys().cloned().collect::<Vec<_>>()).unwrap_or_default();
    for server in servers {
        let before: Vec<PinRef> = before.iter().filter(|pin| pin.server == server).cloned().collect();
        let after = pinned(s, &server);
        if before == after {
            continue;
        }
        with_shared(|shared| {
            let Some(joined) = shared.servers.get(&server) else { return };
            let entries = joined.shown();
            let mut list = PIN.items(server.as_str(), &entries);
            opencode_sidebar::sort(&mut list);
            let mut changes = Vec::new();
            for pin in &before {
                if !after.contains(pin) {
                    changes.push(PIN.take_back(&entries, &pin.session_id, now));
                    list.retain(|item| item.id != pin.session_id);
                }
            }
            changes.extend(arrange(&entries, &list, &after, now));
            shared.edit(&server, changes);
        });
    }
}

/// The first time `server` is followed: local pins it doesn't know about go into the space.
pub(super) fn join(s: &App, server: &ServerKey, now: i64) {
    let mine = pinned(s, server);
    with_shared(|shared| {
        let Some(joined) = shared.servers.get(server) else { return };
        let entries = joined.shown();
        let mut list = PIN.items(server.as_str(), &entries);
        opencode_sidebar::sort(&mut list);
        let wanted = merge(refs(&list, server), &mine, |pin| !PIN.knows(&entries, &pin.session_id));
        let changes = arrange(&entries, &list, &wanted, now);
        shared.edit(server, changes);
    });
}

/// Shows the shared pins for `server` in the window. Whether anything changed.
pub(super) fn follow(s: &mut App, server: &ServerKey, entries: &Entries, _now: i64) -> bool {
    let mut list = PIN.items(server.as_str(), entries);
    opencode_sidebar::sort(&mut list);
    let shared = refs(&list, server);
    pins::follow(s, server, &shared)
}
