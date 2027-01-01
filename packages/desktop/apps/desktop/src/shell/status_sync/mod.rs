//! Cross-client session status sync for the app's own local OpenCode server.
//!
//! Pins, hidden sessions, mutes and closed projects are stored as timestamped facts in the
//! server's `sidebar` space (`opencode-sidebar` holds the format). The newest `at` wins; the
//! space's revision stream keeps every client current, and each fact's timestamp lets a client
//! tell a stale echo or race from a newer edit. Archived sessions already sync through the
//! server's own session state. Other servers keep their local state.
//!
//! Local state in `opencode.global.dat` remains the app's copy: edits show at once, are queued
//! until the server has them, and survive restarts. The first time the local server is followed,
//! existing local statuses that the shared space does not know yet are added to it.

#![forbid(unsafe_code)]

mod hides;
mod mutes;
mod pins;
mod projects;

use std::cell::RefCell;
use std::collections::BTreeMap;
use std::rc::{Rc, Weak};

use opencode_kernel::{Feature, KernelBuilder, Slot};
use opencode_kit::client::{Space, SpaceCopy, SpaceWritten};
use opencode_kit::servers::ServerKey;
use opencode_sidebar::{Change, Entries, SPACE};
use serde::{Deserialize, Serialize};

use crate::App;
use crate::servers::runtime;
use crate::windows::peer::ServerPeer;

pub use pins::changed as pins_changed;
pub use projects::closed as projects_closed;

const GLOBAL: &str = "opencode.global.dat";
/// Each followed server's last accepted space copy and edits not yet acknowledged.
const ROW: &str = "sidebar.shared";

/// The version of the shared status state the window shows.
static SHOWN: Slot<u64> = Slot::new();

/// A server's shared status space, kept across restarts.
#[derive(Default, Serialize, Deserialize)]
struct Joined {
    #[serde(default)]
    copy: SpaceCopy,
    /// Edits the server doesn't have yet, oldest first.
    #[serde(default)]
    waiting: Vec<Change>,
    /// Local values newer than the server's copy, to put back after a stale write race.
    #[serde(default)]
    repairs: Vec<(String, Option<String>)>,
}

impl Joined {
    /// The server's copy with the waiting edits and newer repairs on top.
    fn shown(&self) -> Entries {
        let mut entries = self.copy.entries.clone();
        for change in &self.waiting {
            opencode_sidebar::apply(&mut entries, change);
        }
        for (key, value) in &self.repairs {
            if let Some(value) = value
                && entries.get(key).is_none_or(|current| compare_facts(value, current).is_gt())
            {
                entries.insert(key.clone(), value.clone());
            }
        }
        entries
    }
}

/// The connection to one server's space.
struct Link {
    key: ServerKey,
    peer: Weak<ServerPeer>,
    space: Space,
    live: bool,
    /// How many of the waiting edits the write on its way covers; 0 when none is.
    sent: usize,
    /// How many repairs the write on its way covers; 0 when none is.
    repair_sent: usize,
}

struct Shared {
    /// By server. Only the local server is followed.
    servers: BTreeMap<ServerKey, Joined>,
    links: Vec<Link>,
    /// The listed servers `links` were made for, once each had a stream.
    linked: Option<u64>,
    /// Changes whenever `servers` does.
    version: u64,
    /// The version in storage.
    saved: u64,
}

enum Sync {
    Off,
    On(Box<Shared>),
}

thread_local! {
    static SYNC: RefCell<Sync> = const { RefCell::new(Sync::Off) };
}

/// Runs `f` on the shared status state, when it syncs.
fn with_shared<R>(f: impl FnOnce(&mut Shared) -> R) -> Option<R> {
    SYNC.with_borrow_mut(|sync| match sync {
        Sync::On(shared) => Some(f(shared)),
        Sync::Off => None,
    })
}

/// Whether status syncing is running.
pub fn on() -> bool {
    with_shared(|_| ()).is_some()
}

pub struct StatusSyncFeature;

impl Feature<App> for StatusSyncFeature {
    fn id(&self) -> &'static str {
        "feature.status-sync"
    }

    fn register(&self, builder: &mut KernelBuilder<App>) {
        builder.register_slot(&SHOWN);
        builder.schedule(crate::tick::stage::REACT_SHELL, "status-sync.poll", |s, _, _| poll(s));
    }
}

/// Follows the local server and applies shared statuses. True when the window's local state changed.
fn poll(s: &mut App) -> bool {
    if !s.live() || !crate::storage::is_ready() || s.fixture_run.stage.is_some() {
        return false;
    }
    let now = *s.now_ms;
    switch(s, now);
    let new = with_shared(|shared| {
        shared.keep_links();
        shared.hear(now)
    });
    let Some(new) = new else { return false };
    if !new.is_empty() {
        crate::session_menu::hydrate(s);
        for server in &new {
            pins::join(s, server, now);
            hides::join(s, server, now);
            mutes::join(s, server, now);
            projects::join(s, server, now);
        }
    }
    with_shared(|shared| shared.send());
    follow(s, now)
}

fn switch(_s: &mut App, now: i64) {
    if !on() {
        SYNC.with_borrow_mut(|sync| *sync = Sync::On(Box::new(Shared::load(now))));
    }
}

/// Shows the shared statuses in the window. Whether anything changed.
fn follow(s: &mut App, now: i64) -> bool {
    let Some(Some((version, servers))) = with_shared(|shared| {
        if *s.kernel.slots.untracked(&SHOWN) == shared.version {
            return None;
        }
        let servers = shared.servers.iter().map(|(key, joined)| (key.clone(), joined.shown())).collect::<Vec<_>>();
        Some((shared.version, servers))
    }) else {
        return false;
    };
    *s.kernel.slots.get_mut(&SHOWN) = version;
    crate::session_menu::hydrate(s);
    let mut changed = false;
    for (server, entries) in servers {
        changed |= pins::follow(s, &server, &entries, now);
        changed |= hides::follow(s, &server, &entries, now);
        changed |= mutes::follow(s, &server, &entries, now);
        changed |= projects::follow(s, &server, &entries, now);
    }
    with_shared(Shared::save);
    changed
}

/// A server's projects were read, with the closed ones as this app last stored them: `follow`
/// goes over them again.
pub fn projects_loaded(s: &mut App) {
    if on() {
        *s.kernel.slots.get_mut(&SHOWN) = 0;
    }
}

/// Local hide or mute preferences changed for `(server, id)`. Shared changes do not emit this.
pub fn preferences_changed(s: &mut App, server: &ServerKey, id: &str) {
    hides::changed(s, server, id);
    mutes::changed(s, server, id);
}

impl Shared {
    fn load(now: i64) -> Shared {
        let servers = crate::storage::json(GLOBAL, ROW).and_then(|row| serde_json::from_value(row).ok()).unwrap_or_default();
        // Versions start above any a window showed before sync was last loaded.
        let version = now.unsigned_abs();
        Shared { servers, links: Vec::new(), linked: None, version, saved: version }
    }

    fn save(&mut self) {
        if self.saved == self.version {
            return;
        }
        self.saved = self.version;
        if let Ok(row) = serde_json::to_value(&self.servers) {
            crate::storage::set_json(GLOBAL, ROW, &row);
        }
    }

    /// Keeps one link for the app's own local server's stream.
    fn keep_links(&mut self) {
        let version = runtime::version();
        if self.linked == Some(version) && self.links.iter().all(|l| l.peer.strong_count() > 0) {
            return;
        }
        self.linked = Some(version);
        let mut old = std::mem::take(&mut self.links);
        for listed in runtime::listed() {
            if listed.signed_out || !runtime::is_local_sidecar(&listed.key) {
                continue;
            }
            let Some(peer) = runtime::peer(&listed.key) else {
                // No window has joined it yet: look again next time.
                self.linked = None;
                continue;
            };
            let same = |l: &Link| l.key == listed.key && l.peer.upgrade().is_some_and(|p| Rc::ptr_eq(&p, &peer));
            if let Some(at) = old.iter().position(same) {
                self.links.push(old.swap_remove(at));
                continue;
            }
            let copy = self.servers.get(&listed.key).map(|joined| joined.copy.clone());
            let space = peer.space(listed.server.clone(), SPACE, copy);
            self.links.push(Link { key: listed.key, peer: Rc::downgrade(&peer), space, live: false, sent: 0, repair_sent: 0 });
        }
        for link in old {
            link.space.close();
        }
    }

    /// Takes what the local server said. Returns the servers followed for the first time.
    fn hear(&mut self, now: i64) -> Vec<ServerKey> {
        let mut new = Vec::new();
        for link in &mut self.links {
            let was_live = link.live;
            let (heard, written) = link.space.poll();
            let live = link.space.live();
            link.live = live;
            if !heard {
                continue;
            }
            if live && !self.servers.contains_key(&link.key) {
                self.servers.insert(link.key.clone(), Joined::default());
                new.push(link.key.clone());
            }
            let Some(joined) = self.servers.get_mut(&link.key) else { continue };
            if let Some(written) = written {
                let sent = std::mem::take(&mut link.sent);
                let repairs = std::mem::take(&mut link.repair_sent);
                if written != SpaceWritten::Lost {
                    if sent > 0 {
                        joined.waiting.drain(..sent.min(joined.waiting.len()));
                        self.version += 1;
                    }
                    if repairs > 0 {
                        joined.repairs.drain(..repairs.min(joined.repairs.len()));
                        self.version += 1;
                    }
                }
            }
            if let Some(remote) = link.space.copy() {
                let remote = remote.clone();
                // The server copy is authoritative. If it went backwards for a key (an older
                // timestamped write won a race), keep the newer value as a repair so every client
                // converges on the latest timestamp.
                for (key, remote_value) in &remote.entries {
                    let Some(local_value) = joined.copy.entries.get(key) else { continue };
                    if compare_facts(local_value, remote_value).is_gt() {
                        note_repair(&mut joined.repairs, key, local_value);
                    }
                }
                joined.repairs.retain(|(key, value)| {
                    let Some(value) = value else { return false };
                    remote.entries.get(key).is_some_and(|remote_value| compare_facts(value, remote_value).is_gt())
                });
                if remote.entries != joined.copy.entries || remote.cursor != joined.copy.cursor {
                    joined.copy = remote;
                    self.version += 1;
                }
            }
            if live && !was_live {
                let expired = opencode_sidebar::expired(&joined.copy.entries, now);
                if !expired.is_empty() {
                    joined.waiting.extend(expired);
                    self.version += 1;
                }
            }
        }
        new
    }

    /// Adds edits of `server`'s shared statuses.
    fn edit(&mut self, server: &ServerKey, changes: Vec<Change>) {
        if changes.is_empty() {
            return;
        }
        let Some(joined) = self.servers.get_mut(server) else { return };
        joined.waiting.extend(changes);
        self.version += 1;
    }

    /// Sends each server the edits that wait for it, one write at a time so they arrive in order.
    fn send(&mut self) {
        for link in &mut self.links {
            let Some(joined) = self.servers.get_mut(&link.key) else { continue };
            if !link.space.live() || link.sent > 0 || link.repair_sent > 0 {
                continue;
            }
            if !joined.waiting.is_empty() {
                let (writes, covered) = opencode_sidebar::next_write(&joined.copy.entries, &joined.waiting);
                if writes.is_empty() {
                    // The server already has these, or something newer.
                    joined.waiting.drain(..covered.min(joined.waiting.len()));
                    self.version += 1;
                    continue;
                }
                link.sent = covered;
                link.space.write(writes);
                continue;
            }
            // Drop repairs the server already has or has replaced, then send what remains.
            let entries = &joined.copy.entries;
            joined.repairs.retain(|(key, value)| {
                let Some(value) = value else { return false };
                entries.get(key).is_none_or(|current| compare_facts(value, current).is_gt())
            });
            if !joined.repairs.is_empty() {
                let take = joined.repairs.len().min(1024);
                link.repair_sent = take;
                link.space.write(joined.repairs[..take].to_vec());
            }
        }
    }
}

fn note_repair(repairs: &mut Vec<(String, Option<String>)>, key: &str, value: &str) {
    if let Some(existing) = repairs.iter_mut().find(|(repair_key, _)| repair_key == key) {
        let current = existing.1.as_deref().unwrap_or("");
        if compare_facts(value, current).is_gt() {
            *existing = (key.to_owned(), Some(value.to_owned()));
        }
        return;
    }
    repairs.push((key.to_owned(), Some(value.to_owned())));
}

fn compare_facts(a: &str, b: &str) -> std::cmp::Ordering {
    opencode_sidebar::time_of_text(a)
        .cmp(&opencode_sidebar::time_of_text(b))
        .then_with(|| a.cmp(b))
}
