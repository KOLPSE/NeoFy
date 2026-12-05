use std::{
    collections::VecDeque,
    fs,
    path::PathBuf,
    time::{Duration, Instant},
};

const HOP_MS: u32 = 20;
const HISTORY: usize = 600;
const MIN_MIX_MS: u32 = 2000;
const MAX_MIX_MS: u32 = 12000;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum Mode {
    #[default]
    Off,
    Crossfade(u32),
    AutoMix(u32),
}

impl Mode {
    pub(crate) fn parse(text: &str) -> Option<Self> {
        let mut fields = text.split_whitespace();
        let mode = fields.next()?;
        let seconds = fields.next()?.parse::<u32>().ok()?;
        if !(1..=12).contains(&seconds) || fields.next().is_some() {
            return None;
        }
        let duration = seconds * 1000;
        match mode {
            "desactivado" => Some(Self::Off),
            "crossfade" => Some(Self::Crossfade(duration)),
            "automix" => Some(Self::AutoMix(duration)),
            _ => None,
        }
    }

    pub(crate) fn duration_ms(self) -> u32 {
        match self {
            Self::Off => 0,
            Self::Crossfade(ms) | Self::AutoMix(ms) => ms,
        }
    }
}

pub(crate) struct Settings {
    pub(crate) mode: Mode,
    path: Option<PathBuf>,
    last_read: Instant,
}

impl Settings {
    pub(crate) fn new(fallback: Duration) -> Self {
        let path = std::env::var_os("NEOFY_TRANSITIONS_FILE").map(PathBuf::from);
        let mode = if fallback.is_zero() {
            Mode::Off
        } else {
            Mode::Crossfade(fallback.as_millis().min(u128::from(MAX_MIX_MS)) as u32)
        };
        let mut settings = Self {
            mode,
            path,
            last_read: Instant::now(),
        };
        settings.read();
        settings
    }

    fn read(&mut self) {
        if let Some(text) = self
            .path
            .as_ref()
            .and_then(|path| fs::read_to_string(path).ok())
        {
            if let Some(mode) = Mode::parse(&text) {
                self.mode = mode;
            }
        }
    }

    pub(crate) fn refresh(&mut self) -> bool {
        if self.last_read.elapsed() < Duration::from_millis(500) {
            return false;
        }
        self.last_read = Instant::now();
        let previous = self.mode;
        self.read();
        previous != self.mode
    }
}

#[derive(Default)]
pub(crate) struct Envelope {
    frames: VecDeque<(u32, f64)>,
    peak: f64,
    count: usize,
    latest_ms: Option<u32>,
}

impl Envelope {
    // Librespot delivers interleaved stereo PCM in the media sample rate.
    pub(crate) fn add(&mut self, ms: u32, samples: &[f64]) {
        if self.latest_ms.is_some_and(|last| ms.abs_diff(last) > 250) {
            *self = Self::default();
        }
        let per_hop = (crate::SAMPLE_RATE * HOP_MS / 1000) as usize;
        let channels = crate::NUM_CHANNELS as usize;
        for (frame, values) in samples.chunks_exact(channels).enumerate() {
            self.peak = values.iter().fold(self.peak, |a, b| a.max(b.abs()));
            self.count += 1;
            if self.count == per_hop {
                let end = ms + (frame * 1000 / crate::SAMPLE_RATE as usize) as u32;
                let start = end.saturating_sub(HOP_MS - 1);
                self.frames.push_back((start, self.peak));
                if self.frames.len() > HISTORY {
                    self.frames.pop_front();
                }
                self.peak = 0.0;
                self.count = 0;
            }
        }
        let elapsed = samples.len() * 1000 / (channels * crate::SAMPLE_RATE as usize);
        self.latest_ms = Some(ms + elapsed as u32);
    }

    pub(crate) fn intro(&self) -> Option<Intro> {
        let maximum = self
            .frames
            .iter()
            .fold(0.0_f64, |peak, &(_, v)| peak.max(v));
        let threshold = (maximum * 0.05).max(0.008);
        let first = self.frames.iter().find(|frame| frame.1 >= threshold)?.0;
        let beat = self.beat();
        Some(Intro { first, beat })
    }

    fn beat(&self) -> Option<Beat> {
        if self.frames.len() < 140 {
            return None;
        }
        let onsets: Vec<_> = self
            .frames
            .iter()
            .zip(self.frames.iter().skip(1))
            .map(|(a, b)| (b.1 - a.1).max(0.0))
            .collect();
        let norm: f64 = onsets.iter().map(|x| x * x).sum();
        if norm < 0.05 {
            return None;
        }
        let (period, score) = (16..=49)
            .map(|lag| {
                let correlation: f64 = onsets
                    .iter()
                    .zip(onsets.iter().skip(lag))
                    .map(|(a, b)| a * b)
                    .sum();
                (lag, correlation / norm)
            })
            .max_by(|a, b| a.1.total_cmp(&b.1))?;
        if score < 0.30 {
            return None;
        }
        let offset = (0..period)
            .map(|offset| {
                let score: f64 = onsets.iter().skip(offset).step_by(period).sum();
                (offset, score)
            })
            .max_by(|a, b| a.1.total_cmp(&b.1))?
            .0;
        let phase = self.frames[offset + 1].0;
        Some(Beat {
            phase,
            period: period as u32 * HOP_MS,
        })
    }
}

#[derive(Clone, Copy)]
struct Beat {
    phase: u32,
    period: u32,
}

#[derive(Clone, Copy)]
pub(crate) struct Intro {
    pub(crate) first: u32,
    beat: Option<Beat>,
}

pub(crate) fn cue(outgoing: &Envelope, incoming: Intro, end_ms: u32, fallback_ms: u32) -> u32 {
    // Keep a useful overlap when the next recording opens with silence.
    let silence = incoming.first.min(2500);
    let fallback = fallback_ms.saturating_add(silence).min(MAX_MIX_MS);
    let Some((out, inc)) = outgoing.beat().zip(incoming.beat) else {
        return end_ms.saturating_sub(fallback);
    };
    if out.period.abs_diff(inc.period) * 100 > out.period * 4 {
        return end_ms.saturating_sub(fallback);
    }

    let overlap = (out.period * 8 + silence).clamp(MIN_MIX_MS, MAX_MIX_MS);
    let target = i64::from(end_ms.saturating_sub(overlap));
    let period = i64::from(out.period);
    let incoming_phase = (i64::from(inc.phase) - i64::from(incoming.first))
        .rem_euclid(i64::from(inc.period))
        + i64::from(incoming.first);
    let offset = i64::from(out.phase) - incoming_phase;
    let nearest = target + (offset - target + period / 2).rem_euclid(period) - period / 2;
    nearest.clamp(
        i64::from(end_ms.saturating_sub(MAX_MIX_MS)),
        i64::from(end_ms.saturating_sub(MIN_MIX_MS)),
    ) as u32
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pulse_train(start: u32, silence: u32, period: u32) -> Envelope {
        let frames = (0..500)
            .map(|i| {
                let ms = i * HOP_MS;
                let peak = if ms >= silence && (ms - silence) % period == 0 {
                    0.7
                } else {
                    0.0
                };
                (start + ms, peak)
            })
            .collect();
        Envelope {
            frames,
            ..Envelope::default()
        }
    }

    #[test]
    fn reads_all_three_modes_and_enforces_range() {
        assert_eq!(Mode::parse("desactivado 5\n"), Some(Mode::Off));
        assert_eq!(Mode::parse("crossfade 12"), Some(Mode::Crossfade(12000)));
        assert_eq!(Mode::parse("automix 5"), Some(Mode::AutoMix(5000)));
        assert_eq!(Mode::parse("crossfade 13"), None);
        assert_eq!(Mode::parse("automix"), None);
    }

    #[test]
    fn aligns_compatible_beats_and_compensates_a_silent_intro() {
        let outgoing = pulse_train(140_000, 0, 480);
        let incoming = pulse_train(0, 400, 480).intro().unwrap();
        let start = cue(&outgoing, incoming, 151_000, 5000);
        assert_eq!((start + incoming.first - 140_000) % 480, 0);
        assert!((3900..=4500).contains(&(151_000 - start)));
    }

    #[test]
    fn falls_back_to_a_bounded_overlap_without_reliable_rhythm() {
        let incoming = Intro {
            first: 700,
            beat: None,
        };
        assert_eq!(cue(&Envelope::default(), incoming, 150_000, 5000), 144_300);
        assert_eq!(cue(&Envelope::default(), incoming, 150_000, 12000), 138_000);
    }
}
