//! When to say that a calendar event starts soon.
use crate::contract::apps::{AgendaRow, CalendarChanged};
use std::{
    collections::BTreeSet,
    io,
    os::fd::{AsRawFd, FromRawFd, OwnedFd},
    ptr,
};
use tokio::{io::unix::AsyncFd, sync::watch};

pub type AgendaFeed = watch::Receiver<Option<CalendarChanged>>;

/// How long before its start an event counts as soon.
pub const LEAD_S: f64 = 300.0;
/// Announced events are remembered this long past their start, so a clock set back does not
/// announce them again.
const REMEMBER_S: f64 = 86_400.0;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Plan {
    /// An event entered its last five minutes and was not announced yet.
    pub due: bool,
    /// When to look again, in epoch seconds.
    pub next: Option<f64>,
}

/// Which occurrences were announced, by event and start time.
#[derive(Default)]
pub struct Soon(BTreeSet<(i64, String)>);

impl Soon {
    pub fn plan(&mut self, agenda: &[AgendaRow], now_s: f64) -> Plan {
        self.0
            .retain(|(start_ms, _)| *start_ms as f64 / 1000.0 > now_s - REMEMBER_S);
        let mut plan = Plan {
            due: false,
            next: None,
        };
        for row in agenda.iter().filter(|r| !r.all_day && r.start_s > now_s) {
            let key = ((row.start_s * 1000.0) as i64, row.uid.clone());
            if self.0.contains(&key) {
                continue;
            }
            let at = row.start_s - LEAD_S;
            if at <= now_s {
                self.0.insert(key);
                plan.due = true;
            } else {
                plan.next = Some(plan.next.map_or(at, |next| next.min(at)));
            }
        }
        plan
    }
}

/// Sleeps until a time of day. Tokio's timers stand still during suspend and ignore a clock
/// that is set; this one ends on time after a resume and at once when the clock is changed.
pub struct WallTimer(AsyncFd<OwnedFd>);

impl WallTimer {
    pub fn new() -> io::Result<Self> {
        // SAFETY: timerfd_create takes no pointers; a non-negative result is a new descriptor.
        let fd = unsafe {
            let fd =
                libc::timerfd_create(libc::CLOCK_REALTIME, libc::TFD_NONBLOCK | libc::TFD_CLOEXEC);
            if fd < 0 {
                return Err(io::Error::last_os_error());
            }
            OwnedFd::from_raw_fd(fd)
        };
        // SAFETY: the `OwnedFd` keeps its descriptor open and is never replaced.
        Ok(Self(unsafe { AsyncFd::register(fd) }?))
    }

    pub async fn until(&self, epoch_s: f64) -> io::Result<()> {
        // A millisecond late, so the clock has passed the deadline when this returns.
        let at_ms = (epoch_s * 1000.0).ceil() as i64 + 1;
        let spec = libc::itimerspec {
            it_interval: libc::timespec {
                tv_sec: 0,
                tv_nsec: 0,
            },
            it_value: libc::timespec {
                tv_sec: at_ms / 1000,
                tv_nsec: at_ms % 1000 * 1_000_000,
            },
        };
        // SAFETY: the descriptor is open and `spec` outlives the call.
        let armed = unsafe {
            libc::timerfd_settime(
                self.0.as_raw_fd(),
                libc::TFD_TIMER_ABSTIME | libc::TFD_TIMER_CANCEL_ON_SET,
                &spec,
                ptr::null_mut(),
            )
        };
        if armed < 0 {
            return clock_set(io::Error::last_os_error());
        }
        loop {
            let mut ready = self.0.readable().await?;
            let read = ready.try_io(|fd| {
                let mut ticks = 0u64;
                // SAFETY: a timerfd read writes eight bytes into `ticks`.
                let n = unsafe { libc::read(fd.as_raw_fd(), (&raw mut ticks).cast(), 8) };
                if n < 0 {
                    Err(io::Error::last_os_error())
                } else {
                    Ok(())
                }
            });
            match read {
                Ok(Ok(())) => return Ok(()),
                Ok(Err(error)) => return clock_set(error),
                Err(_) => continue,
            }
        }
    }
}

/// The kernel reports a changed clock as `ECANCELED`: time to look again, not a failure.
fn clock_set(error: io::Error) -> io::Result<()> {
    if error.raw_os_error() == Some(libc::ECANCELED) {
        Ok(())
    } else {
        Err(error)
    }
}
