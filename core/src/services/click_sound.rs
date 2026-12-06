//! The "Click sounds" feedback tick.
//!
//! Same sound the earlier web UI synthesised with Web Audio: a 720 Hz sine that starts at
//! gain 0.07, ramps exponentially to 0.0001 over 65 ms and stops at 70 ms. Quiet and
//! independent of any sound theme. The samples are rendered once into a small WAV in the
//! runtime dir and played with `pw-play` (falling back to `paplay`) on a detached thread,
//! so callers never wait on audio.
use crate::services::process::run_bounded;
use std::{
    path::PathBuf,
    process::Command,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    time::Duration,
};

const RATE: u32 = 48_000;
const FREQ: f64 = 720.0;
const START_GAIN: f64 = 0.07;
const END_GAIN: f64 = 0.0001;
const RAMP_SECS: f64 = 0.065;
const STOP_SECS: f64 = 0.07;

/// Renders the tick as a 16-bit mono PCM WAV.
pub fn wav() -> Vec<u8> {
    let count = (f64::from(RATE) * STOP_SECS).round() as usize;
    let mut data = Vec::with_capacity(count * 2);
    for i in 0..count {
        let t = i as f64 / f64::from(RATE);
        let gain = START_GAIN * (END_GAIN / START_GAIN).powf((t / RAMP_SECS).min(1.0));
        let sample =
            (gain * (std::f64::consts::TAU * FREQ * t).sin() * f64::from(i16::MAX)).round() as i16;
        data.extend_from_slice(&sample.to_le_bytes());
    }
    let data_len = u32::try_from(data.len()).unwrap_or(u32::MAX);
    let mut out = Vec::with_capacity(44 + data.len());
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + data_len).to_le_bytes());
    out.extend_from_slice(b"WAVEfmt ");
    out.extend_from_slice(&16u32.to_le_bytes()); // fmt chunk size
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM
    out.extend_from_slice(&1u16.to_le_bytes()); // mono
    out.extend_from_slice(&RATE.to_le_bytes());
    out.extend_from_slice(&(RATE * 2).to_le_bytes()); // byte rate
    out.extend_from_slice(&2u16.to_le_bytes()); // block align
    out.extend_from_slice(&16u16.to_le_bytes()); // bits per sample
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_len.to_le_bytes());
    out.extend_from_slice(&data);
    out
}

/// Plays the tick. Cheap to clone; overlapping requests while one tick is still playing are
/// dropped rather than queued.
#[derive(Clone)]
pub struct ClickSound {
    inner: Arc<Inner>,
}

struct Inner {
    path: PathBuf,
    enabled: bool,
    busy: AtomicBool,
}

impl ClickSound {
    /// `dir` holds the rendered WAV (the runtime dir). `enabled = false` makes `play` a no-op,
    /// used by test instances so automated runs stay silent.
    pub fn new(dir: PathBuf, enabled: bool) -> Self {
        Self {
            inner: Arc::new(Inner {
                path: dir.join("click.wav"),
                enabled,
                busy: AtomicBool::new(false),
            }),
        }
    }

    /// Starts one tick on a detached thread and returns at once.
    pub fn play(&self) {
        if !self.inner.enabled || self.inner.busy.swap(true, Ordering::AcqRel) {
            return;
        }
        let inner = Arc::clone(&self.inner);
        let spawned = std::thread::Builder::new()
            .name("click-sound".into())
            .spawn(move || {
                if let Err(error) = inner.play_now() {
                    tracing::debug!(%error, "Click sound failed");
                }
                inner.busy.store(false, Ordering::Release);
            });
        if spawned.is_err() {
            self.inner.busy.store(false, Ordering::Release);
        }
    }
}

impl Inner {
    fn play_now(&self) -> Result<(), String> {
        if !self.path.is_file() {
            let tmp = self.path.with_extension("wav.tmp");
            std::fs::write(&tmp, wav()).map_err(|e| format!("write {}: {e}", tmp.display()))?;
            std::fs::rename(&tmp, &self.path)
                .map_err(|e| format!("rename {}: {e}", self.path.display()))?;
        }
        let mut last = String::from("no player");
        for (program, args) in [
            ("pw-play", &["--media-role=Event"][..]),
            ("paplay", &[][..]),
        ] {
            let mut cmd = Command::new(program);
            cmd.args(args).arg(&self.path);
            match run_bounded(cmd, Duration::from_secs(2), 4096, false) {
                Ok(_) => return Ok(()),
                Err(error) => last = format!("{program}: {error}"),
            }
        }
        Err(last)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn samples(w: &[u8]) -> Vec<i16> {
        w[44..]
            .chunks_exact(2)
            .map(|c| i16::from_le_bytes([c[0], c[1]]))
            .collect()
    }

    #[test]
    fn wav_header_and_length_match_the_tick() {
        let w = wav();
        assert_eq!(&w[0..4], b"RIFF");
        assert_eq!(&w[8..16], b"WAVEfmt ");
        assert_eq!(&w[36..40], b"data");
        assert_eq!(w.len(), 44 + 3360 * 2, "70 ms at 48 kHz, 16-bit mono");
        assert_eq!(
            u32::from_le_bytes([w[4], w[5], w[6], w[7]]) as usize,
            w.len() - 8
        );
    }

    #[test]
    fn tick_is_quiet_and_decays() {
        let s = samples(&wav());
        let peak = |r: std::ops::Range<usize>| s[r].iter().map(|v| v.unsigned_abs()).max();
        let limit = (START_GAIN * f64::from(i16::MAX)).ceil() as u16;
        assert!(
            peak(0..s.len()).unwrap_or(0) <= limit,
            "never louder than gain 0.07"
        );
        assert!(peak(0..480).unwrap_or(0) > 1000, "audible at the start");
        assert!(
            peak(3000..3360).unwrap_or(u16::MAX) < 20,
            "silent by the end"
        );
    }

    #[test]
    fn disabled_player_never_spawns() {
        let dir = std::env::temp_dir().join(format!("click-sound-{}", std::process::id()));
        let sound = ClickSound::new(dir.clone(), false);
        sound.play();
        assert!(!dir.join("click.wav").exists());
        assert!(!sound.inner.busy.load(Ordering::Acquire));
    }
}
