use super::*;
use std::collections::{BTreeSet, VecDeque};

/// Rust-only settings; host validates/deserializes its own contract.
#[derive(Clone, Debug, PartialEq)]
pub struct StorePolicy {
    pub denied_apps: BTreeSet<String>,
    pub redact_bodies: bool,
    pub dnd: bool,
    pub default_ttl_ms: f64,
}
impl Default for StorePolicy {
    fn default() -> Self {
        Self {
            denied_apps: BTreeSet::new(),
            redact_bodies: false,
            dnd: false,
            default_ttl_ms: DEFAULT_TTL_MS,
        }
    }
}
impl StorePolicy {
    fn validate(&self) -> Result<(), Error> {
        super::types::ttl(self.default_ttl_ms)?;
        for app in &self.denied_apps {
            super::types::nonempty(app, MAX_NAME_BYTES)?;
        }
        Ok(())
    }
}
#[derive(Clone, Debug)]
struct Entry {
    notification: IslandNotification,
    dedupe_key: Option<String>,
    server_id: Option<u32>,
    expires_at: Option<f64>,
    transient: bool,
}

#[derive(Clone, Debug, Default)]
pub struct NotificationStore {
    entries: VecDeque<Entry>,
    policy: StorePolicy,
    next_id: u32,
    rev: u32,
}
#[cfg(test)]
thread_local! {
    pub(super) static LIST_CALLS: std::cell::Cell<usize> = const { std::cell::Cell::new(0) };
}

impl NotificationStore {
    pub fn new(policy: StorePolicy) -> Result<Self, Error> {
        policy.validate()?;
        Ok(Self {
            policy,
            ..Self::default()
        })
    }
    pub fn override_urgency(&mut self, id: &str, urgency: Urgency) {
        if let Some(entry) = self.entries.iter_mut().find(|e| e.notification.id == id) {
            entry.notification.urgency = urgency;
        }
    }
    pub fn retain_history(&mut self) {
        for entry in &mut self.entries {
            entry.expires_at = None;
        }
    }
    pub fn deactivate_server(&mut self, server_id: u32) -> Changes {
        let rev = self.revision();
        let mut changes = Changes::default();
        if let Some(entry) = self
            .entries
            .iter_mut()
            .find(|e| e.server_id == Some(server_id))
        {
            entry.notification.rev = rev;
            entry.notification.actions.clear();
            entry.notification.can_invoke_actions = false;
            entry.expires_at = None;
            changes
                .events
                .push(Delta::NotificationReceived(NotificationReceived(
                    entry.notification.clone(),
                )));
        }
        changes
    }
    pub fn policy(&self) -> &StorePolicy {
        &self.policy
    }
    /// Host loss-repair boundary; includes revisions of entries already closed.
    pub fn current_revision(&self) -> u32 {
        self.rev
    }
    pub fn is_current(&self, id: &str, rev: u32) -> bool {
        self.entries
            .iter()
            .any(|e| e.notification.id == id && e.notification.rev == rev)
    }
    /// Host scheduling query; expiry policy and mutation remain the audited pure core.
    pub fn next_expiry(&self) -> Option<f64> {
        self.entries
            .iter()
            .filter_map(|entry| entry.expires_at)
            .min_by(f64::total_cmp)
    }
    pub fn list(&self) -> Vec<IslandNotification> {
        #[cfg(test)]
        LIST_CALLS.set(LIST_CALLS.get() + 1);
        self.notifications().cloned().collect()
    }
    pub(super) fn notifications(&self) -> impl Iterator<Item = &IslandNotification> {
        self.entries.iter().map(|e| &e.notification)
    }
    pub fn len(&self) -> usize {
        self.entries.len()
    }
    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }
    pub fn is_transient(&self, id: &str) -> bool {
        self.entries
            .iter()
            .any(|e| e.notification.id == id && e.transient)
    }
    fn revision(&mut self) -> u32 {
        self.rev = self.rev.wrapping_add(1);
        self.rev
    }
    fn closed(&mut self, id: String, reason: CloseReason) -> Delta {
        Delta::NotificationClosed(NotificationClosed {
            rev: self.revision(),
            id,
            reason,
        })
    }
    fn fresh_id(&mut self, source: NotificationSource) -> String {
        let prefix = match source {
            NotificationSource::Hermes => "h",
            NotificationSource::System => "s",
            NotificationSource::Alert => "a",
        };
        loop {
            self.next_id = self.next_id.wrapping_add(1);
            let id = format!("{prefix}-{}", self.next_id);
            if !self.entries.iter().any(|e| e.notification.id == id) {
                return id;
            }
        }
    }
    /// Atomic on validation error. Expiry is explicit, never an implicit side effect.
    pub fn insert(&mut self, input: NotificationInput, now_ms: f64) -> Result<Changes, Error> {
        input.validate()?;
        super::types::time(now_ms)?;
        if input.app_name == "Hermes Island" || self.policy.denied_apps.contains(&input.app_name) {
            return Ok(Changes::default());
        }
        let lifetime = input.ttl_ms.unwrap_or_else(|| {
            if input.urgency == Urgency::Critical && !input.transient {
                0.0
            } else {
                self.policy.default_ttl_ms
            }
        });
        let expires_at = if lifetime == 0.0 {
            None
        } else {
            let deadline = now_ms + lifetime;
            if !deadline.is_finite() || deadline <= now_ms {
                return Err(Error::invalid("expiry cannot be represented"));
            }
            Some(deadline)
        };
        let mut previous = Vec::new();
        self.entries.retain_mut(|e| {
            let matches = (input.source == NotificationSource::Hermes
                && input.dedupe_key.is_some()
                && e.notification.source == NotificationSource::Hermes
                && e.dedupe_key == input.dedupe_key)
                || (input.server_id.is_some()
                    && e.server_id.is_some()
                    && (e.server_id == input.server_id
                        || (input.replaces_id != 0 && e.server_id == Some(input.replaces_id))));
            if matches {
                previous.push(std::mem::take(&mut e.notification.id));
            }
            !matches
        });
        let id = if let Some(server_id) = input.server_id {
            format!("d-{server_id}")
        } else if let Some(id) = previous.first() {
            id.clone()
        } else {
            self.fresh_id(input.source)
        };
        let toast = !self.policy.dnd && input.urgency != Urgency::Low;
        // The companion startles only for notifications that would pop up: never during Do
        // Not Disturb or for low-urgency (progress-style) ones.
        let arrived = previous.is_empty() && input.replaces_id == 0 && toast;
        let mut changes = Changes {
            id: Some(id.clone()),
            toast,
            arrived,
            ..Changes::default()
        };
        for previous_id in previous {
            if previous_id != id {
                changes
                    .events
                    .push(self.closed(previous_id, CloseReason::Replaced));
            }
        }
        if self.entries.len() == STORE_CAPACITY {
            if let Some(oldest) = self.entries.pop_back() {
                changes
                    .events
                    .push(self.closed(oldest.notification.id, CloseReason::Evicted));
            }
        }
        let notification = IslandNotification {
            rev: self.revision(),
            id,
            source: input.source,
            app_name: input.app_name,
            title: input.title,
            body: if self.policy.redact_bodies && input.body.is_some() {
                Some("Hidden".into())
            } else {
                input.body
            },
            icon_png: input.icon_png,
            urgency: input.urgency,
            received_at: now_ms,
            actions: input.actions,
            can_invoke_actions: false,
            progress: input.progress,
        };
        changes
            .events
            .push(Delta::NotificationReceived(NotificationReceived(
                notification.clone(),
            )));
        self.entries.push_front(Entry {
            notification,
            dedupe_key: input.dedupe_key,
            server_id: input.server_id,
            expires_at,
            transient: input.transient,
        });
        Ok(changes)
    }
    pub fn expire(&mut self, now_ms: f64) -> Result<Changes, Error> {
        super::types::time(now_ms)?;
        Ok(self.remove_matching(
            |e| e.expires_at.is_some_and(|deadline| now_ms >= deadline),
            CloseReason::Expired,
            false,
        ))
    }
    fn remove_matching(
        &mut self,
        predicate: impl Fn(&Entry) -> bool,
        reason: CloseReason,
        request_close: bool,
    ) -> Changes {
        let mut changes = Changes::default();
        let mut entries = std::mem::take(&mut self.entries);
        entries.retain_mut(|entry| {
            if !predicate(entry) {
                return true;
            }
            if request_close {
                if let Some(id) = entry.server_id {
                    changes.close_server_ids.push(id);
                }
            }
            changes
                .events
                .push(self.closed(entry.notification.id.clone(), reason));
            changes.id = Some(std::mem::take(&mut entry.notification.id));
            false
        });
        self.entries = entries;
        changes
    }
    pub fn dismiss(&mut self, id: &str) -> Changes {
        self.remove_matching(|e| e.notification.id == id, CloseReason::Dismissed, true)
    }
    pub fn clear(&mut self) -> Changes {
        self.remove_matching(|_| true, CloseReason::Cleared, true)
    }
    pub fn clear_key(&mut self, key: &str) -> Changes {
        self.remove_matching(
            |e| {
                e.notification.source == NotificationSource::Hermes
                    && e.dedupe_key.as_deref() == Some(key)
            },
            CloseReason::Cleared,
            false,
        )
    }
    pub fn server_closed(&mut self, server_id: u32) -> Changes {
        self.remove_matching(
            |e| e.server_id == Some(server_id),
            CloseReason::ServerClosed,
            false,
        )
    }
    /// Pair with NotifyCorrelator::reset when the notification server owner changes.
    pub fn reset_server(&mut self) -> Changes {
        self.remove_matching(|e| e.server_id.is_some(), CloseReason::ServerClosed, false)
    }
    /// Apply privacy retroactively; original bodies are deliberately not retained.
    pub fn set_policy(&mut self, policy: StorePolicy) -> Result<Changes, Error> {
        policy.validate()?;
        let mut changes = self.remove_matching(
            |e| policy.denied_apps.contains(&e.notification.app_name),
            CloseReason::Filtered,
            false,
        );
        self.policy = policy;
        if self.policy.redact_bodies {
            for index in 0..self.entries.len() {
                if self.entries[index]
                    .notification
                    .body
                    .as_deref()
                    .is_some_and(|b| b != "Hidden")
                {
                    let rev = self.revision();
                    let n = &mut self.entries[index].notification;
                    n.body = Some("Hidden".into());
                    n.rev = rev;
                    changes
                        .events
                        .push(Delta::NotificationReceived(NotificationReceived(n.clone())));
                }
            }
        }
        Ok(changes)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unchanged_policy_and_expiry_keep_the_history_in_place() {
        let mut store = NotificationStore::default();
        for title in ["First", "Second", "Third"] {
            store.insert(NotificationInput::hermes(title), 0.).unwrap();
        }
        let head = store.entries.front().unwrap() as *const Entry;
        let before = store.list();
        assert!(store
            .set_policy(StorePolicy::default())
            .unwrap()
            .events
            .is_empty());
        assert_eq!(store.entries.front().unwrap() as *const Entry, head);
        assert!(store.expire(1.).unwrap().events.is_empty());
        assert_eq!(store.entries.front().unwrap() as *const Entry, head);
        assert_eq!(store.list(), before);
        store.dismiss(&before[1].id);
        assert_eq!(store.list(), [before[0].clone(), before[2].clone()]);
    }

    #[test]
    fn insertion_reuses_storage_and_replaces_before_eviction() {
        let mut store = NotificationStore::default();
        let system = |id| {
            let mut n = NotificationInput::hermes("Mail");
            n.source = NotificationSource::System;
            n.server_id = Some(id);
            n
        };
        for i in 1..=STORE_CAPACITY {
            store.insert(system(i as u32), 0.).unwrap();
        }
        let head = &store.entries[0] as *const Entry;
        let append = store.insert(system(301), 1.).unwrap();
        assert_eq!(&store.entries[1] as *const Entry, head);
        assert!(matches!(&append.events[..],
            [Delta::NotificationClosed(c), Delta::NotificationReceived(_)]
                if c.id == "d-1" && c.reason == CloseReason::Evicted));

        store.rev = u32::MAX;
        let mut both = system(301);
        both.replaces_id = 3;
        let change = store.insert(both, 2.).unwrap();
        assert!(!change.arrived);
        assert!(matches!(&change.events[..],
            [Delta::NotificationClosed(c), Delta::NotificationReceived(n)]
                if c.id == "d-3" && c.reason == CloseReason::Replaced && c.rev == 0
                    && n.0.id == "d-301" && n.0.rev == 1));
        assert_eq!(store.len(), STORE_CAPACITY - 1);
        assert_eq!(store.entries.back().unwrap().notification.id, "d-2");
    }

    #[test]
    fn wrapping_ids_skip_live_collisions_and_revisions_wrap() {
        let mut store = NotificationStore {
            next_id: u32::MAX,
            rev: u32::MAX,
            ..NotificationStore::default()
        };
        let first = store
            .insert(NotificationInput::hermes("first"), 0.0)
            .unwrap();
        assert_eq!(first.id.as_deref(), Some("h-0"));
        assert_eq!(store.list()[0].rev, 0);
        store.next_id = u32::MAX;
        let second = store
            .insert(NotificationInput::hermes("second"), 0.0)
            .unwrap();
        assert_eq!(second.id.as_deref(), Some("h-1"));
        assert_eq!(store.list()[0].rev, 1);
    }

    #[test]
    fn arrived_flag_is_true_only_for_new_unfiltered_non_replacement_notifications() {
        let mut policy = StorePolicy::default();
        policy.denied_apps.insert("MutedApp".into());
        let mut store = NotificationStore::new(policy).unwrap();

        let fresh = store
            .insert(NotificationInput::hermes("Hello"), 10.0)
            .unwrap();
        assert!(fresh.arrived);

        let mut progress = NotificationInput::hermes("Downloading");
        progress.dedupe_key = Some("dl-1".into());
        let first_progress = store.insert(progress.clone(), 20.0).unwrap();
        assert!(first_progress.arrived);
        let second_progress = store.insert(progress, 30.0).unwrap();
        assert!(
            !second_progress.arrived,
            "dedupe replacement must not fire arrived"
        );

        let mut sys = NotificationInput::hermes("Mail");
        sys.source = NotificationSource::System;
        sys.dedupe_key = None;
        sys.server_id = Some(42);
        assert!(store.insert(sys.clone(), 40.0).unwrap().arrived);
        assert!(
            !store.insert(sys, 50.0).unwrap().arrived,
            "same server_id update must not fire arrived"
        );

        let mut replaces = NotificationInput::hermes("Updated");
        replaces.source = NotificationSource::System;
        replaces.server_id = Some(43);
        replaces.replaces_id = 42;
        assert!(
            !store.insert(replaces, 60.0).unwrap().arrived,
            "replaces_id != 0 must not fire arrived"
        );

        let mut denied = NotificationInput::hermes("Denied");
        denied.app_name = "MutedApp".into();
        assert!(!store.insert(denied, 70.0).unwrap().arrived);

        let mut own = NotificationInput::hermes("Self");
        own.app_name = "Hermes Island".into();
        assert!(!store.insert(own, 80.0).unwrap().arrived);

        let mut quiet = NotificationInput::hermes("Progress");
        quiet.urgency = Urgency::Low;
        assert!(
            !store.insert(quiet, 90.0).unwrap().arrived,
            "low urgency must not fire arrived"
        );

        let dnd_policy = StorePolicy {
            dnd: true,
            ..Default::default()
        };
        let mut dnd = NotificationStore::new(dnd_policy).unwrap();
        assert!(
            !dnd.insert(NotificationInput::hermes("Shh"), 10.0)
                .unwrap()
                .arrived,
            "Do Not Disturb must not fire arrived"
        );
    }
}
