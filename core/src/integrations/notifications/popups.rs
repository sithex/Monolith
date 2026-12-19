//! Presentation lifetime is independent of notification history and the server's timeout.
use crate::contract::{
    notify::IslandNotification,
    settings::{RuleUrgency, Settings},
};
use serde::Serialize;
use std::collections::VecDeque;

#[derive(Clone, Debug, PartialEq, Serialize, specta::Type)]
#[serde(rename_all = "camelCase")]
pub struct Popup {
    pub notification: IslandNotification,
    pub remaining_ms: Option<f64>,
    pub ttl_ms: f64,
    pub paused: bool,
}
#[derive(Clone, Debug, PartialEq, Serialize, specta::Type)]
#[serde(rename_all = "camelCase")]
pub struct NotificationPopups {
    pub rev: u32,
    pub items: Vec<Popup>,
}
#[derive(Default)]
pub struct Popups {
    rows: VecDeque<Popup>,
    last: u64,
    rev: u32,
    dirty: bool,
}
pub fn app_rule<'a>(
    settings: &'a Settings,
    app: &str,
) -> Option<&'a crate::contract::settings::NotificationAppRule> {
    settings
        .notification_app_rules
        .iter()
        .find(|r| r.app == app)
}
pub fn allowed(settings: &Settings, app: &str) -> bool {
    settings.notifications_enabled
        && !settings.dnd
        && !settings.game_mode
        && !settings.notification_denied_apps.iter().any(|a| a == app)
        && app_rule(settings, app).is_none_or(|r| r.popup)
}
/// The app name the colour picker posts its result under (integrations/apps.rs).
pub const COLOUR_PICKER_APP: &str = "Colour picker";
/// A successful colour pick ("Copied #rrggbb") stays up until it is clicked: the card is
/// where the user reads and re-copies the colour, so it must not time out under them.
pub fn sticky(n: &IslandNotification) -> bool {
    n.source == crate::contract::notify::NotificationSource::Alert
        && n.app_name == COLOUR_PICKER_APP
        && n.title.starts_with("Copied #")
}
pub fn urgency(settings: &Settings, app: &str, original: super::Urgency) -> super::Urgency {
    use super::Urgency;
    match app_rule(settings, app).map(|r| r.urgency) {
        Some(RuleUrgency::Low) => Urgency::Low,
        Some(RuleUrgency::Normal) => Urgency::Normal,
        Some(RuleUrgency::Critical) => Urgency::Critical,
        _ => original,
    }
}
impl Popups {
    pub fn insert(&mut self, notification: IslandNotification, settings: &Settings, now: u64) {
        self.tick(now);
        self.remove(&notification.id);
        if !allowed(settings, &notification.app_name) {
            return;
        }
        let critical = notification.urgency == crate::contract::notify::Urgency::Critical;
        let lasting = critical || sticky(&notification);
        self.rows.push_front(Popup {
            notification,
            remaining_ms: (!lasting).then_some(settings.toast_ttl_ms),
            ttl_ms: settings.toast_ttl_ms,
            paused: false,
        });
        self.rows.truncate(32);
        self.changed();
    }
    fn changed(&mut self) {
        self.rev = self.rev.wrapping_add(1);
        self.dirty = true;
    }
    pub fn update(&mut self, notification: IslandNotification) {
        if let Some(p) = self
            .rows
            .iter_mut()
            .find(|p| p.notification.id == notification.id)
        {
            p.notification = notification;
            self.changed();
        }
    }
    pub fn remove(&mut self, id: &str) {
        let n = self.rows.len();
        self.rows.retain(|p| p.notification.id != id);
        if n != self.rows.len() {
            self.changed();
        }
    }
    pub fn pause(&mut self, id: &str, paused: bool, now: u64) {
        self.tick(now);
        if let Some(p) = self.rows.iter_mut().find(|p| p.notification.id == id) {
            if p.paused != paused {
                p.paused = paused;
                self.changed();
            }
        }
    }
    pub fn configure(&mut self, settings: &Settings) {
        let before = self.rows.len();
        let mut redacted = false;
        self.rows.retain_mut(|p| {
            if !allowed(settings, &p.notification.app_name) {
                return false;
            }
            if settings.redact_bodies {
                redacted |= p.notification.body.take().is_some();
            }
            true
        });
        if redacted || before != self.rows.len() {
            self.changed();
        }
    }
    pub fn clear(&mut self) {
        if !self.rows.is_empty() {
            self.rows.clear();
            self.changed();
        }
    }
    pub fn tick(&mut self, now: u64) {
        let elapsed = now.saturating_sub(self.last) as f64;
        self.last = now;
        let n = self.rows.len();
        // Hidden cards do not consume their lifetime before they can be seen.
        for p in self.rows.iter_mut().take(3) {
            if !p.paused {
                if let Some(ms) = &mut p.remaining_ms {
                    *ms = (*ms - elapsed).max(0.);
                }
            }
        }
        self.rows.retain(|p| p.remaining_ms != Some(0.));
        if n != self.rows.len() {
            self.changed();
        }
    }
    pub fn deadline(&self, now: u64) -> Option<u64> {
        self.rows
            .iter()
            .take(3)
            .filter(|p| !p.paused)
            .filter_map(|p| p.remaining_ms)
            .map(|ms| now.saturating_add(ms.ceil() as u64))
            .min()
    }
    pub fn snapshot(&self) -> NotificationPopups {
        NotificationPopups {
            rev: self.rev,
            items: self.rows.iter().cloned().collect(),
        }
    }
    /// A delivery of the current snapshot failed: send it again on the next round.
    pub fn mark_dirty(&mut self) {
        self.dirty = true;
    }
    pub fn take_dirty(&mut self) -> bool {
        std::mem::take(&mut self.dirty)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn note(id: &str, critical: bool) -> IslandNotification {
        IslandNotification {
            rev: 1,
            id: id.into(),
            source: crate::contract::notify::NotificationSource::System,
            app_name: "Mail".into(),
            title: "Message".into(),
            body: Some("secret".into()),
            icon_png: None,
            urgency: if critical {
                crate::contract::notify::Urgency::Critical
            } else {
                crate::contract::notify::Urgency::Normal
            },
            received_at: 0.,
            actions: vec![],
            can_invoke_actions: false,
            progress: None,
        }
    }
    #[test]
    fn exact_app_rules_override_urgency_and_popup_only_not_history() {
        use crate::contract::settings::NotificationAppRule;
        let mut s = Settings::default();
        s.notification_app_rules.push(NotificationAppRule {
            app: "Mail".into(),
            popup: false,
            sound: false,
            urgency: RuleUrgency::Critical,
            sound_id: String::new(),
        });
        assert!(!allowed(&s, "Mail"));
        assert!(allowed(&s, "mail"));
        assert_eq!(
            urgency(&s, "Mail", super::super::Urgency::Low),
            super::super::Urgency::Critical
        );
        s.notification_app_rules[0].popup = true;
        let mut q = Popups::default();
        let mut n = note("1", false);
        n.urgency = crate::contract::notify::Urgency::Critical;
        q.insert(n, &s, 0);
        q.tick(100000);
        assert_eq!(q.snapshot().items.len(), 1);
        s.notification_app_rules[0].popup = false;
        q.configure(&s);
        assert!(q.snapshot().items.is_empty());
    }
    #[test]
    fn auto_dismiss_pause_and_critical_are_independent_of_history() {
        let s = Settings::default();
        let mut q = Popups::default();
        q.insert(note("normal", false), &s, 0);
        q.insert(note("critical", true), &s, 0);
        q.pause("normal", true, 1000);
        q.tick(30000);
        assert_eq!(q.snapshot().items.len(), 2);
        assert_eq!(
            q.snapshot().items[1].remaining_ms,
            Some(s.toast_ttl_ms - 1000.)
        );
        q.pause("normal", false, 30000);
        q.tick(30000 + s.toast_ttl_ms as u64);
        assert_eq!(q.snapshot().items.len(), 1);
        assert_eq!(q.snapshot().items[0].notification.id, "critical");
        q.remove("critical");
        assert!(q.snapshot().items.is_empty());
    }
    #[test]
    fn a_picked_colour_stays_until_dismissed_but_a_failed_pick_times_out() {
        let s = Settings::default();
        let mut q = Popups::default();
        let mut picked = note("picked", false);
        picked.source = crate::contract::notify::NotificationSource::Alert;
        picked.app_name = COLOUR_PICKER_APP.into();
        picked.title = "Copied #12ab34".into();
        let mut failed = picked.clone();
        failed.id = "failed".into();
        failed.title = "Couldn't pick a colour".into();
        // A system notification that merely shares the name is not ours.
        let mut lookalike = picked.clone();
        lookalike.id = "lookalike".into();
        lookalike.source = crate::contract::notify::NotificationSource::System;
        q.insert(picked, &s, 0);
        q.insert(failed, &s, 0);
        q.insert(lookalike, &s, 0);
        q.tick(s.toast_ttl_ms as u64 * 10);
        let ids: Vec<_> = q
            .snapshot()
            .items
            .iter()
            .map(|p| p.notification.id.clone())
            .collect();
        assert_eq!(ids, ["picked"]);
        assert_eq!(q.snapshot().items[0].remaining_ms, None);
        q.remove("picked");
        assert!(q.snapshot().items.is_empty());
    }
    #[test]
    fn backlog_waits_for_a_visible_slot_and_replacement_resets_timer() {
        let s = Settings::default();
        let mut q = Popups::default();
        for id in ["1", "2", "3", "4"] {
            q.insert(note(id, false), &s, 0);
        }
        q.tick(s.toast_ttl_ms as u64);
        assert_eq!(q.snapshot().items.len(), 1);
        assert_eq!(q.snapshot().items[0].remaining_ms, Some(s.toast_ttl_ms));
        q.insert(note("1", false), &s, s.toast_ttl_ms as u64 + 1000);
        assert_eq!(q.snapshot().items.len(), 1);
        assert_eq!(q.snapshot().items[0].remaining_ms, Some(s.toast_ttl_ms));
    }
    #[test]
    fn configure_filters_and_redacts_once_without_copying_the_queue() {
        let mut s = Settings::default();
        let mut q = Popups::default();
        let mut other = note("2", true);
        other.app_name = "Chat".into();
        q.insert(other, &s, 0);
        q.insert(note("1", false), &s, 0);
        q.pause("1", true, 10);
        let rev = q.rev;
        assert!(q.take_dirty());
        q.configure(&s);
        assert!(!q.take_dirty());
        s.notification_denied_apps.push("Chat".into());
        s.redact_bodies = true;
        q.configure(&s);
        assert_eq!(q.rows.len(), 1);
        assert!(q.rows[0].paused);
        assert_eq!(q.rows[0].notification.body, None);
        assert!(q.take_dirty());
        q.configure(&s);
        assert!(!q.take_dirty());
        assert_eq!(q.rev, rev + 1);

        let configure = include_str!("popups.rs")
            .split_once("pub fn configure(")
            .unwrap()
            .1
            .split_once("pub fn clear(")
            .unwrap()
            .0;
        assert!(!configure.contains(".clone()"));
    }

    #[test]
    fn policy_hides_existing_cards_and_redacts_without_retoasting() {
        let mut s = Settings::default();
        let mut q = Popups::default();
        q.insert(note("1", false), &s, 0);
        s.redact_bodies = true;
        q.configure(&s);
        assert_eq!(q.snapshot().items[0].notification.body, None);
        s.game_mode = true;
        q.configure(&s);
        assert!(q.snapshot().items.is_empty());
        q.insert(note("2", true), &s, 1);
        assert!(q.snapshot().items.is_empty());
        s.game_mode = false;
        s.dnd = true;
        assert!(!allowed(&s, "Mail"));
    }
}
