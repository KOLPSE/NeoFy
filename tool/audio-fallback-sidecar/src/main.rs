use std::collections::{HashMap, VecDeque};
use std::f32::consts::FRAC_PI_2;
use std::io::{self, BufRead, Read, Seek, SeekFrom, Write};
use std::sync::mpsc::{self, Receiver, Sender, TryRecvError};
use std::thread;
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};
use symphonia::core::audio::SampleBuffer;
use symphonia::core::codecs::{Decoder, DecoderOptions, CODEC_TYPE_NULL};
use symphonia::core::errors::Error as SymphoniaError;
use symphonia::core::formats::{FormatOptions, FormatReader, SeekMode, SeekTo};
use symphonia::core::io::{MediaSource, MediaSourceStream};
use symphonia::core::meta::MetadataOptions;
use symphonia::core::probe::Hint;
use symphonia::core::units::Time;

const DEFAULT_OUTPUT_SAMPLE_RATE: u32 = 48_000;
const OUTPUT_CHANNELS: usize = 2;
const CHUNK_SIZE: usize = 128 * 1024;
const MAX_CACHED_CHUNKS: usize = 12;
const FRAME_BLOCK_FRAMES: usize = 960; // ~20 ms a 48 kHz

fn shared_http_agent() -> ureq::Agent {
    static AGENT: std::sync::OnceLock<ureq::Agent> = std::sync::OnceLock::new();
    AGENT
        .get_or_init(|| {
            ureq::AgentBuilder::new()
                .timeout_connect(Duration::from_secs(6))
                .timeout_read(Duration::from_secs(12))
                .build()
        })
        .clone()
}

#[derive(Debug, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
enum Command {
    Play {
        url: String,
        track_id: String,
        #[serde(default)]
        start_ms: u64,
        #[serde(default)]
        user_agent: Option<String>,
        #[serde(default)]
        mime_type: Option<String>,
    },
    PrepareCrossfade {
        request_id: u64,
        url: String,
        track_id: String,
        user_agent: Option<String>,
        mime_type: Option<String>,
    },
    Crossfade {
        url: String,
        track_id: String,
        #[serde(default)]
        start_ms: u64,
        #[serde(default)]
        duration_ms: u32,
    },
    Pause,
    Resume,
    Seek {
        position_ms: u64,
    },
    SetVolume {
        volume: u8,
        #[serde(default)]
        muted: bool,
    },
    SetCrossfade {
        #[serde(default)]
        enabled: bool,
        #[serde(default)]
        duration_ms: u32,
    },
    Stop,
    Quit,
}

#[derive(Debug, Serialize, PartialEq)]
#[serde(tag = "event", rename_all = "snake_case")]
enum OutEvent {
    Ready,
    Prepared { request_id: u64, success: bool },
    State {
        status: &'static str,
        track_id: String,
        position_ms: u64,
        duration_ms: u64,
        crossfade_active: bool,
        /// Tiempo que tarda lo ya decodificado en oírse (búfer de la salida).
        /// La posición real que oye el usuario es `position_ms - output_latency_ms`.
        #[serde(default)]
        output_latency_ms: u64,
    },
    Ended {
        track_id: String,
    },
    Error {
        track_id: String,
        code: String,
        message: String,
    },
}

fn emit_event(event: &OutEvent) {
    if let Ok(line) = serde_json::to_string(event) {
        let stdout = io::stdout();
        let mut handle = stdout.lock();
        let _ = writeln!(handle, "{line}");
        let _ = handle.flush();
    }
}

#[derive(Debug, Clone)]
enum StreamOpenError {
    HttpStatus(u16, String),
    Io(String),
    Decode(String),
}

impl StreamOpenError {
    fn from_probe_error(err: &symphonia::core::errors::Error) -> Self {
        let msg = format!("Probe fallo: {err}");
        if Self::es_http_403(&msg) {
            Self::HttpStatus(403, msg)
        } else {
            Self::Decode(msg)
        }
    }

    fn es_http_403(msg: &str) -> bool {
        msg.contains("HTTP 403") || msg.contains("403:") || msg.contains("403 Forbidden")
    }

    fn code(&self) -> String {
        match self {
            Self::HttpStatus(403, _) => "http_403".to_string(),
            Self::HttpStatus(code, _) => format!("http_{code}"),
            Self::Io(msg) | Self::Decode(msg) if Self::es_http_403(msg) => "http_403".to_string(),
            Self::Io(_) => "io_error".to_string(),
            Self::Decode(_) => "decode_error".to_string(),
        }
    }

    fn message(&self) -> String {
        match self {
            Self::HttpStatus(code, msg) => format!("HTTP {code}: {msg}"),
            Self::Io(msg) | Self::Decode(msg) => msg.clone(),
        }
    }
}

/// Fuente HTTP seekable basada en peticiones `Range` de 256 KiB con cache LRU
/// acotada en memoria (~4 MiB maximo) para evitar descargas completas en RAM.
struct HttpRangeSource {
    agent: ureq::Agent,
    url: String,
    user_agent: String,
    pos: u64,
    total_len: Option<u64>,
    seekable: bool,
    chunks: HashMap<u64, Vec<u8>>,
    lru: VecDeque<u64>,
}

impl HttpRangeSource {
    fn open(url: String, user_agent: String) -> Result<Self, StreamOpenError> {
        let agent = shared_http_agent();
        let mut source = Self {
            agent,
            url,
            user_agent,
            pos: 0,
            total_len: None,
            seekable: true,
            chunks: HashMap::with_capacity(MAX_CACHED_CHUNKS),
            lru: VecDeque::with_capacity(MAX_CACHED_CHUNKS),
        };
        // Precalentar el primer bloque (cabeceras M4A/moov y longitud total).
        source.fetch_chunk(0)?;
        Ok(source)
    }

    fn insert_chunk(&mut self, idx: u64, data: Vec<u8>) {
        if !self.chunks.contains_key(&idx) {
            if self.chunks.len() >= MAX_CACHED_CHUNKS {
                while let Some(evict) = self.lru.pop_front() {
                    if evict == 0 {
                        // Mantener chunk 0 ayuda a probes/seeks rapidos en MP4.
                        self.lru.push_back(evict);
                        if self.lru.len() == 1 {
                            break;
                        }
                        continue;
                    }
                    self.chunks.remove(&evict);
                    break;
                }
            }
            self.lru.push_back(idx);
        }
        self.chunks.insert(idx, data);
    }

    fn fetch_chunk(&mut self, idx: u64) -> Result<(), StreamOpenError> {
        if self.chunks.contains_key(&idx) {
            return Ok(());
        }
        let start = idx * CHUNK_SIZE as u64;
        if let Some(total) = self.total_len {
            if start >= total {
                return Ok(());
            }
        }
        let end = match self.total_len {
            Some(total) => (start + CHUNK_SIZE as u64 - 1).min(total.saturating_sub(1)),
            None => start + CHUNK_SIZE as u64 - 1,
        };

        let range_hdr = format!("bytes={start}-{end}");
        let resp = self
            .agent
            .get(&self.url)
            .set("User-Agent", &self.user_agent)
            .set("Range", &range_hdr)
            .set("Accept", "*/*")
            .set("Accept-Encoding", "identity")
            .call();

        let response = match resp {
            Ok(r) => r,
            Err(ureq::Error::Status(416, _)) => {
                // Fin de stream o rango fuera de tamano real.
                return Ok(());
            }
            Err(ureq::Error::Status(code, r)) => {
                let msg = r.status_text().to_string();
                return Err(StreamOpenError::HttpStatus(code, msg));
            }
            Err(ureq::Error::Transport(t)) => {
                return Err(StreamOpenError::Io(t.to_string()));
            }
        };

        let status = response.status();
        if let Some(cr) = response.header("Content-Range") {
            if let Some(total) = parse_content_range_total(cr) {
                self.total_len = Some(total);
            }
        } else if status == 200 {
            if let Some(cl) = response
                .header("Content-Length")
                .and_then(|s| s.trim().parse::<u64>().ok())
            {
                self.total_len = Some(cl);
            }
        }

        let mut data = Vec::with_capacity(CHUNK_SIZE.min(262_144));
        if let Err(e) = response.into_reader().take((CHUNK_SIZE * 4) as u64).read_to_end(&mut data) {
            return Err(StreamOpenError::Io(e.to_string()));
        }

        if status == 200 && idx == 0 && data.len() > CHUNK_SIZE {
            // El servidor ignoro Range y devolvio multiples chunks: troceamos todo lo leido.
            self.seekable = self.total_len.is_some();
            for (offset_idx, slice) in data.chunks(CHUNK_SIZE).enumerate() {
                self.insert_chunk(offset_idx as u64, slice.to_vec());
            }
            return Ok(());
        }

        self.insert_chunk(idx, data);
        Ok(())
    }
}

fn parse_content_range_total(header: &str) -> Option<u64> {
    let slash = header.rfind('/')?;
    let tail = header[slash + 1..].trim();
    if tail == "*" {
        None
    } else {
        tail.parse::<u64>().ok()
    }
}

impl Read for HttpRangeSource {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        if let Some(total) = self.total_len {
            if self.pos >= total {
                return Ok(0);
            }
        }

        let chunk_idx = self.pos / CHUNK_SIZE as u64;
        if let Err(e) = self.fetch_chunk(chunk_idx) {
            return Err(io::Error::new(io::ErrorKind::Other, e.message()));
        }

        let Some(chunk) = self.chunks.get(&chunk_idx) else {
            return Ok(0);
        };
        let within = (self.pos % CHUNK_SIZE as u64) as usize;
        if within >= chunk.len() {
            return Ok(0);
        }

        let avail = &chunk[within..];
        let to_copy = avail.len().min(buf.len());
        buf[..to_copy].copy_from_slice(&avail[..to_copy]);
        self.pos += to_copy as u64;
        Ok(to_copy)
    }
}

impl Seek for HttpRangeSource {
    fn seek(&mut self, style: SeekFrom) -> io::Result<u64> {
        let next_pos: i64 = match style {
            SeekFrom::Start(offset) => offset as i64,
            SeekFrom::Current(delta) => self.pos as i64 + delta,
            SeekFrom::End(delta) => {
                let total = self.total_len.ok_or_else(|| {
                    io::Error::new(io::ErrorKind::Unsupported, "Longitud desconocida")
                })?;
                total as i64 + delta
            }
        };
        if next_pos < 0 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "Posicion negativa",
            ));
        }
        self.pos = next_pos as u64;
        Ok(self.pos)
    }
}

impl MediaSource for HttpRangeSource {
    fn is_seekable(&self) -> bool {
        self.seekable
    }

    fn byte_len(&self) -> Option<u64> {
        self.total_len
    }
}

/// Remuestreador lineal ligero de pares estereo `src_rate -> dst_rate`.
struct StereoResampler {
    src_rate: u32,
    dst_rate: u32,
    frac_pos: f64,
    prev_l: f32,
    prev_r: f32,
    has_prev: bool,
}

impl StereoResampler {
    fn new(src_rate: u32, dst_rate: u32) -> Self {
        Self {
            src_rate: src_rate.max(8_000),
            dst_rate: dst_rate.max(8_000),
            frac_pos: 0.0,
            prev_l: 0.0,
            prev_r: 0.0,
            has_prev: false,
        }
    }

    fn reset(&mut self) {
        self.frac_pos = 0.0;
        self.prev_l = 0.0;
        self.prev_r = 0.0;
        self.has_prev = false;
    }

    fn push_stereo(&mut self, input_stereo: &[f32], out: &mut VecDeque<f32>) {
        if input_stereo.len() < 2 {
            return;
        }
        if self.src_rate == self.dst_rate {
            out.extend(input_stereo.iter().copied());
            return;
        }

        let step = self.src_rate as f64 / self.dst_rate as f64;
        let frames = input_stereo.len() / 2;

        if !self.has_prev {
            self.prev_l = input_stereo[0];
            self.prev_r = input_stereo[1];
            self.has_prev = true;
            self.frac_pos = 0.0;
        }

        // Interpolacion lineal entre prev (indice -1) y frames [0..frames).
        let mut cursor = self.frac_pos;
        while cursor < frames as f64 {
            let idx = cursor.floor() as isize;
            let t = (cursor - idx as f64) as f32;

            let (l0, r0) = if idx < 0 {
                (self.prev_l, self.prev_r)
            } else {
                let base = (idx as usize) * 2;
                (input_stereo[base], input_stereo[base + 1])
            };

            let next_idx = idx + 1;
            if next_idx >= frames as isize {
                break;
            }
            let base1 = (next_idx as usize) * 2;
            let l1 = input_stereo[base1];
            let r1 = input_stereo[base1 + 1];

            out.push_back(l0 + (l1 - l0) * t);
            out.push_back(r0 + (r1 - r0) * t);
            cursor += step;
        }

        self.frac_pos = cursor - frames as f64;
        let last = (frames - 1) * 2;
        self.prev_l = input_stereo[last];
        self.prev_r = input_stereo[last + 1];
    }
}

struct AudioDeck {
    track_id: String,
    format: Box<dyn FormatReader>,
    decoder: Box<dyn Decoder>,
    track_idx: u32,
    sample_rate: u32,
    output_sample_rate: u32,
    channels: usize,
    resampler: StereoResampler,
    sample_buf: Option<SampleBuffer<f32>>,
    stereo_scratch: Vec<f32>,
    pending_pcm: VecDeque<f32>,
    duration_ms: u64,
    position_frames: u64,
    eof: bool,
}

impl AudioDeck {
    fn from_source(
        track_id: String,
        source: Box<dyn MediaSource>,
        hint_ext: Option<&str>,
        output_sample_rate: u32,
        start_ms: u64,
    ) -> Result<Self, StreamOpenError> {
        let mut hint = Hint::new();
        if let Some(ext) = hint_ext {
            hint.with_extension(ext);
        }

        let mss = MediaSourceStream::new(source, Default::default());
        let probed = symphonia::default::get_probe()
            .format(
                &hint,
                mss,
                &FormatOptions {
                    enable_gapless: true,
                    ..Default::default()
                },
                &MetadataOptions::default(),
            )
            .map_err(|e| StreamOpenError::from_probe_error(&e))?;

        let format = probed.format;
        let track = format
            .tracks()
            .iter()
            .find(|t| t.codec_params.codec != CODEC_TYPE_NULL)
            .ok_or_else(|| StreamOpenError::Decode("Sin pista de audio".to_string()))?;

        let track_idx = track.id;
        let sample_rate = track.codec_params.sample_rate.unwrap_or(44_100);
        let channels = track
            .codec_params
            .channels
            .map(|c| c.count())
            .unwrap_or(2)
            .max(1);

        let duration_ms = match (track.codec_params.n_frames, track.codec_params.time_base) {
            (Some(frames), Some(tb)) => {
                let time = tb.calc_time(frames);
                time.seconds * 1000 + (time.frac * 1000.0).round() as u64
            }
            (Some(frames), None) => (frames * 1000) / sample_rate as u64,
            _ => 0,
        };

        let decoder = symphonia::default::get_codecs()
            .make(&track.codec_params, &DecoderOptions::default())
            .map_err(|e| StreamOpenError::Decode(format!("Codec no soportado: {e}")))?;

        let target_rate = output_sample_rate.max(8_000);
        let mut deck = Self {
            track_id,
            format,
            decoder,
            track_idx,
            sample_rate,
            output_sample_rate: target_rate,
            channels,
            resampler: StereoResampler::new(sample_rate, target_rate),
            sample_buf: None,
            stereo_scratch: Vec::with_capacity(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS * 2),
            pending_pcm: VecDeque::with_capacity(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS * 4),
            duration_ms,
            position_frames: 0,
            eof: false,
        };

        if start_ms > 0 {
            let _ = deck.seek(start_ms);
        }

        Ok(deck)
    }

    fn set_output_sample_rate(&mut self, output_sample_rate: u32) {
        let new_rate = output_sample_rate.max(8_000);
        if new_rate == self.output_sample_rate {
            return;
        }
        self.position_frames =
            (self.position_frames * new_rate as u64) / self.output_sample_rate as u64;
        self.output_sample_rate = new_rate;
        self.resampler = StereoResampler::new(self.sample_rate, new_rate);
        self.pending_pcm.clear();
    }

    fn position_ms(&self) -> u64 {
        (self.position_frames * 1000) / self.output_sample_rate.max(1) as u64
    }

    fn seek(&mut self, position_ms: u64) -> Result<(), String> {
        let secs = position_ms / 1000;
        let frac = (position_ms % 1000) as f64 / 1000.0;
        self.format
            .seek(
                SeekMode::Accurate,
                SeekTo::Time {
                    time: Time::new(secs, frac),
                    track_id: Some(self.track_idx),
                },
            )
            .map_err(|e| format!("Seek fallo: {e}"))?;
        self.decoder.reset();
        self.resampler.reset();
        self.pending_pcm.clear();
        self.eof = false;
        self.position_frames = (position_ms * self.output_sample_rate as u64) / 1000;
        Ok(())
    }

    fn decode_until(&mut self, needed_samples: usize) -> Result<(), String> {
        while self.pending_pcm.len() < needed_samples && !self.eof {
            let packet = match self.format.next_packet() {
                Ok(p) => p,
                Err(SymphoniaError::IoError(e))
                    if e.kind() == io::ErrorKind::UnexpectedEof =>
                {
                    self.eof = true;
                    break;
                }
                Err(SymphoniaError::ResetRequired) => {
                    self.decoder.reset();
                    continue;
                }
                Err(e) => return Err(format!("Lectura de paquete fallo: {e}")),
            };

            if packet.track_id() != self.track_idx {
                continue;
            }

            let decoded = match self.decoder.decode(&packet) {
                Ok(buf) => buf,
                Err(SymphoniaError::DecodeError(_)) => continue,
                Err(SymphoniaError::IoError(_)) => {
                    self.eof = true;
                    break;
                }
                Err(e) => return Err(format!("Decodificacion fallo: {e}")),
            };

            let spec = *decoded.spec();
            let frames = decoded.frames();
            if frames == 0 {
                continue;
            }
            let src_channels = spec.channels.count().max(1);
            let src_rate = spec.rate.max(8_000);
            if src_rate != self.sample_rate {
                self.sample_rate = src_rate;
                self.resampler = StereoResampler::new(src_rate, self.output_sample_rate);
            }

            let cap = decoded.capacity();
            let needs_realloc = match self.sample_buf.as_ref() {
                Some(b) => b.capacity() < cap * src_channels,
                None => true,
            };
            if needs_realloc {
                self.sample_buf = Some(SampleBuffer::<f32>::new(cap as u64, spec));
            }
            let sample_buf = self.sample_buf.as_mut().unwrap();
            sample_buf.copy_interleaved_ref(decoded);
            let samples = sample_buf.samples();

            fold_to_stereo(
                samples,
                src_channels.min(self.channels.max(src_channels)),
                &mut self.stereo_scratch,
            );
            self.resampler
                .push_stereo(&self.stereo_scratch, &mut self.pending_pcm);
        }
        Ok(())
    }

    /// Extrae hasta `frames` estereo a `out` (devuelve numero de frames reales).
    fn read_frames(&mut self, frames: usize, out: &mut Vec<f32>) -> Result<usize, String> {
        out.clear();
        let wanted_samples = frames * OUTPUT_CHANNELS;
        self.decode_until(wanted_samples)?;

        let avail = self.pending_pcm.len().min(wanted_samples);
        let actual_frames = avail / OUTPUT_CHANNELS;
        let take_samples = actual_frames * OUTPUT_CHANNELS;
        out.extend(self.pending_pcm.drain(..take_samples));
        self.position_frames += actual_frames as u64;
        Ok(actual_frames)
    }
}

fn fold_to_stereo(samples: &[f32], channels: usize, out: &mut Vec<f32>) {
    out.clear();
    if channels == 2 {
        out.extend_from_slice(samples);
        return;
    }
    if channels == 1 {
        out.reserve(samples.len() * 2);
        for &s in samples {
            out.push(s);
            out.push(s);
        }
        return;
    }
    let frames = samples.len() / channels.max(1);
    out.reserve(frames * 2);
    for frame in samples.chunks_exact(channels) {
        out.push(frame[0]);
        out.push(frame[1]);
    }
}

fn equal_power_gains(t: f32) -> (f32, f32) {
    let clamped = t.clamp(0.0, 1.0);
    let angle = clamped * FRAC_PI_2;
    (angle.cos(), angle.sin())
}

fn perceptual_volume_gain(volume_pct: u8, muted: bool) -> f32 {
    if muted || volume_pct == 0 {
        return 0.0;
    }
    let norm = (volume_pct.min(100) as f32) / 100.0;
    norm * norm
}

struct CrossfadeMix {
    incoming: AudioDeck,
    total_frames: u64,
    elapsed_frames: u64,
}

trait AudioSink {
    fn sample_rate(&self) -> u32;
    fn write_stereo_f32(&mut self, samples: &[f32]) -> Result<(), String>;

    /// Latencia estimada entre escribir una muestra y que suene.
    fn output_latency_ms(&self) -> u64 {
        0
    }
}

#[cfg(target_os = "linux")]
struct LinuxPulseSink {
    simple: libpulse_simple_binding::Simple,
    byte_scratch: Vec<u8>,
}

#[cfg(target_os = "linux")]
impl LinuxPulseSink {
    fn open() -> Result<Self, String> {
        use libpulse_binding as pulse;
        let spec = pulse::sample::Spec {
            format: pulse::sample::Format::F32le,
            channels: OUTPUT_CHANNELS as u8,
            rate: DEFAULT_OUTPUT_SAMPLE_RATE,
        };
        let simple = libpulse_simple_binding::Simple::new(
            None,
            "NeoFy",
            pulse::stream::Direction::Playback,
            None,
            "Reproduccion",
            &spec,
            None,
            None,
        )
        .map_err(|e| format!("PulseAudio fallo: {e}"))?;
        Ok(Self {
            simple,
            byte_scratch: Vec::with_capacity(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS * 4),
        })
    }
}

#[cfg(target_os = "linux")]
impl AudioSink for LinuxPulseSink {
    fn sample_rate(&self) -> u32 {
        DEFAULT_OUTPUT_SAMPLE_RATE
    }

    fn write_stereo_f32(&mut self, samples: &[f32]) -> Result<(), String> {
        self.byte_scratch.clear();
        self.byte_scratch.reserve(samples.len() * 4);
        for &s in samples {
            self.byte_scratch.extend_from_slice(&s.to_le_bytes());
        }
        self.simple
            .write(&self.byte_scratch)
            .map_err(|e| format!("PulseAudio write fallo: {e}"))
    }

    fn output_latency_ms(&self) -> u64 {
        self.simple
            .get_latency()
            .map(|l| l.0 / 1000)
            .unwrap_or(0)
    }
}

#[allow(dead_code)]
fn push_stereo_to_ring(
    ring: &std::sync::Mutex<VecDeque<f32>>,
    max_ring_samples: usize,
    disconnected: &std::sync::atomic::AtomicBool,
    samples: &[f32],
    timeout: Duration,
) -> Result<(), String> {
    use std::sync::atomic::Ordering;
    let deadline = Instant::now() + timeout;
    loop {
        if disconnected.load(Ordering::Relaxed) {
            return Err("Dispositivo de audio desconectado".to_string());
        }
        {
            let mut guard = ring.lock().map_err(|_| "Ring de audio bloqueado".to_string())?;
            if guard.len() <= max_ring_samples {
                guard.extend(samples.iter().copied());
                return Ok(());
            }
        }
        if Instant::now() >= deadline {
            return Err("Dispositivo de audio no responde o fue desconectado".to_string());
        }
        thread::sleep(Duration::from_millis(8));
    }
}

#[cfg(not(target_os = "linux"))]
struct CpalAudioSink {
    _stream: cpal::Stream,
    ring: std::sync::Arc<std::sync::Mutex<VecDeque<f32>>>,
    disconnected: std::sync::Arc<std::sync::atomic::AtomicBool>,
    max_ring_samples: usize,
    sample_rate: u32,
}

#[cfg(not(target_os = "linux"))]
impl CpalAudioSink {
    fn open() -> Result<Self, String> {
        use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
        use std::sync::atomic::{AtomicBool, Ordering};
        use std::sync::{Arc, Mutex};
        let host = cpal::default_host();
        let device = host
            .default_output_device()
            .ok_or_else(|| "Sin dispositivo de salida de audio".to_string())?;
        let default_cfg = device
            .default_output_config()
            .map_err(|e| format!("Config de audio no disponible: {e}"))?;
        let channels = default_cfg.channels().max(1) as usize;
        let sample_rate = default_cfg.sample_rate().0.max(8_000);
        let ring = Arc::new(Mutex::new(VecDeque::with_capacity(
            sample_rate as usize * OUTPUT_CHANNELS,
        )));
        let disconnected = Arc::new(AtomicBool::new(false));
        let ring_cb = ring.clone();
        let disconnected_cb = disconnected.clone();
        let config: cpal::StreamConfig = default_cfg.clone().into();
        let err_fn = move |err| {
            disconnected_cb.store(true, Ordering::Relaxed);
            eprintln!("cpal stream error: {err}");
        };
        let stream = match default_cfg.sample_format() {
            cpal::SampleFormat::F32 => device.build_output_stream(
                &config,
                move |data: &mut [f32], _| {
                    if let Ok(mut guard) = ring_cb.lock() {
                        for frame in data.chunks_mut(channels) {
                            let l = guard.pop_front().unwrap_or(0.0);
                            let r = guard.pop_front().unwrap_or(l);
                            if channels == 1 {
                                frame[0] = (l + r) * 0.5;
                            } else {
                                frame[0] = l;
                                frame[1] = r;
                                for extra in &mut frame[2..] {
                                    *extra = 0.0;
                                }
                            }
                        }
                    }
                },
                err_fn,
                None,
            ),
            cpal::SampleFormat::I16 => device.build_output_stream(
                &config,
                move |data: &mut [i16], _| {
                    if let Ok(mut guard) = ring_cb.lock() {
                        for frame in data.chunks_mut(channels) {
                            let l = (guard.pop_front().unwrap_or(0.0).clamp(-1.0, 1.0) * 32767.0)
                                as i16;
                            let r = (guard.pop_front().unwrap_or(0.0).clamp(-1.0, 1.0) * 32767.0)
                                as i16;
                            if channels == 1 {
                                frame[0] = ((l as i32 + r as i32) / 2) as i16;
                            } else {
                                frame[0] = l;
                                frame[1] = r;
                                for extra in &mut frame[2..] {
                                    *extra = 0;
                                }
                            }
                        }
                    }
                },
                err_fn,
                None,
            ),
            other => {
                return Err(format!("Formato de muestra no soportado: {other:?}"));
            }
        }
        .map_err(|e| format!("No se pudo abrir salida de audio: {e}"))?;

        stream
            .play()
            .map_err(|e| format!("No se pudo iniciar stream: {e}"))?;

        Ok(Self {
            _stream: stream,
            ring,
            disconnected,
            max_ring_samples: sample_rate as usize * OUTPUT_CHANNELS / 5,
            sample_rate,
        })
    }
}

#[cfg(not(target_os = "linux"))]
impl AudioSink for CpalAudioSink {
    fn sample_rate(&self) -> u32 {
        self.sample_rate
    }

    fn write_stereo_f32(&mut self, samples: &[f32]) -> Result<(), String> {
        push_stereo_to_ring(
            &self.ring,
            self.max_ring_samples,
            &self.disconnected,
            samples,
            Duration::from_secs(2),
        )
    }

    fn output_latency_ms(&self) -> u64 {
        // Lo que espera en el anillo aún no ha llegado al dispositivo.
        let pendientes = self.ring.lock().map(|g| g.len()).unwrap_or(0);
        (pendientes as u64 * 1000) / (self.sample_rate as u64 * OUTPUT_CHANNELS as u64).max(1)
    }
}

fn open_default_sink() -> Result<Box<dyn AudioSink>, String> {
    #[cfg(target_os = "linux")]
    {
        Ok(Box::new(LinuxPulseSink::open()?))
    }
    #[cfg(not(target_os = "linux"))]
    {
        Ok(Box::new(CpalAudioSink::open()?))
    }
}

fn hint_ext_from_mime(mime: Option<&str>) -> Option<&'static str> {
    let m = mime?.to_ascii_lowercase();
    if m.contains("mp4") || m.contains("m4a") || m.contains("aac") {
        Some("m4a")
    } else if m.contains("webm") || m.contains("vorbis") {
        Some("webm")
    } else if m.contains("mpeg") || m.contains("mp3") {
        Some("mp3")
    } else if m.contains("flac") {
        Some("flac")
    } else if m.contains("wav") {
        Some("wav")
    } else {
        None
    }
}

fn spawn_stdin_reader(tx: Sender<Command>) {
    thread::spawn(move || {
        let stdin = io::stdin();
        for line in stdin.lock().lines() {
            let Ok(raw) = line else {
                let _ = tx.send(Command::Quit);
                break;
            };
            let trimmed = raw.trim();
            if trimmed.is_empty() {
                continue;
            }
            if let Ok(cmd) = serde_json::from_str::<Command>(trimmed) {
                let is_quit = matches!(cmd, Command::Quit);
                if tx.send(cmd).is_err() || is_quit {
                    break;
                }
            }
        }
        let _ = tx.send(Command::Quit);
    });
}

fn open_http_deck(
    track_id: String,
    url: String,
    start_ms: u64,
    user_agent: Option<String>,
    mime_type: Option<String>,
    output_sample_rate: u32,
) -> Result<AudioDeck, StreamOpenError> {
    let ua = user_agent.unwrap_or_else(|| {
        "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/134.0.0.0 Safari/537.36"
            .to_string()
    });
    let source = HttpRangeSource::open(url, ua)?;
    let ext = hint_ext_from_mime(mime_type.as_deref()).or(Some("m4a"));
    AudioDeck::from_source(track_id, Box::new(source), ext, output_sample_rate, start_ms)
}

// Abrir la conexión y decodificar el primer bloque fuera del hilo de audio.
// Al sustituir el receptor se descarta cualquier precarga antigua.
struct PreparedDeck {
    track_id: String,
    url: String,
    receiver: Receiver<AudioDeck>,
}

fn overlap_frames(outgoing: &AudioDeck, incoming: &AudioDeck, fade_ms: u32) -> u64 {
    let mut ms = u64::from(fade_ms);
    if outgoing.duration_ms > 0 {
        ms = ms.min(outgoing.duration_ms.saturating_sub(outgoing.position_ms()));
    }
    if incoming.duration_ms > 0 {
        ms = ms.min(incoming.duration_ms / 2);
    }
    (ms * u64::from(outgoing.output_sample_rate) / 1000).max(1)
}

fn ensure_sink(
    sink: &mut Option<Box<dyn AudioSink>>,
    output_rate: &mut u32,
) -> Result<(), String> {
    if sink.is_none() {
        let opened = open_default_sink()?;
        *output_rate = opened.sample_rate().max(8_000);
        *sink = Some(opened);
    }
    Ok(())
}

/// Escribe en la salida y, si se ha caído, la abre de nuevo una vez. Una
/// conexión que falla no se recupera sola: conservarla dejaba mudas todas las
/// pistas siguientes aunque el servidor de sonido hubiera vuelto.
fn write_or_reopen(
    sink: &mut Option<Box<dyn AudioSink>>,
    output_rate: &mut u32,
    samples: &[f32],
    open: impl FnOnce() -> Result<Box<dyn AudioSink>, String>,
) -> Result<(), String> {
    if let Some(current) = sink.as_mut() {
        if current.write_stereo_f32(samples).is_ok() {
            return Ok(());
        }
        *sink = None;
    }
    let mut reopened = open()?;
    reopened.write_stereo_f32(samples)?;
    *output_rate = reopened.sample_rate().max(8_000);
    *sink = Some(reopened);
    Ok(())
}

fn run_loop(rx: Receiver<Command>) {
    emit_event(&OutEvent::Ready);

    let mut sink: Option<Box<dyn AudioSink>> = None;
    let mut output_rate: u32 = DEFAULT_OUTPUT_SAMPLE_RATE;
    let mut active: Option<AudioDeck> = None;
    let mut crossfade: Option<CrossfadeMix> = None;
    let mut prepared: Option<PreparedDeck> = None;
    let mut paused = false;
    let mut volume_pct: u8 = 100;
    let mut muted = false;
    let mut default_crossfade_ms: u32 = 0;

    let mut scratch_a = Vec::with_capacity(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS);
    let mut scratch_b = Vec::with_capacity(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS);
    let mut mixed = Vec::with_capacity(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS);
    let mut last_emit = Instant::now();

    loop {
        // Drenar comandos pendientes antes de procesar el siguiente bloque de audio.
        loop {
            let cmd = if active.is_some() && !paused {
                match rx.try_recv() {
                    Ok(c) => c,
                    Err(TryRecvError::Empty) => break,
                    Err(TryRecvError::Disconnected) => return,
                }
            } else {
                match rx.recv() {
                    Ok(c) => c,
                    Err(_) => return,
                }
            };

            match cmd {
                Command::Quit => return,
                Command::Stop => {
                    prepared = None;
                    active = None;
                    crossfade = None;
                    paused = false;
                    emit_event(&OutEvent::State {
                        status: "stopped",
                        track_id: String::new(),
                        position_ms: 0,
                        duration_ms: 0,
                        crossfade_active: false,
                    output_latency_ms: 0,
                    });
                }
                Command::Pause => {
                    paused = true;
                    if let Some(cf) = crossfade.as_ref() {
                        emit_event(&OutEvent::State {
                            status: "paused",
                            track_id: cf.incoming.track_id.clone(),
                            position_ms: cf.incoming.position_ms(),
                            duration_ms: cf.incoming.duration_ms,
                            crossfade_active: true,
                    output_latency_ms: 0,
                        });
                    } else if let Some(deck) = active.as_ref() {
                        emit_event(&OutEvent::State {
                            status: "paused",
                            track_id: deck.track_id.clone(),
                            position_ms: deck.position_ms(),
                            duration_ms: deck.duration_ms,
                            crossfade_active: false,
                    output_latency_ms: 0,
                        });
                    }
                }
                Command::Resume => {
                    paused = false;
                    if let Some(cf) = crossfade.as_ref() {
                        emit_event(&OutEvent::State {
                            status: "playing",
                            track_id: cf.incoming.track_id.clone(),
                            position_ms: cf.incoming.position_ms(),
                            duration_ms: cf.incoming.duration_ms,
                            crossfade_active: true,
                    output_latency_ms: 0,
                        });
                    } else if let Some(deck) = active.as_ref() {
                        emit_event(&OutEvent::State {
                            status: "playing",
                            track_id: deck.track_id.clone(),
                            position_ms: deck.position_ms(),
                            duration_ms: deck.duration_ms,
                            crossfade_active: false,
                    output_latency_ms: 0,
                        });
                    }
                }
                Command::SetVolume {
                    volume,
                    muted: is_muted,
                } => {
                    volume_pct = volume.min(100);
                    muted = is_muted;
                }
                Command::SetCrossfade {
                    enabled,
                    duration_ms,
                } => {
                    default_crossfade_ms = if enabled { duration_ms } else { 0 };
                    if !enabled {
                        prepared = None;
                    }
                }
                Command::Seek { position_ms } => {
                    if let Some(mut cf) = crossfade.take() {
                        match cf.incoming.seek(position_ms) {
                            Ok(()) => {
                                let tid = cf.incoming.track_id.clone();
                                let pos = cf.incoming.position_ms();
                                let dur = cf.incoming.duration_ms;
                                active = Some(cf.incoming);
                                emit_event(&OutEvent::State {
                                    status: if paused { "paused" } else { "playing" },
                                    track_id: tid,
                                    position_ms: pos,
                                    duration_ms: dur,
                                    crossfade_active: false,
                    output_latency_ms: 0,
                                });
                            }
                            Err(msg) => {
                                emit_event(&OutEvent::Error {
                                    track_id: cf.incoming.track_id.clone(),
                                    code: "seek_error".to_string(),
                                    message: msg,
                                });
                                crossfade = Some(cf);
                            }
                        }
                    } else if let Some(deck) = active.as_mut() {
                        match deck.seek(position_ms) {
                            Ok(()) => emit_event(&OutEvent::State {
                                status: if paused { "paused" } else { "playing" },
                                track_id: deck.track_id.clone(),
                                position_ms: deck.position_ms(),
                                duration_ms: deck.duration_ms,
                                crossfade_active: false,
                    output_latency_ms: 0,
                            }),
                            Err(msg) => emit_event(&OutEvent::Error {
                                track_id: deck.track_id.clone(),
                                code: "seek_error".to_string(),
                                message: msg,
                            }),
                        }
                    }
                }
                Command::PrepareCrossfade {
                    request_id, url, track_id, user_agent, mime_type,
                } => {
                    let (tx, receiver) = mpsc::channel();
                    prepared = Some(PreparedDeck {
                        track_id: track_id.clone(),
                        url: url.clone(),
                        receiver,
                    });
                    thread::spawn(move || {
                        let deck = open_http_deck(
                            track_id, url, 0, user_agent, mime_type, output_rate,
                        );
                        let success = deck.is_ok_and(|mut deck| {
                            deck.decode_until(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS).is_ok()
                                && !deck.pending_pcm.is_empty()
                                && tx.send(deck).is_ok()
                        });
                        emit_event(&OutEvent::Prepared { request_id, success });
                    });
                }
                Command::Play {
                    url,
                    track_id,
                    start_ms,
                    user_agent,
                    mime_type,
                } => {
                    prepared = None;
                    crossfade = None;
                    paused = false;
                    emit_event(&OutEvent::State {
                        status: "buffering",
                        track_id: track_id.clone(),
                        position_ms: start_ms,
                        duration_ms: 0,
                        crossfade_active: false,
                    output_latency_ms: 0,
                    });
                    if let Err(msg) = ensure_sink(&mut sink, &mut output_rate) {
                        active = None;
                        emit_event(&OutEvent::Error {
                            track_id,
                            code: "audio_device_error".to_string(),
                            message: msg,
                        });
                        continue;
                    }
                    match open_http_deck(
                        track_id.clone(),
                        url,
                        start_ms,
                        user_agent,
                        mime_type,
                        output_rate,
                    ) {
                        Ok(deck) => {
                            let dur = deck.duration_ms;
                            let pos = deck.position_ms();
                            active = Some(deck);
                            emit_event(&OutEvent::State {
                                status: "playing",
                                track_id,
                                position_ms: pos,
                                duration_ms: dur,
                                crossfade_active: false,
                    output_latency_ms: 0,
                            });
                            last_emit = Instant::now();
                        }
                        Err(err) => {
                            active = None;
                            emit_event(&OutEvent::Error {
                                track_id,
                                code: err.code(),
                                message: err.message(),
                            });
                        }
                    }
                }
                Command::Crossfade {
                    url,
                    track_id,
                    start_ms,
                    duration_ms,
                } => {
                    let fade_ms = if duration_ms > 0 {
                        duration_ms
                    } else {
                        default_crossfade_ms
                    };
                    if let Err(msg) = ensure_sink(&mut sink, &mut output_rate) {
                        emit_event(&OutEvent::Error {
                            track_id,
                            code: "audio_device_error".to_string(),
                            message: msg,
                        });
                        continue;
                    }
                    let cached = prepared.take()
                        .filter(|p| p.track_id == track_id && p.url == url && start_ms == 0)
                        .and_then(|p| p.receiver.try_recv().ok());
                    // Solo una pista ya preparada puede iniciar una mezcla.
                    let Some(incoming) = cached else {
                        emit_event(&OutEvent::Error {
                            track_id,
                            code: "io_error".to_string(),
                            message: "Precarga de audio no disponible".to_string(),
                        });
                        continue;
                    };
                    let pos = incoming.position_ms();
                    let dur = incoming.duration_ms;
                    if let Some(deck) = active.as_ref().filter(|_| fade_ms > 0) {
                        let total_frames = overlap_frames(deck, &incoming, fade_ms);
                        crossfade = Some(CrossfadeMix {
                            incoming,
                            total_frames,
                            elapsed_frames: 0,
                        });
                    } else {
                        crossfade = None;
                        active = Some(incoming);
                    }
                    emit_event(&OutEvent::State {
                        status: if paused { "paused" } else { "playing" },
                        track_id,
                        position_ms: pos,
                        duration_ms: dur,
                        crossfade_active: crossfade.is_some(),
                        output_latency_ms: 0,
                    });
                    last_emit = Instant::now();
                }
            }
        }

        if paused || active.is_none() {
            continue;
        }

        if let Err(msg) = ensure_sink(&mut sink, &mut output_rate) {
            let tid = active.as_ref().map(|d| d.track_id.clone()).unwrap_or_default();
            active = None;
            crossfade = None;
            emit_event(&OutEvent::Error {
                track_id: tid,
                code: "audio_device_error".to_string(),
                message: msg,
            });
            continue;
        }
        if let Some(d) = active.as_mut() {
            d.set_output_sample_rate(output_rate);
        }
        if let Some(cf) = crossfade.as_mut() {
            cf.incoming.set_output_sample_rate(output_rate);
        }

        let deck = active.as_mut().unwrap();
        let read_a = match deck.read_frames(FRAME_BLOCK_FRAMES, &mut scratch_a) {
            Ok(n) => n,
            Err(msg) => {
                let tid = deck.track_id.clone();
                active = None;
                crossfade = None;
                emit_event(&OutEvent::Error {
                    track_id: tid,
                    code: if msg.contains("403") {
                        "http_403".to_string()
                    } else {
                        "decode_error".to_string()
                    },
                    message: msg,
                });
                continue;
            }
        };

        let master_gain = perceptual_volume_gain(volume_pct, muted);

        if let Some(cf) = crossfade.as_mut() {
            let read_b = cf
                .incoming
                .read_frames(FRAME_BLOCK_FRAMES, &mut scratch_b)
                .unwrap_or(0);
            let mix_frames = read_a.max(read_b);
            if mix_frames == 0 {
                let incoming_done = cf.incoming.track_id.clone();
                active = None;
                crossfade = None;
                emit_event(&OutEvent::Ended {
                    track_id: incoming_done,
                });
                continue;
            }

            mixed.clear();
            mixed.reserve(mix_frames * OUTPUT_CHANNELS);
            for f in 0..mix_frames {
                let t = ((cf.elapsed_frames + f as u64) as f32 / cf.total_frames as f32)
                    .clamp(0.0, 1.0);
                let (g_out, g_in) = equal_power_gains(t);
                let idx = f * 2;
                let al = if f < read_a { scratch_a[idx] } else { 0.0 };
                let ar = if f < read_a { scratch_a[idx + 1] } else { 0.0 };
                let bl = if f < read_b { scratch_b[idx] } else { 0.0 };
                let br = if f < read_b { scratch_b[idx + 1] } else { 0.0 };
                mixed.push(((al * g_out + bl * g_in) * master_gain).clamp(-1.0, 1.0));
                mixed.push(((ar * g_out + br * g_in) * master_gain).clamp(-1.0, 1.0));
            }
            cf.elapsed_frames += mix_frames as u64;

            if let Err(msg) =
                write_or_reopen(&mut sink, &mut output_rate, &mixed, open_default_sink)
            {
                emit_event(&OutEvent::Error {
                    track_id: cf.incoming.track_id.clone(),
                    code: "audio_device_error".to_string(),
                    message: msg,
                });
                active = None;
                crossfade = None;
                continue;
            }

            if cf.elapsed_frames >= cf.total_frames || read_a == 0 {
                let promoted = crossfade.take().unwrap().incoming;
                emit_event(&OutEvent::State {
                    status: "playing",
                    track_id: promoted.track_id.clone(),
                    position_ms: promoted.position_ms(),
                    duration_ms: promoted.duration_ms,
                    crossfade_active: false,
                    output_latency_ms: sink.as_ref().map(|s| s.output_latency_ms()).unwrap_or(0),
                });
                active = Some(promoted);
                last_emit = Instant::now();
            } else if last_emit.elapsed() >= Duration::from_millis(200) {
                emit_event(&OutEvent::State {
                    status: "playing",
                    track_id: cf.incoming.track_id.clone(),
                    position_ms: cf.incoming.position_ms(),
                    duration_ms: cf.incoming.duration_ms,
                    crossfade_active: true,
                    output_latency_ms: sink.as_ref().map(|s| s.output_latency_ms()).unwrap_or(0),
                });
                last_emit = Instant::now();
            }
        } else {
            if read_a == 0 {
                let finished_id = deck.track_id.clone();
                active = None;
                emit_event(&OutEvent::Ended {
                    track_id: finished_id,
                });
                continue;
            }

            if (master_gain - 1.0).abs() > 1e-4 {
                for s in &mut scratch_a {
                    *s = (*s * master_gain).clamp(-1.0, 1.0);
                }
            }

            if let Err(msg) =
                write_or_reopen(&mut sink, &mut output_rate, &scratch_a, open_default_sink)
            {
                let tid = deck.track_id.clone();
                active = None;
                emit_event(&OutEvent::Error {
                    track_id: tid,
                    code: "audio_device_error".to_string(),
                    message: msg,
                });
                continue;
            }

            if last_emit.elapsed() >= Duration::from_millis(200) {
                emit_event(&OutEvent::State {
                    status: "playing",
                    track_id: deck.track_id.clone(),
                    position_ms: deck.position_ms(),
                    duration_ms: deck.duration_ms,
                    crossfade_active: false,
                    output_latency_ms: sink.as_ref().map(|s| s.output_latency_ms()).unwrap_or(0),
                });
                last_emit = Instant::now();
            }
        }
    }
}

fn main() {
    let (tx, rx) = mpsc::channel();
    spawn_stdin_reader(tx);
    run_loop(rx);
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    struct MemorySource {
        cursor: Cursor<Vec<u8>>,
        len: u64,
    }

    impl MemorySource {
        fn new(bytes: Vec<u8>) -> Self {
            let len = bytes.len() as u64;
            Self {
                cursor: Cursor::new(bytes),
                len,
            }
        }
    }

    impl Read for MemorySource {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            self.cursor.read(buf)
        }
    }

    impl Seek for MemorySource {
        fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
            self.cursor.seek(pos)
        }
    }

    impl MediaSource for MemorySource {
        fn is_seekable(&self) -> bool {
            true
        }

        fn byte_len(&self) -> Option<u64> {
            Some(self.len)
        }
    }

    fn build_wav_mono_pcm(sample_rate: u32, duration_ms: u32) -> Vec<u8> {
        let frames = (sample_rate as u64 * duration_ms as u64 / 1000) as usize;
        let data_bytes = (frames * 2) as u32;
        let riff_size = 36 + data_bytes;
        let mut out = Vec::with_capacity(44 + data_bytes as usize);
        out.extend_from_slice(b"RIFF");
        out.extend_from_slice(&riff_size.to_le_bytes());
        out.extend_from_slice(b"WAVE");
        out.extend_from_slice(b"fmt ");
        out.extend_from_slice(&16u32.to_le_bytes());
        out.extend_from_slice(&1u16.to_le_bytes()); // PCM
        out.extend_from_slice(&1u16.to_le_bytes()); // mono
        out.extend_from_slice(&sample_rate.to_le_bytes());
        out.extend_from_slice(&(sample_rate * 2).to_le_bytes());
        out.extend_from_slice(&2u16.to_le_bytes());
        out.extend_from_slice(&16u16.to_le_bytes());
        out.extend_from_slice(b"data");
        out.extend_from_slice(&data_bytes.to_le_bytes());
        for i in 0..frames {
            let phase = (i as f32 * 440.0 * std::f32::consts::TAU) / sample_rate as f32;
            let sample = (phase.sin() * 16_000.0) as i16;
            out.extend_from_slice(&sample.to_le_bytes());
        }
        out
    }

    #[test]
    fn crossfade_fits_remaining_audio_and_prebuffer_preserves_intro() {
        let open = |ms| AudioDeck::from_source(
            "track".to_string(),
            Box::new(MemorySource::new(build_wav_mono_pcm(44_100, ms))),
            Some("wav"), 48_000, 0,
        ).unwrap();
        let mut a = open(4000);
        let mut b = open(6000);
        b.decode_until(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS).unwrap();
        assert_eq!(b.position_ms(), 0);
        assert!(b.pending_pcm.len() >= FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS);
        assert_eq!(overlap_frames(&a, &b, 5000), 3 * 48_000);
        a.read_frames(3 * 48_000, &mut Vec::new()).unwrap();
        assert_eq!(overlap_frames(&a, &b, 5000), 48_000);
    }

    #[test]
    fn equal_power_crossfade_preserves_power() {
        for step in 0..=10 {
            let t = step as f32 / 10.0;
            let (g_out, g_in) = equal_power_gains(t);
            let power = g_out * g_out + g_in * g_in;
            assert!((power - 1.0).abs() < 1e-5, "t={t}, power={power}");
        }
    }

    #[test]
    fn resampler_upsamples_44100_to_48000_stereo() {
        let mut r = StereoResampler::new(44_100, 48_000);
        let input: Vec<f32> = (0..4410)
            .flat_map(|i| {
                let s = (i as f32 / 4410.0).sin();
                [s, s]
            })
            .collect();
        let mut out = VecDeque::new();
        r.push_stereo(&input, &mut out);
        let out_frames = out.len() / 2;
        assert!((4795..=4805).contains(&out_frames), "frames={out_frames}");
    }

    #[test]
    fn decodes_and_seeks_in_memory_wav_via_symphonia() {
        let wav = build_wav_mono_pcm(44_100, 1200);
        let mut deck = AudioDeck::from_source(
            "trk_test".to_string(),
            Box::new(MemorySource::new(wav)),
            Some("wav"),
            DEFAULT_OUTPUT_SAMPLE_RATE,
            0,
        )
        .expect("WAV debe abrir");

        assert!((1150..=1250).contains(&deck.duration_ms));

        let mut buf = Vec::new();
        let read = deck.read_frames(960, &mut buf).expect("decode frames");
        assert_eq!(read, 960);
        assert_eq!(buf.len(), 960 * 2);
        // Al ser mono promocionado a estereo, L == R.
        assert!((buf[10] - buf[11]).abs() < 1e-6);

        deck.seek(600).expect("seek 600ms");
        assert!((590..=610).contains(&deck.position_ms()));

        // Cambiar dinámicamente el sample rate de salida (p.ej. dispositivo WASAPI 44.1 kHz).
        deck.set_output_sample_rate(44_100);
        assert!((590..=610).contains(&deck.position_ms()));
        let read_44 = deck.read_frames(882, &mut buf).expect("decode frames 44.1k");
        assert_eq!(read_44, 882);
        assert!((610..=630).contains(&deck.position_ms()));
    }

    struct FakeSink {
        alive: bool,
    }

    impl AudioSink for FakeSink {
        fn sample_rate(&self) -> u32 {
            44_100
        }

        fn write_stereo_f32(&mut self, _samples: &[f32]) -> Result<(), String> {
            self.alive.then_some(()).ok_or_else(|| "Connection terminated".to_string())
        }
    }

    #[test]
    fn a_dead_sink_is_reopened_and_never_kept() {
        let mut rate = 48_000;
        let mut sink: Option<Box<dyn AudioSink>> = Some(Box::new(FakeSink { alive: false }));

        // Sin servidor de sonido: falla, pero suelta la conexión muerta.
        let down = write_or_reopen(&mut sink, &mut rate, &[0.0; 4], || {
            Err("Connection refused".to_string())
        });
        assert_eq!(down, Err("Connection refused".to_string()));
        assert!(sink.is_none());

        // El servidor vuelve: se abre de nuevo y se conserva.
        let up = write_or_reopen(&mut sink, &mut rate, &[0.0; 4], || {
            Ok(Box::new(FakeSink { alive: true }))
        });
        assert_eq!(up, Ok(()));
        assert_eq!(rate, 44_100);
        assert!(sink.is_some());

        let healthy = write_or_reopen(&mut sink, &mut rate, &[0.0; 4], || {
            panic!("no debe reabrir una salida que funciona")
        });
        assert_eq!(healthy, Ok(()));
    }

    #[test]
    fn push_stereo_to_ring_detects_disconnect_and_timeout() {
        use std::sync::atomic::AtomicBool;
        use std::sync::Mutex;

        let ring = Mutex::new(VecDeque::from(vec![0.0; 16]));
        let disconnected = AtomicBool::new(true);
        let err_disc = push_stereo_to_ring(
            &ring,
            8,
            &disconnected,
            &[0.1, 0.2],
            Duration::from_millis(50),
        );
        assert!(err_disc.is_err());

        disconnected.store(false, std::sync::atomic::Ordering::Relaxed);
        let err_timeout = push_stereo_to_ring(
            &ring,
            8,
            &disconnected,
            &[0.1, 0.2],
            Duration::from_millis(20),
        );
        assert!(err_timeout.is_err());
    }

    #[test]
    fn parses_ipc_commands_and_content_range() {
        let cmd: Command = serde_json::from_str(
            r#"{"cmd":"play","url":"https://example.com/a.m4a","track_id":"t1","start_ms":1500}"#,
        )
        .unwrap();
        assert!(matches!(cmd, Command::Play { start_ms: 1500, .. }));
        assert_eq!(
            parse_content_range_total("bytes 0-1023/987654"),
            Some(987_654)
        );
        assert_eq!(parse_content_range_total("bytes 0-1023/*"), None);
    }

    #[test]
    fn probe_http_403_emits_http_403_code() {
        let io_403 = symphonia::core::errors::Error::IoError(io::Error::new(
            io::ErrorKind::Other,
            "HTTP 403: Forbidden",
        ));
        let err = StreamOpenError::from_probe_error(&io_403);
        assert_eq!(err.code(), "http_403");
        assert!(err.message().contains("403"));

        let decode_other = StreamOpenError::from_probe_error(
            &symphonia::core::errors::Error::Unsupported("formato desconocido"),
        );
        assert_eq!(decode_other.code(), "decode_error");
    }
}
