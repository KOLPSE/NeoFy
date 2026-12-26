use std::{
    fs,
    path::PathBuf,
    time::{Duration, Instant},
};

const MAX_MIX_MS: u32 = 12000;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum Mode {
    #[default]
    Off,
    Crossfade(u32),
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
            // Legacy profiles may still have the old mode in their settings file.
            "crossfade" | "automix" => Some(Self::Crossfade(duration)),
            _ => None,
        }
    }

    pub(crate) fn duration_ms(self) -> u32 {
        match self {
            Self::Off => 0,
            Self::Crossfade(ms) => ms,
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

    pub(crate) fn refresh(&mut self) {
        if self.last_read.elapsed() < Duration::from_millis(500) {
            return;
        }
        self.last_read = Instant::now();
        self.read();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_crossfade_and_off_are_emitted() {
        assert_eq!(Mode::parse("desactivado 5\n"), Some(Mode::Off));
        assert_eq!(Mode::parse("crossfade 12"), Some(Mode::Crossfade(12000)));
        assert_eq!(Mode::parse("automix 5"), Some(Mode::Crossfade(5000)));
        assert_eq!(Mode::parse("automix 13"), None);
        assert_eq!(Mode::parse("crossfade 0"), None);
        assert_eq!(Mode::parse("automix"), None);
        assert_eq!(Mode::parse("other 4"), None);
    }
}
