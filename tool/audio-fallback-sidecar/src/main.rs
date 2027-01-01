use std::collections::{HashMap, VecDeque};
use std::f32::consts::FRAC_PI_2;
use std::io::{self, BufRead, Read, Seek, SeekFrom, Write};
use std::net::{SocketAddr, ToSocketAddrs};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::mpsc::{self, Receiver, Sender, TryRecvError};
use std::sync::{Arc, Condvar, Mutex};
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
const FETCH_SPAN_CHUNKS: u64 = 2; // 256 KiB por petición secuencial
const PREFETCH_AHEAD_CHUNKS: u64 = 4; // hasta ~512 KiB (~32 s a 128 kbps) por delante
const MAX_CACHED_CHUNKS: usize = 16; // techo ~2 MiB en RAM
const STREAM_READ_SLICE: usize = 8 * 1024; // despierta al decodificador cada 8 KiB
const MAX_TRANSIENT_RETRIES: u32 = 2;
const FRAME_BLOCK_FRAMES: usize = 960; // ~20 ms a 48 kHz
const PULSE_TLENGTH_MS: u32 = 240;
const PULSE_PREBUF_MS: u32 = 80;
const PULSE_MINREQ_MS: u32 = 40;
const PULSE_RING_MS: usize = 320;
const PULSE_LATENCY_POLL_INTERVAL: Duration = Duration::from_millis(1000);

/// Ordena las direcciones DNS poniendo IPv4 delante de IPv6 y conservando ambas.
/// En sistemas Linux con IPv6 anunciado pero sin salida exterior evita esperar
/// el timeout entero de conexión antes de caer a IPv4.
fn order_socket_addrs(mut addrs: Vec<SocketAddr>) -> Vec<SocketAddr> {
    addrs.sort_by_key(|a| if a.is_ipv4() { 0u8 } else { 1u8 });
    addrs
}

struct Ipv4FirstResolver;

impl ureq::Resolver for Ipv4FirstResolver {
    fn resolve(&self, netloc: &str) -> io::Result<Vec<SocketAddr>> {
        let addrs: Vec<SocketAddr> = netloc.to_socket_addrs()?.collect();
        Ok(order_socket_addrs(addrs))
    }
}

fn shared_http_agent() -> ureq::Agent {
    static AGENT: std::sync::OnceLock<ureq::Agent> = std::sync::OnceLock::new();
    AGENT
        .get_or_init(|| {
            ureq::AgentBuilder::new()
                .resolver(Ipv4FirstResolver)
                .timeout_connect(Duration::from_secs(4))
                .timeout_read(Duration::from_secs(10))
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
    /// Velocidad de la pista que suena y de las siguientes, sin cambiar el tono.
    SetSpeed {
        speed: f32,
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

struct SharedRangeState {
    chunks: HashMap<u64, Vec<u8>>,
    lru: VecDeque<u64>,
    /// Bloque descargándose progresivamente para entregar los primeros bytes sin
    /// esperar a completar todo el rango HTTP.
    streaming_idx: Option<u64>,
    streaming_data: Vec<u8>,
    total_len: Option<u64>,
    seekable: bool,
    wanted_idx: u64,
    initial_result: Option<Result<(), StreamOpenError>>,
    fatal_error: Option<(u64, StreamOpenError)>,
    closed: bool,
}

impl SharedRangeState {
    fn new() -> Self {
        Self {
            chunks: HashMap::with_capacity(MAX_CACHED_CHUNKS),
            lru: VecDeque::with_capacity(MAX_CACHED_CHUNKS),
            streaming_idx: None,
            streaming_data: Vec::new(),
            total_len: None,
            seekable: true,
            wanted_idx: 0,
            initial_result: None,
            fatal_error: None,
            closed: false,
        }
    }

    fn insert_chunk(&mut self, idx: u64, data: Vec<u8>) {
        if !self.chunks.contains_key(&idx) {
            if self.chunks.len() >= MAX_CACHED_CHUNKS {
                let win_start = self.wanted_idx;
                let win_end = self.wanted_idx.saturating_add(PREFETCH_AHEAD_CHUNKS);
                let mut evicted = false;
                for pos in 0..self.lru.len() {
                    let candidate = self.lru[pos];
                    if candidate == 0 || (candidate >= win_start && candidate <= win_end) {
                        continue;
                    }
                    self.lru.remove(pos);
                    self.chunks.remove(&candidate);
                    evicted = true;
                    break;
                }
                if !evicted {
                    for pos in 0..self.lru.len() {
                        let candidate = self.lru[pos];
                        if candidate != 0 && candidate != self.wanted_idx {
                            self.lru.remove(pos);
                            self.chunks.remove(&candidate);
                            break;
                        }
                    }
                }
            }
            self.lru.push_back(idx);
        }
        self.chunks.insert(idx, data);
    }

    fn next_chunk_to_fetch(&self) -> Option<(u64, u64)> {
        if self.closed || self.total_len == Some(0) {
            return None;
        }
        let max_chunk = self
            .total_len
            .map(|len| len.saturating_sub(1) / CHUNK_SIZE as u64);
        let start = self.wanted_idx;
        let mut limit = start.saturating_add(PREFETCH_AHEAD_CHUNKS);
        if let Some(m) = max_chunk {
            limit = limit.min(m);
        }

        let mut first_missing = None;
        for idx in start..=limit {
            if !self.chunks.contains_key(&idx) {
                first_missing = Some(idx);
                break;
            }
        }
        let idx = first_missing?;

        // Si el reproductor salta al final (por ejemplo, sonda del átomo moov),
        // pedir un solo bloque ahorra bytes innecesarios.
        if max_chunk.is_some_and(|m| idx > 0 && idx == start && idx >= m) {
            return Some((idx, 1));
        }

        let mut span = 1u64;
        while span < FETCH_SPAN_CHUNKS {
            let next_idx = idx + span;
            if next_idx > limit || self.chunks.contains_key(&next_idx) {
                break;
            }
            span += 1;
        }
        Some((idx, span))
    }
}

fn prefetch_worker(
    shared: Arc<(Mutex<SharedRangeState>, Condvar)>,
    agent: ureq::Agent,
    url: String,
    user_agent: String,
) {
    let (lock, cvar) = &*shared;
    loop {
        let (target_idx, span, total_len) = {
            let mut state = match lock.lock() {
                Ok(g) => g,
                Err(_) => return,
            };
            loop {
                if state.closed {
                    return;
                }
                if let Some((idx, span)) = state.next_chunk_to_fetch() {
                    if state
                        .fatal_error
                        .as_ref()
                        .is_some_and(|(err_idx, _)| *err_idx == idx)
                    {
                        let (next_state, _) = match cvar
                            .wait_timeout(state, Duration::from_millis(200))
                        {
                            Ok(r) => r,
                            Err(_) => return,
                        };
                        state = next_state;
                        continue;
                    }
                    break (idx, span, state.total_len);
                }
                state = match cvar.wait(state) {
                    Ok(g) => g,
                    Err(_) => return,
                };
            }
        };

        fetch_range_into_shared(
            &shared,
            &agent,
            &url,
            &user_agent,
            target_idx,
            span,
            total_len,
        );
    }
}

fn fetch_range_into_shared(
    shared: &Arc<(Mutex<SharedRangeState>, Condvar)>,
    agent: &ureq::Agent,
    url: &str,
    user_agent: &str,
    mut start_idx: u64,
    mut span: u64,
    mut total_len_hint: Option<u64>,
) {
    let (lock, cvar) = &**shared;

    for attempt in 0..=MAX_TRANSIENT_RETRIES {
        {
            let Ok(state) = lock.lock() else {
                return;
            };
            if state.closed {
                return;
            }
            total_len_hint = state.total_len.or(total_len_hint);
        }

        let range_start = start_idx * CHUNK_SIZE as u64;
        if let Some(total) = total_len_hint {
            if range_start >= total {
                if let Ok(mut state) = lock.lock() {
                    state.insert_chunk(start_idx, Vec::new());
                    if state.initial_result.is_none() {
                        state.initial_result = Some(Ok(()));
                    }
                    cvar.notify_all();
                }
                return;
            }
        }
        let range_end = match total_len_hint {
            Some(total) => (range_start + span * CHUNK_SIZE as u64 - 1)
                .min(total.saturating_sub(1)),
            None => range_start + span * CHUNK_SIZE as u64 - 1,
        };
        let range_hdr = format!("bytes={range_start}-{range_end}");

        let resp = agent
            .get(url)
            .set("User-Agent", user_agent)
            .set("Range", &range_hdr)
            .set("Accept", "*/*")
            .set("Accept-Encoding", "identity")
            .call();

        let response = match resp {
            Ok(r) => r,
            Err(ureq::Error::Status(416, _)) => {
                if let Ok(mut state) = lock.lock() {
                    state.insert_chunk(start_idx, Vec::new());
                    if state.initial_result.is_none() {
                        state.initial_result = Some(Ok(()));
                    }
                    cvar.notify_all();
                }
                return;
            }
            Err(ureq::Error::Status(code, r)) => {
                let err = StreamOpenError::HttpStatus(code, r.status_text().to_string());
                if code >= 500 && attempt < MAX_TRANSIENT_RETRIES {
                    thread::sleep(Duration::from_millis(150 * u64::from(attempt + 1)));
                    continue;
                }
                record_range_error(shared, start_idx, err, code == 403);
                return;
            }
            Err(ureq::Error::Transport(t)) => {
                let err = StreamOpenError::Io(t.to_string());
                if attempt < MAX_TRANSIENT_RETRIES {
                    thread::sleep(Duration::from_millis(150 * u64::from(attempt + 1)));
                    continue;
                }
                record_range_error(shared, start_idx, err, false);
                return;
            }
        };

        let status = response.status();
        let header_total = response
            .header("Content-Range")
            .and_then(parse_content_range_total)
            .or_else(|| {
                if status == 200 {
                    response
                        .header("Content-Length")
                        .and_then(|s| s.trim().parse::<u64>().ok())
                } else {
                    None
                }
            });

        let mut skip_bytes = if status == 200 && start_idx > 0 {
            start_idx * CHUNK_SIZE as u64
        } else {
            0
        };
        let end_idx = if status == 200 && start_idx == 0 {
            u64::MAX
        } else {
            start_idx + span - 1
        };

        {
            let Ok(mut state) = lock.lock() else {
                return;
            };
            if state.closed {
                return;
            }
            if let Some(total) = header_total {
                state.total_len = Some(total);
            }
            if status == 200 && start_idx > 0 {
                state.seekable = false;
            } else if status == 200 && start_idx == 0 {
                state.seekable = state.total_len.is_some();
            }
            state.streaming_idx = Some(start_idx);
            state.streaming_data.clear();
            if state.initial_result.is_none() {
                state.initial_result = Some(Ok(()));
            }
            cvar.notify_all();
        }

        let mut reader = response.into_reader();
        let mut buf = [0u8; STREAM_READ_SLICE];
        let mut cur_idx = start_idx;
        let expected = if status == 206 && header_total.is_some() {
            range_end.min(header_total.unwrap_or(0).saturating_sub(1)) + 1 - range_start
        } else {
            0
        };
        let mut received = 0u64;

        let read_failed: Option<String> = loop {
            match reader.read(&mut buf) {
                Ok(0) if received < expected => {
                    break Some("Conexión cortada a mitad de un tramo".to_string());
                }
                Ok(0) => {
                    if let Ok(mut state) = lock.lock() {
                        if !state.streaming_data.is_empty() || cur_idx == start_idx {
                            let finished = std::mem::take(&mut state.streaming_data);
                            let fin_len = finished.len() as u64;
                            state.insert_chunk(cur_idx, finished);
                            if status == 200 && start_idx == 0 && state.total_len.is_none() {
                                state.total_len = Some(cur_idx * CHUNK_SIZE as u64 + fin_len);
                            }
                        }
                        state.streaming_idx = None;
                        cvar.notify_all();
                    }
                    return;
                }
                Ok(n) => {
                    received += n as u64;
                    let slice = if skip_bytes > 0 {
                        if (n as u64) <= skip_bytes {
                            skip_bytes -= n as u64;
                            continue;
                        }
                        let off = skip_bytes as usize;
                        skip_bytes = 0;
                        &buf[off..n]
                    } else {
                        &buf[..n]
                    };

                    let Ok(mut state) = lock.lock() else {
                        return;
                    };
                    if state.closed {
                        state.streaming_idx = None;
                        state.streaming_data.clear();
                        return;
                    }
                    state.streaming_data.extend_from_slice(slice);
                    while state.streaming_data.len() >= CHUNK_SIZE {
                        let rest = state.streaming_data.split_off(CHUNK_SIZE);
                        let full = std::mem::replace(&mut state.streaming_data, rest);
                        state.insert_chunk(cur_idx, full);
                        cur_idx += 1;
                        state.streaming_idx = Some(cur_idx);
                    }
                    cvar.notify_all();

                    // Si el lector saltó lejos (seek o sonda al final del MP4),
                    // abandonamos este tramo y atendemos de inmediato el bloque pedido.
                    let wanted = state.wanted_idx;
                    if (wanted < cur_idx || wanted > end_idx) && !state.chunks.contains_key(&wanted)
                    {
                        state.streaming_idx = None;
                        state.streaming_data.clear();
                        return;
                    }

                    // En servidores sin Range (200 OK continuo), frenamos el ritmo
                    // para no superar el techo de caché en RAM.
                    if status == 200 && start_idx == 0 {
                        while !state.closed && cur_idx > state.wanted_idx + PREFETCH_AHEAD_CHUNKS {
                            state = match cvar.wait(state) {
                                Ok(g) => g,
                                Err(_) => return,
                            };
                        }
                    }
                }
                Err(e) => break Some(e.to_string()),
            }
        };

        if let Ok(mut state) = lock.lock() {
            state.streaming_idx = None;
            state.streaming_data.clear();
            cvar.notify_all();
        }
        if let Some(msg) = read_failed {
            if attempt < MAX_TRANSIENT_RETRIES {
                start_idx = cur_idx;
                span = 1;
                thread::sleep(Duration::from_millis(150 * u64::from(attempt + 1)));
                continue;
            }
            record_range_error(shared, cur_idx, StreamOpenError::Io(msg), false);
            return;
        }
    }
}

fn record_range_error(
    shared: &Arc<(Mutex<SharedRangeState>, Condvar)>,
    failed_idx: u64,
    err: StreamOpenError,
    always_fatal: bool,
) {
    let (lock, cvar) = &**shared;
    if let Ok(mut state) = lock.lock() {
        if state.initial_result.is_none() {
            state.initial_result = Some(Err(err.clone()));
        }
        if always_fatal || state.wanted_idx == failed_idx {
            state.fatal_error = Some((failed_idx, err));
            cvar.notify_all();
            return;
        }
    }
    // Fallo transitorio en un bloque especulativo futuro: no cortamos la pista
    // que ya suena; esperamos un momento antes de reintentarlo.
    thread::sleep(Duration::from_millis(250));
}

/// Fuente HTTP seekable con descarga progresiva y precarga en segundo plano
/// (hasta ~512 KiB por delante, caché LRU acotada a ~2 MiB en RAM).
///
/// Desacopla la red del hilo de audio para que las peticiones `Range` nunca
/// vacíen el búfer de PulseAudio/PipeWire ni bloqueen el arranque de la pista.
struct HttpRangeSource {
    shared: Arc<(Mutex<SharedRangeState>, Condvar)>,
    pos: u64,
}

impl HttpRangeSource {
    fn open(url: String, user_agent: String) -> Result<Self, StreamOpenError> {
        let agent = shared_http_agent();
        let shared = Arc::new((Mutex::new(SharedRangeState::new()), Condvar::new()));
        let worker_shared = Arc::clone(&shared);
        let _ = thread::Builder::new()
            .name("neofy-http-prefetch".to_string())
            .spawn(move || prefetch_worker(worker_shared, agent, url, user_agent));

        let (lock, cvar) = &*shared;
        let deadline = Instant::now() + Duration::from_secs(15);
        let mut state = lock
            .lock()
            .map_err(|_| StreamOpenError::Io("Estado HTTP bloqueado".to_string()))?;
        while state.initial_result.is_none() && !state.closed {
            let Some(rem) = deadline.checked_duration_since(Instant::now()) else {
                state.closed = true;
                cvar.notify_all();
                return Err(StreamOpenError::Io(
                    "Tiempo agotado abriendo el stream de audio".to_string(),
                ));
            };
            let (next_state, _) = cvar
                .wait_timeout(state, rem.min(Duration::from_millis(250)))
                .map_err(|_| StreamOpenError::Io("Estado HTTP bloqueado".to_string()))?;
            state = next_state;
        }

        match state.initial_result.clone() {
            Some(Ok(())) => {
                drop(state);
                Ok(Self { shared, pos: 0 })
            }
            Some(Err(err)) => {
                state.closed = true;
                cvar.notify_all();
                Err(err)
            }
            None => {
                state.closed = true;
                cvar.notify_all();
                Err(StreamOpenError::Io("Stream cerrado antes de abrir".to_string()))
            }
        }
    }
}

impl Drop for HttpRangeSource {
    fn drop(&mut self) {
        let (lock, cvar) = &*self.shared;
        if let Ok(mut state) = lock.lock() {
            state.closed = true;
            cvar.notify_all();
        }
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
        let (lock, cvar) = &*self.shared;
        let deadline = Instant::now() + Duration::from_secs(15);
        let mut state = lock
            .lock()
            .map_err(|_| io::Error::new(io::ErrorKind::Other, "Estado HTTP bloqueado"))?;

        if let Some(total) = state.total_len {
            if self.pos >= total {
                return Ok(0);
            }
        }

        let chunk_idx = self.pos / CHUNK_SIZE as u64;
        let within = (self.pos % CHUNK_SIZE as u64) as usize;
        if state.wanted_idx != chunk_idx {
            state.wanted_idx = chunk_idx;
            if state
                .fatal_error
                .as_ref()
                .is_some_and(|(idx, _)| *idx != chunk_idx)
            {
                state.fatal_error = None;
            }
            cvar.notify_all();
        }

        loop {
            if let Some(chunk) = state.chunks.get(&chunk_idx) {
                if within >= chunk.len() {
                    return Ok(0);
                }
                let avail = &chunk[within..];
                let to_copy = avail.len().min(buf.len());
                buf[..to_copy].copy_from_slice(&avail[..to_copy]);
                self.pos += to_copy as u64;
                return Ok(to_copy);
            }
            if state.streaming_idx == Some(chunk_idx) && within < state.streaming_data.len() {
                let avail = &state.streaming_data[within..];
                let to_copy = avail.len().min(buf.len());
                buf[..to_copy].copy_from_slice(&avail[..to_copy]);
                self.pos += to_copy as u64;
                return Ok(to_copy);
            }
            if let Some(total) = state.total_len {
                if self.pos >= total {
                    return Ok(0);
                }
            }
            if let Some((err_idx, err)) = &state.fatal_error {
                if *err_idx == chunk_idx {
                    return Err(io::Error::new(io::ErrorKind::Other, err.message()));
                }
            }
            if state.closed {
                return Err(io::Error::new(
                    io::ErrorKind::BrokenPipe,
                    "Stream HTTP cerrado",
                ));
            }
            let Some(rem) = deadline.checked_duration_since(Instant::now()) else {
                return Err(io::Error::new(
                    io::ErrorKind::TimedOut,
                    "Tiempo agotado esperando datos de audio",
                ));
            };
            let (next_state, _) = cvar
                .wait_timeout(state, rem.min(Duration::from_millis(250)))
                .map_err(|_| io::Error::new(io::ErrorKind::Other, "Estado HTTP bloqueado"))?;
            state = next_state;
        }
    }
}

impl Seek for HttpRangeSource {
    fn seek(&mut self, style: SeekFrom) -> io::Result<u64> {
        let total_len = self
            .shared
            .0
            .lock()
            .map_err(|_| io::Error::new(io::ErrorKind::Other, "Estado HTTP bloqueado"))?
            .total_len;
        let next_pos: i64 = match style {
            SeekFrom::Start(offset) => offset as i64,
            SeekFrom::Current(delta) => self.pos as i64 + delta,
            SeekFrom::End(delta) => {
                let total = total_len.ok_or_else(|| {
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
        if let Ok(mut state) = self.shared.0.lock() {
            let chunk_idx = self.pos / CHUNK_SIZE as u64;
            if state.wanted_idx != chunk_idx {
                state.wanted_idx = chunk_idx;
                self.shared.1.notify_all();
            }
        }
        Ok(self.pos)
    }
}

impl MediaSource for HttpRangeSource {
    fn is_seekable(&self) -> bool {
        self.shared.0.lock().map(|s| s.seekable).unwrap_or(false)
    }

    fn byte_len(&self) -> Option<u64> {
        self.shared.0.lock().ok().and_then(|s| s.total_len)
    }
}

/// Un trozo (`moof` + `mdat`) de un MP4 con índice.
#[derive(Debug, Clone, Copy, PartialEq)]
struct Fragment {
    offset: u64,
    start_ms: u64,
}

/// Índice (`sidx`) de un MP4 troceado, que es como YouTube sirve el audio.
///
/// Con una fuente en la que se puede saltar, symphonia recorre todos los trozos
/// al abrir y otra vez al buscar un minuto. En un episodio de cinco horas eso
/// es bajárselo entero. Con el índice se abre directamente el trozo que toca.
#[derive(Debug, Clone)]
struct FragmentIndex {
    /// `ftyp` + `moov`: lo que hay que leer antes de cualquier trozo.
    init: Arc<Vec<u8>>,
    fragments: Arc<Vec<Fragment>>,
    duration_ms: u64,
}

type SharedSource = Arc<Mutex<Box<dyn MediaSource>>>;

const MAX_INIT_BYTES: u64 = 4 * 1024 * 1024;

fn be_u32(b: &[u8], at: usize) -> Option<u32> {
    b.get(at..at + 4).map(|x| u32::from_be_bytes([x[0], x[1], x[2], x[3]]))
}

fn be_u64(b: &[u8], at: usize) -> Option<u64> {
    Some((u64::from(be_u32(b, at)?) << 32) | u64::from(be_u32(b, at + 4)?))
}

impl FragmentIndex {
    /// Lee el principio del archivo. `None` si no es un MP4 con índice; en ese
    /// caso hay que dejar que symphonia lo abra como siempre.
    fn read(source: &mut dyn MediaSource) -> io::Result<Option<Self>> {
        let mut init = Vec::new();
        let mut pos = 0u64;
        let mut has_moov = false;
        for _ in 0..16 {
            source.seek(SeekFrom::Start(pos))?;
            let mut head = [0u8; 16];
            if source.read_exact(&mut head).is_err() {
                return Ok(None);
            }
            let kind = [head[4], head[5], head[6], head[7]];
            if pos == 0 && &kind != b"ftyp" {
                return Ok(None);
            }
            let size = match be_u32(&head, 0).unwrap_or(0) {
                1 => be_u64(&head, 8).unwrap_or(0),
                n => u64::from(n),
            };
            if size < 8 || &kind == b"mdat" || &kind == b"moof" {
                return Ok(None);
            }
            if matches!(&kind, b"ftyp" | b"moov" | b"sidx") {
                if size > MAX_INIT_BYTES {
                    return Ok(None);
                }
                let mut body = vec![0u8; size as usize];
                source.seek(SeekFrom::Start(pos))?;
                source.read_exact(&mut body)?;
                if &kind == b"sidx" {
                    if !has_moov {
                        return Ok(None);
                    }
                    return Self::from_sidx(source, init, &body, pos + size);
                }
                has_moov |= &kind == b"moov";
                init.extend_from_slice(&body);
            }
            pos += size;
        }
        Ok(None)
    }

    fn from_sidx(
        source: &mut dyn MediaSource,
        init: Vec<u8>,
        sidx: &[u8],
        anchor: u64,
    ) -> io::Result<Option<Self>> {
        let parsed = (|| {
            let timescale = u64::from(be_u32(sidx, 16)?).max(1);
            let (first_offset, mut at) = if *sidx.get(8)? == 0 {
                (u64::from(be_u32(sidx, 24)?), 28)
            } else {
                (be_u64(sidx, 28)?, 36)
            };
            let count = (be_u32(sidx, at)? & 0xffff) as usize;
            at += 4;
            let mut fragments = Vec::with_capacity(count);
            let (mut offset, mut ticks) = (anchor + first_offset, 0u64);
            for _ in 0..count {
                let size = be_u32(sidx, at)?;
                // Un índice que apunta a otros índices no lo usa YouTube.
                if size & 0x8000_0000 != 0 {
                    return None;
                }
                fragments.push(Fragment {
                    offset,
                    start_ms: ticks * 1000 / timescale,
                });
                offset += u64::from(size);
                ticks += u64::from(be_u32(sidx, at + 4)?);
                at += 12;
            }
            Some((fragments, ticks * 1000 / timescale))
        })();
        let Some((fragments, duration_ms)) = parsed else {
            return Ok(None);
        };
        let Some(first) = fragments.first().copied() else {
            return Ok(None);
        };
        // Si los trozos guardan posiciones absolutas no se pueden cambiar de sitio.
        let mut moof = [0u8; 512];
        source.seek(SeekFrom::Start(first.offset))?;
        let mut read = 0;
        while read < moof.len() {
            match source.read(&mut moof[read..])? {
                0 => break,
                n => read += n,
            }
        }
        let relative = moof[..read]
            .windows(4)
            .position(|w| w == b"tfhd")
            .and_then(|i| be_u32(&moof[..read], i + 4))
            .is_some_and(|flags| flags & 1 == 0);
        if &moof[4..8] != b"moof" || !relative {
            return Ok(None);
        }
        Ok(Some(Self {
            init: Arc::new(init),
            fragments: Arc::new(fragments),
            duration_ms,
        }))
    }

    fn fragment_at(&self, position_ms: u64) -> Fragment {
        let next = self
            .fragments
            .partition_point(|f| f.start_ms <= position_ms);
        self.fragments[next.saturating_sub(1)]
    }

    fn source_from(&self, base: &SharedSource, fragment: Fragment) -> FragmentedSource {
        FragmentedSource {
            init: Arc::clone(&self.init),
            init_pos: 0,
            base: Arc::clone(base),
            pos: fragment.offset,
        }
    }
}

/// El archivo visto desde uno de sus trozos: la cabecera y, a continuación, ese
/// trozo y los siguientes.
struct FragmentedSource {
    init: Arc<Vec<u8>>,
    init_pos: usize,
    base: SharedSource,
    pos: u64,
}

impl Read for FragmentedSource {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if self.init_pos < self.init.len() {
            let n = buf.len().min(self.init.len() - self.init_pos);
            buf[..n].copy_from_slice(&self.init[self.init_pos..self.init_pos + n]);
            self.init_pos += n;
            return Ok(n);
        }
        let mut base = self
            .base
            .lock()
            .map_err(|_| io::Error::new(io::ErrorKind::Other, "Fuente bloqueada"))?;
        base.seek(SeekFrom::Start(self.pos))?;
        let n = base.read(buf)?;
        self.pos += n as u64;
        Ok(n)
    }
}

impl Seek for FragmentedSource {
    fn seek(&mut self, _: SeekFrom) -> io::Result<u64> {
        Err(io::Error::new(
            io::ErrorKind::Unsupported,
            "Se salta por el índice",
        ))
    }
}

impl MediaSource for FragmentedSource {
    fn is_seekable(&self) -> bool {
        false
    }

    fn byte_len(&self) -> Option<u64> {
        None
    }
}

const MIN_SPEED: f32 = 0.5;
const MAX_SPEED: f32 = 3.0;

/// Cambia la velocidad sin cambiar el tono de la voz (WSOLA).
///
/// Corta el audio en tramos cortos, se queda con más o menos tramos según la
/// velocidad y los une donde las dos ondas más se parecen.
struct TimeStretcher {
    speed: f32,
    sequence: usize,
    seek_window: usize,
    overlap: usize,
    input: VecDeque<f32>,
    output: VecDeque<f32>,
    /// Final del tramo anterior, pendiente de fundirse con el siguiente.
    tail: Vec<f32>,
    skip_fraction: f64,
}

impl TimeStretcher {
    fn new(sample_rate: u32, speed: f32) -> Self {
        let frames = |ms: usize| sample_rate as usize * ms / 1000;
        Self {
            speed,
            sequence: frames(50),
            seek_window: frames(15),
            overlap: frames(10),
            input: VecDeque::new(),
            output: VecDeque::new(),
            tail: Vec::new(),
            skip_fraction: 0.0,
        }
    }

    fn reset(&mut self) {
        self.input.clear();
        self.output.clear();
        self.tail.clear();
        self.skip_fraction = 0.0;
    }

    fn step(&self) -> f64 {
        f64::from(self.speed) * (self.sequence - self.overlap) as f64
    }

    /// Cuadros de entrada que hacen falta para sacar el siguiente tramo.
    fn needed(&self) -> usize {
        (self.step().ceil() as usize + 1).max(self.sequence) + self.seek_window
    }

    fn best_offset(&self, input: &[f32]) -> usize {
        if self.tail.is_empty() {
            return 0;
        }
        let score = |offset: usize, stride: usize| {
            let (mut corr, mut energy) = (0.0f32, 1e-6f32);
            for i in (0..self.overlap).step_by(stride) {
                let a = self.tail[i * 2] + self.tail[i * 2 + 1];
                let b = input[(offset + i) * 2] + input[(offset + i) * 2 + 1];
                corr += a * b;
                energy += b * b;
            }
            corr / energy.sqrt()
        };
        let best = |range: &mut dyn Iterator<Item = usize>, stride: usize| {
            range
                .map(|o| (o, score(o, stride)))
                .fold((0usize, f32::MIN), |m, x| if x.1 > m.1 { x } else { m })
                .0
        };
        // Primero a grandes pasos y luego fino alrededor del mejor.
        let coarse = best(&mut (0..self.seek_window).step_by(8), 4);
        best(
            &mut (coarse.saturating_sub(7)..(coarse + 8).min(self.seek_window)),
            2,
        )
    }

    /// Saca los tramos que se puedan con lo que hay en `input`.
    fn process(&mut self) {
        while self.input.len() / OUTPUT_CHANNELS >= self.needed() {
            let skip = self.step() + self.skip_fraction;
            let whole = skip as usize;
            self.skip_fraction = skip - whole as f64;
            self.input.make_contiguous();
            let (input, _) = self.input.as_slices();
            let start = self.best_offset(input);
            let tramo = &input[start * 2..(start + self.sequence) * 2];
            let fade = if self.tail.is_empty() { 0 } else { self.overlap };
            for i in 0..fade {
                let t = (i as f32 + 0.5) / self.overlap as f32;
                for c in 0..OUTPUT_CHANNELS {
                    let k = i * 2 + c;
                    self.output
                        .push_back(self.tail[k] * (1.0 - t) + tramo[k] * t);
                }
            }
            let end = (self.sequence - self.overlap) * 2;
            self.output.extend(&tramo[fade * 2..end]);
            self.tail.clear();
            self.tail.extend_from_slice(&tramo[end..]);
            self.input.drain(..whole * OUTPUT_CHANNELS);
        }
    }

    /// Al terminar la pista queda menos de un tramo: suena tal cual.
    fn flush(&mut self) {
        self.process();
        if !self.tail.is_empty() {
            self.output.extend(self.tail.drain(..));
        }
        self.input.clear();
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
    fragmented: Option<(FragmentIndex, SharedSource)>,
    /// Solo si alguna vez ha sonado a otra velocidad.
    stretcher: Option<TimeStretcher>,
    position_fraction: f64,
}

fn probe_format(
    source: Box<dyn MediaSource>,
    hint_ext: Option<&str>,
) -> Result<Box<dyn FormatReader>, SymphoniaError> {
    let mut hint = Hint::new();
    if let Some(ext) = hint_ext {
        hint.with_extension(ext);
    }
    let mss = MediaSourceStream::new(source, Default::default());
    symphonia::default::get_probe()
        .format(
            &hint,
            mss,
            &FormatOptions {
                enable_gapless: true,
                ..Default::default()
            },
            &MetadataOptions::default(),
        )
        .map(|probed| probed.format)
}

impl AudioDeck {
    fn from_source(
        track_id: String,
        mut source: Box<dyn MediaSource>,
        hint_ext: Option<&str>,
        output_sample_rate: u32,
        start_ms: u64,
    ) -> Result<Self, StreamOpenError> {
        let index = if source.is_seekable() {
            let found = FragmentIndex::read(source.as_mut())
                .map_err(|e| StreamOpenError::from_probe_error(&SymphoniaError::IoError(e)))?;
            source
                .seek(SeekFrom::Start(0))
                .map_err(|e| StreamOpenError::Io(e.to_string()))?;
            found
        } else {
            None
        };
        let (format, fragmented) = match index {
            Some(index) => {
                let base: SharedSource = Arc::new(Mutex::new(source));
                let from = index.source_from(&base, index.fragment_at(0));
                (
                    probe_format(Box::new(from), hint_ext),
                    Some((index, base)),
                )
            }
            None => (probe_format(source, hint_ext), None),
        };
        let format = format.map_err(|e| StreamOpenError::from_probe_error(&e))?;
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
            _ if fragmented.is_some() => fragmented.as_ref().map_or(0, |(i, _)| i.duration_ms),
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
            fragmented,
            stretcher: None,
            position_fraction: 0.0,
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
        self.stretcher = self
            .stretcher
            .as_ref()
            .map(|s| TimeStretcher::new(new_rate, s.speed));
    }

    fn speed(&self) -> f32 {
        self.stretcher.as_ref().map_or(1.0, |s| s.speed)
    }

    fn set_speed(&mut self, speed: f32) {
        let speed = if speed.is_finite() {
            speed.clamp(MIN_SPEED, MAX_SPEED)
        } else {
            1.0
        };
        match self.stretcher.as_mut() {
            Some(s) => s.speed = speed,
            None if (speed - 1.0).abs() > 0.001 => {
                self.stretcher = Some(TimeStretcher::new(self.output_sample_rate, speed));
            }
            None => {}
        }
    }

    fn position_ms(&self) -> u64 {
        (self.position_frames * 1000) / self.output_sample_rate.max(1) as u64
    }

    fn seek(&mut self, position_ms: u64) -> Result<(), String> {
        if self.fragmented.is_some() {
            return self.seek_fragment(position_ms);
        }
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
        self.restart_at(position_ms);
        Ok(())
    }

    fn restart_at(&mut self, position_ms: u64) {
        self.decoder.reset();
        self.resampler.reset();
        self.pending_pcm.clear();
        if let Some(s) = self.stretcher.as_mut() {
            s.reset();
        }
        self.eof = false;
        self.position_frames = (position_ms * self.output_sample_rate as u64) / 1000;
        self.position_fraction = 0.0;
    }

    /// Abre el trozo que contiene ese minuto y descarta lo que haya antes.
    fn seek_fragment(&mut self, position_ms: u64) -> Result<(), String> {
        let Some((index, base)) = self.fragmented.as_ref() else {
            return Ok(());
        };
        let target = position_ms.min(index.duration_ms);
        let fragment = index.fragment_at(target);
        let source = index.source_from(base, fragment);
        self.format = probe_format(Box::new(source), Some("m4a"))
            .map_err(|e| format!("Seek fallo: {e}"))?;
        self.restart_at(target);
        let mut discard = ((target - fragment.start_ms) * u64::from(self.output_sample_rate)
            / 1000) as usize
            * OUTPUT_CHANNELS;
        while discard > 0 && !self.eof {
            self.decode_until(discard.min(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS * 8))
                .map_err(|e| format!("Seek fallo: {e}"))?;
            let n = discard.min(self.pending_pcm.len());
            self.pending_pcm.drain(..n);
            discard -= n;
        }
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
        if self.stretcher.is_some() {
            return self.read_stretched(wanted_samples, out);
        }
        self.decode_until(wanted_samples)?;

        let avail = self.pending_pcm.len().min(wanted_samples);
        let actual_frames = avail / OUTPUT_CHANNELS;
        let take_samples = actual_frames * OUTPUT_CHANNELS;
        out.extend(self.pending_pcm.drain(..take_samples));
        self.position_frames += actual_frames as u64;
        Ok(actual_frames)
    }
}

impl AudioDeck {
    /// Como [`read_frames`](Self::read_frames), a otra velocidad. La posición
    /// avanza en segundos del episodio, no en los que tarda en oírse.
    fn read_stretched(&mut self, wanted: usize, out: &mut Vec<f32>) -> Result<usize, String> {
        let Some(mut s) = self.stretcher.take() else {
            return Ok(0);
        };
        let mut result = Ok(());
        while s.output.len() < wanted {
            let falta = s.needed() * OUTPUT_CHANNELS;
            if s.input.len() < falta {
                result = self.decode_until(falta - s.input.len());
                if result.is_err() {
                    break;
                }
                s.input.extend(self.pending_pcm.drain(..));
            }
            if s.input.len() < falta {
                s.flush();
                break;
            }
            s.process();
        }
        let samples = s.output.len().min(wanted) / OUTPUT_CHANNELS * OUTPUT_CHANNELS;
        out.extend(s.output.drain(..samples));
        let frames = samples / OUTPUT_CHANNELS;
        let advance = frames as f64 * f64::from(s.speed) + self.position_fraction;
        self.position_frames += advance as u64;
        self.position_fraction = advance.fract();
        self.stretcher = Some(s);
        result.map(|()| frames)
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

    /// Ajusta la ganancia de salida en caliente sin esperar a que se vacíe el anillo.
    fn set_gain(&self, _gain: f32) {}

    /// Pausa o reanuda el vaciado hacia el dispositivo de salida.
    fn set_paused(&mut self, _paused: bool) {}

    /// Descarta el audio pendiente en el dispositivo (y en el anillo si `clear_ring`).
    fn flush(&mut self, _clear_ring: bool) {}

    /// Indica si la cola interna acepta otro bloque sin bloquear el hilo de control.
    fn has_space(&self) -> bool {
        true
    }

    /// Milisegundos todavía en cola local pendientes de entregarse al servidor de audio.
    fn pending_ring_ms(&self) -> u64 {
        0
    }

    /// Latencia estimada entre escribir una muestra y que suene.
    fn output_latency_ms(&self) -> u64 {
        0
    }
}

/// Calcula bytes alineados a un frame completo para los atributos de búfer de PulseAudio/PipeWire.
fn pulse_buffer_bytes(sample_rate: u32, channels: usize, bytes_per_sample: usize, ms: u32) -> u32 {
    let frame_bytes = (channels * bytes_per_sample).max(1) as u64;
    let frames = (u64::from(sample_rate) * u64::from(ms) / 1000).max(1);
    (frames * frame_bytes).min(u32::MAX as u64) as u32
}

#[cfg(target_os = "linux")]
struct PulseOutState {
    ring: VecDeque<f32>,
    paused: bool,
    flush_requested: bool,
    shutdown: bool,
    write_error: Option<String>,
}

#[cfg(target_os = "linux")]
struct LinuxPulseSink {
    state: Arc<(Mutex<PulseOutState>, Condvar)>,
    gain_bits: Arc<AtomicU32>,
    pulse_latency_ms: Arc<AtomicU64>,
    max_ring_samples: usize,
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
        let attr = pulse::def::BufferAttr {
            maxlength: u32::MAX,
            tlength: pulse_buffer_bytes(
                DEFAULT_OUTPUT_SAMPLE_RATE,
                OUTPUT_CHANNELS,
                4,
                PULSE_TLENGTH_MS,
            ),
            prebuf: pulse_buffer_bytes(
                DEFAULT_OUTPUT_SAMPLE_RATE,
                OUTPUT_CHANNELS,
                4,
                PULSE_PREBUF_MS,
            ),
            minreq: pulse_buffer_bytes(
                DEFAULT_OUTPUT_SAMPLE_RATE,
                OUTPUT_CHANNELS,
                4,
                PULSE_MINREQ_MS,
            ),
            fragsize: u32::MAX,
        };
        let simple = libpulse_simple_binding::Simple::new(
            None,
            "NeoFy",
            pulse::stream::Direction::Playback,
            None,
            "Reproduccion",
            &spec,
            None,
            Some(&attr),
        )
        .map_err(|e| format!("PulseAudio fallo: {e}"))?;

        let max_ring_samples =
            (DEFAULT_OUTPUT_SAMPLE_RATE as usize * OUTPUT_CHANNELS * PULSE_RING_MS) / 1000;
        let state = Arc::new((
            Mutex::new(PulseOutState {
                ring: VecDeque::with_capacity(max_ring_samples + FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS),
                paused: false,
                flush_requested: false,
                shutdown: false,
                write_error: None,
            }),
            Condvar::new(),
        ));
        let gain_bits = Arc::new(AtomicU32::new(1.0f32.to_bits()));
        let pulse_latency_ms = Arc::new(AtomicU64::new(0));

        let worker_state = Arc::clone(&state);
        let worker_gain = Arc::clone(&gain_bits);
        let worker_latency = Arc::clone(&pulse_latency_ms);
        let _ = thread::Builder::new()
            .name("neofy-pulse-out".to_string())
            .spawn(move || {
                pulse_writer_thread(simple, worker_state, worker_gain, worker_latency);
            });

        Ok(Self {
            state,
            gain_bits,
            pulse_latency_ms,
            max_ring_samples,
        })
    }
}

#[cfg(target_os = "linux")]
fn pulse_writer_thread(
    simple: libpulse_simple_binding::Simple,
    shared: Arc<(Mutex<PulseOutState>, Condvar)>,
    gain_bits: Arc<AtomicU32>,
    pulse_latency_ms: Arc<AtomicU64>,
) {
    let (lock, cvar) = &*shared;
    let block_samples = FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS;
    let mut chunk_scratch = Vec::with_capacity(block_samples);
    let mut byte_scratch = Vec::with_capacity(block_samples * 4);
    let mut last_latency = Instant::now() - PULSE_LATENCY_POLL_INTERVAL;

    loop {
        chunk_scratch.clear();
        let do_flush = {
            let mut st = match lock.lock() {
                Ok(g) => g,
                Err(_) => return,
            };
            loop {
                if st.shutdown {
                    drop(st);
                    let _ = simple.flush();
                    return;
                }
                if st.flush_requested {
                    st.flush_requested = false;
                    break true;
                }
                if !st.paused && !st.ring.is_empty() {
                    let take = st.ring.len().min(block_samples);
                    chunk_scratch.extend(st.ring.drain(..take));
                    cvar.notify_all();
                    break false;
                }
                st = match cvar.wait(st) {
                    Ok(g) => g,
                    Err(_) => return,
                };
            }
        };

        if do_flush {
            let _ = simple.flush();
            pulse_latency_ms.store(0, Ordering::Relaxed);
            continue;
        }

        let gain = f32::from_bits(gain_bits.load(Ordering::Relaxed));
        byte_scratch.clear();
        for &s in &chunk_scratch {
            let scaled = (s * gain).clamp(-1.0, 1.0);
            byte_scratch.extend_from_slice(&scaled.to_le_bytes());
        }

        if let Err(e) = simple.write(&byte_scratch) {
            if let Ok(mut st) = lock.lock() {
                st.write_error = Some(format!("PulseAudio write fallo: {e}"));
                cvar.notify_all();
            }
            return;
        }

        if last_latency.elapsed() >= PULSE_LATENCY_POLL_INTERVAL {
            last_latency = Instant::now();
            if let Ok(lat) = simple.get_latency() {
                pulse_latency_ms.store((lat.0 / 1000).min(2000), Ordering::Relaxed);
            }
        }
    }
}

#[cfg(target_os = "linux")]
impl Drop for LinuxPulseSink {
    fn drop(&mut self) {
        let (lock, cvar) = &*self.state;
        if let Ok(mut st) = lock.lock() {
            st.shutdown = true;
            cvar.notify_all();
        }
    }
}

#[cfg(target_os = "linux")]
impl AudioSink for LinuxPulseSink {
    fn sample_rate(&self) -> u32 {
        DEFAULT_OUTPUT_SAMPLE_RATE
    }

    fn write_stereo_f32(&mut self, samples: &[f32]) -> Result<(), String> {
        let (lock, cvar) = &*self.state;
        let deadline = Instant::now() + Duration::from_secs(2);
        let mut st = lock
            .lock()
            .map_err(|_| "Ring de audio PulseAudio bloqueado".to_string())?;
        loop {
            if let Some(err) = st.write_error.clone() {
                return Err(err);
            }
            if st.ring.len() <= self.max_ring_samples {
                st.ring.extend(samples.iter().copied());
                cvar.notify_all();
                return Ok(());
            }
            let Some(rem) = deadline.checked_duration_since(Instant::now()) else {
                return Err("Salida de audio PulseAudio no responde".to_string());
            };
            let (next_st, _) = cvar
                .wait_timeout(st, rem.min(Duration::from_millis(20)))
                .map_err(|_| "Ring de audio PulseAudio bloqueado".to_string())?;
            st = next_st;
        }
    }

    fn set_gain(&self, gain: f32) {
        self.gain_bits.store(gain.to_bits(), Ordering::Relaxed);
    }

    fn set_paused(&mut self, paused: bool) {
        let (lock, cvar) = &*self.state;
        if let Ok(mut st) = lock.lock() {
            st.paused = paused;
            cvar.notify_all();
        }
    }

    fn flush(&mut self, clear_ring: bool) {
        let (lock, cvar) = &*self.state;
        if let Ok(mut st) = lock.lock() {
            if clear_ring {
                st.ring.clear();
            }
            st.flush_requested = true;
            cvar.notify_all();
        }
    }

    fn has_space(&self) -> bool {
        self.state
            .0
            .lock()
            .map(|st| st.write_error.is_some() || st.ring.len() < self.max_ring_samples)
            .unwrap_or(true)
    }

    fn pending_ring_ms(&self) -> u64 {
        let pendientes = self.state.0.lock().map(|st| st.ring.len()).unwrap_or(0);
        (pendientes as u64 * 1000) / (DEFAULT_OUTPUT_SAMPLE_RATE as u64 * OUTPUT_CHANNELS as u64)
    }

    fn output_latency_ms(&self) -> u64 {
        (self.pending_ring_ms() + self.pulse_latency_ms.load(Ordering::Relaxed)).min(2000)
    }
}

#[allow(dead_code)]
fn push_stereo_to_ring(
    ring: &Mutex<VecDeque<f32>>,
    max_ring_samples: usize,
    disconnected: &AtomicBool,
    samples: &[f32],
    timeout: Duration,
) -> Result<(), String> {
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
    ring: Arc<Mutex<VecDeque<f32>>>,
    disconnected: Arc<AtomicBool>,
    gain_bits: Arc<AtomicU32>,
    paused: Arc<AtomicBool>,
    max_ring_samples: usize,
    sample_rate: u32,
}

#[cfg(not(target_os = "linux"))]
impl CpalAudioSink {
    fn open() -> Result<Self, String> {
        use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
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
        let gain_bits = Arc::new(AtomicU32::new(1.0f32.to_bits()));
        let paused = Arc::new(AtomicBool::new(false));
        let ring_cb = ring.clone();
        let disconnected_cb = disconnected.clone();
        let gain_cb = gain_bits.clone();
        let paused_cb = paused.clone();
        let config: cpal::StreamConfig = default_cfg.clone().into();
        let err_fn = move |err| {
            disconnected_cb.store(true, Ordering::Relaxed);
            eprintln!("cpal stream error: {err}");
        };
        let stream = match default_cfg.sample_format() {
            cpal::SampleFormat::F32 => device.build_output_stream(
                &config,
                move |data: &mut [f32], _| {
                    if paused_cb.load(Ordering::Relaxed) {
                        data.fill(0.0);
                        return;
                    }
                    let gain = f32::from_bits(gain_cb.load(Ordering::Relaxed));
                    if let Ok(mut guard) = ring_cb.lock() {
                        for frame in data.chunks_mut(channels) {
                            let l = (guard.pop_front().unwrap_or(0.0) * gain).clamp(-1.0, 1.0);
                            let r = (guard.pop_front().unwrap_or(l) * gain).clamp(-1.0, 1.0);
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
                    if paused_cb.load(Ordering::Relaxed) {
                        data.fill(0);
                        return;
                    }
                    let gain = f32::from_bits(gain_cb.load(Ordering::Relaxed));
                    if let Ok(mut guard) = ring_cb.lock() {
                        for frame in data.chunks_mut(channels) {
                            let l = ((guard.pop_front().unwrap_or(0.0) * gain).clamp(-1.0, 1.0)
                                * 32767.0) as i16;
                            let r = ((guard.pop_front().unwrap_or(0.0) * gain).clamp(-1.0, 1.0)
                                * 32767.0) as i16;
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
            gain_bits,
            paused,
            max_ring_samples: (sample_rate as usize * OUTPUT_CHANNELS * 4) / 10,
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

    fn set_gain(&self, gain: f32) {
        self.gain_bits.store(gain.to_bits(), Ordering::Relaxed);
    }

    fn set_paused(&mut self, paused: bool) {
        self.paused.store(paused, Ordering::Relaxed);
    }

    fn flush(&mut self, clear_ring: bool) {
        if clear_ring {
            if let Ok(mut guard) = self.ring.lock() {
                guard.clear();
            }
        }
    }

    fn has_space(&self) -> bool {
        if self.disconnected.load(Ordering::Relaxed) {
            return true;
        }
        self.ring
            .lock()
            .map(|g| g.len() < self.max_ring_samples)
            .unwrap_or(true)
    }

    fn pending_ring_ms(&self) -> u64 {
        let pendientes = self.ring.lock().map(|g| g.len()).unwrap_or(0);
        (pendientes as u64 * 1000) / (self.sample_rate as u64 * OUTPUT_CHANNELS as u64).max(1)
    }

    fn output_latency_ms(&self) -> u64 {
        self.pending_ring_ms()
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
    // Canción descargada: se lee del disco, sin red.
    let source: Box<dyn MediaSource> = match url.strip_prefix("file:") {
        Some(ruta) => Box::new(
            std::fs::File::open(ruta).map_err(|e| StreamOpenError::Io(e.to_string()))?,
        ),
        None => Box::new(HttpRangeSource::open(url, ua)?),
    };
    let ext = hint_ext_from_mime(mime_type.as_deref()).or(Some("m4a"));
    AudioDeck::from_source(track_id, source, ext, output_sample_rate, start_ms)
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

fn open_sink_with_gain(gain: f32) -> Result<Box<dyn AudioSink>, String> {
    let opened = open_default_sink()?;
    opened.set_gain(gain);
    Ok(opened)
}

fn ensure_sink(
    sink: &mut Option<Box<dyn AudioSink>>,
    output_rate: &mut u32,
    gain: f32,
) -> Result<(), String> {
    if sink.is_none() {
        let opened = open_sink_with_gain(gain)?;
        *output_rate = opened.sample_rate().max(8_000);
        *sink = Some(opened);
    } else if let Some(current) = sink.as_ref() {
        current.set_gain(gain);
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

struct OpenDeckResult {
    gen: u64,
    track_id: String,
    result: Result<AudioDeck, StreamOpenError>,
}

fn run_loop(rx: Receiver<Command>) {
    emit_event(&OutEvent::Ready);

    let (open_tx, open_rx) = mpsc::channel::<OpenDeckResult>();
    let mut sink: Option<Box<dyn AudioSink>> = None;
    let mut output_rate: u32 = DEFAULT_OUTPUT_SAMPLE_RATE;
    let mut active: Option<AudioDeck> = None;
    let mut crossfade: Option<CrossfadeMix> = None;
    let mut prepared: Option<PreparedDeck> = None;
    let mut play_gen: u64 = 0;
    let mut opening: Option<(u64, String)> = None;
    let mut pending_seek_ms: Option<u64> = None;
    let mut draining_eof_track: Option<String> = None;
    let mut paused = false;
    let mut volume_pct: u8 = 100;
    let mut muted = false;
    let mut default_crossfade_ms: u32 = 0;
    let mut speed: f32 = 1.0;

    let mut scratch_a = Vec::with_capacity(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS);
    let mut scratch_b = Vec::with_capacity(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS);
    let mut mixed = Vec::with_capacity(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS);
    let mut last_emit = Instant::now();

    loop {
        // Recoger aperturas asíncronas completadas antes de drenar stdin.
        while let Ok(done) = open_rx.try_recv() {
            if done.gen != play_gen {
                continue;
            }
            opening = None;
            match done.result {
                Ok(mut deck) => {
                    if let Some(seek_ms) = pending_seek_ms.take() {
                        let _ = deck.seek(seek_ms);
                    }
                    deck.set_speed(speed);
                    let dur = deck.duration_ms;
                    let pos = deck.position_ms();
                    let tid = deck.track_id.clone();
                    active = Some(deck);
                    if let Some(s) = sink.as_mut() {
                        s.set_paused(paused);
                    }
                    emit_event(&OutEvent::State {
                        status: if paused { "paused" } else { "playing" },
                        track_id: tid,
                        position_ms: pos,
                        duration_ms: dur,
                        crossfade_active: false,
                        output_latency_ms: 0,
                    });
                    last_emit = Instant::now();
                }
                Err(err) => {
                    pending_seek_ms = None;
                    active = None;
                    emit_event(&OutEvent::Error {
                        track_id: done.track_id,
                        code: err.code(),
                        message: err.message(),
                    });
                }
            }
        }

        // Si acabamos de terminar de decodificar una pista, esperamos a que el
        // anillo local entregue sus últimos milisegundos antes de emitir Ended.
        if !paused {
            if let Some(ref tid) = draining_eof_track {
                let pending = sink.as_ref().map(|s| s.pending_ring_ms()).unwrap_or(0);
                if pending == 0 {
                    let finished_id = tid.clone();
                    draining_eof_track = None;
                    emit_event(&OutEvent::Ended {
                        track_id: finished_id,
                    });
                }
            }
        }

        // Drenar comandos pendientes antes de procesar el siguiente bloque de audio.
        let mut waited_once = false;
        loop {
            let need_active_poll = (active.is_some() && !paused)
                || opening.is_some()
                || (draining_eof_track.is_some() && !paused);
            let sink_full = active.is_some()
                && !paused
                && sink.as_ref().is_some_and(|s| !s.has_space());

            let cmd = if !need_active_poll {
                match rx.recv() {
                    Ok(c) => c,
                    Err(_) => return,
                }
            } else if !waited_once
                && (sink_full || (active.is_none() && (opening.is_some() || draining_eof_track.is_some())))
            {
                waited_once = true;
                match rx.recv_timeout(Duration::from_millis(15)) {
                    Ok(c) => c,
                    Err(mpsc::RecvTimeoutError::Timeout) => break,
                    Err(mpsc::RecvTimeoutError::Disconnected) => return,
                }
            } else {
                match rx.try_recv() {
                    Ok(c) => c,
                    Err(TryRecvError::Empty) => break,
                    Err(TryRecvError::Disconnected) => return,
                }
            };

            match cmd {
                Command::Quit => return,
                Command::Stop => {
                    play_gen += 1;
                    opening = None;
                    pending_seek_ms = None;
                    draining_eof_track = None;
                    prepared = None;
                    active = None;
                    crossfade = None;
                    paused = false;
                    if let Some(s) = sink.as_mut() {
                        s.set_paused(false);
                        s.flush(true);
                    }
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
                    if let Some(s) = sink.as_mut() {
                        s.set_paused(true);
                        s.flush(false);
                    }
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
                    if let Some(s) = sink.as_mut() {
                        s.set_paused(false);
                    }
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
                    let gain = perceptual_volume_gain(volume_pct, muted);
                    if let Some(s) = sink.as_ref() {
                        s.set_gain(gain);
                    }
                }
                Command::SetSpeed { speed: wanted } => {
                    speed = wanted;
                    if let Some(deck) = active.as_mut() {
                        deck.set_speed(speed);
                    }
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
                    draining_eof_track = None;
                    if opening.is_some() {
                        pending_seek_ms = Some(position_ms);
                    } else if let Some(mut cf) = crossfade.take() {
                        match cf.incoming.seek(position_ms) {
                            Ok(()) => {
                                if let Some(s) = sink.as_mut() {
                                    s.flush(true);
                                }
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
                            Ok(()) => {
                                if let Some(s) = sink.as_mut() {
                                    s.flush(true);
                                }
                                emit_event(&OutEvent::State {
                                    status: if paused { "paused" } else { "playing" },
                                    track_id: deck.track_id.clone(),
                                    position_ms: deck.position_ms(),
                                    duration_ms: deck.duration_ms,
                                    crossfade_active: false,
                                    output_latency_ms: 0,
                                });
                            }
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
                    let had_active_or_pending = active.is_some()
                        || opening.is_some()
                        || draining_eof_track.is_some();
                    play_gen += 1;
                    opening = None;
                    pending_seek_ms = None;
                    draining_eof_track = None;
                    crossfade = None;
                    active = None;
                    paused = false;

                    let gain = perceptual_volume_gain(volume_pct, muted);
                    let cached = prepared
                        .take()
                        .filter(|p| p.track_id == track_id && p.url == url && start_ms == 0)
                        .and_then(|p| p.receiver.try_recv().ok());

                    if had_active_or_pending {
                        if let Some(s) = sink.as_mut() {
                            s.flush(true);
                        }
                    }
                    if let Some(s) = sink.as_mut() {
                        s.set_paused(false);
                    }

                    if let Err(msg) = ensure_sink(&mut sink, &mut output_rate, gain) {
                        emit_event(&OutEvent::Error {
                            track_id,
                            code: "audio_device_error".to_string(),
                            message: msg,
                        });
                        continue;
                    }

                    if let Some(mut deck) = cached {
                        deck.set_speed(speed);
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
                        continue;
                    }

                    emit_event(&OutEvent::State {
                        status: "buffering",
                        track_id: track_id.clone(),
                        position_ms: start_ms,
                        duration_ms: 0,
                        crossfade_active: false,
                        output_latency_ms: 0,
                    });
                    let my_gen = play_gen;
                    let rate_copy = output_rate;
                    let tx_clone = open_tx.clone();
                    opening = Some((my_gen, track_id.clone()));
                    thread::spawn(move || {
                        let result = open_http_deck(
                            track_id.clone(),
                            url,
                            start_ms,
                            user_agent,
                            mime_type,
                            rate_copy,
                        )
                        .and_then(|mut deck| {
                            deck.decode_until(FRAME_BLOCK_FRAMES * OUTPUT_CHANNELS)
                                .map_err(|msg| {
                                    if StreamOpenError::es_http_403(&msg) {
                                        StreamOpenError::HttpStatus(403, msg)
                                    } else {
                                        StreamOpenError::Decode(msg)
                                    }
                                })?;
                            Ok(deck)
                        });
                        let _ = tx_clone.send(OpenDeckResult {
                            gen: my_gen,
                            track_id,
                            result,
                        });
                    });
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
                    let gain = perceptual_volume_gain(volume_pct, muted);
                    if let Err(msg) = ensure_sink(&mut sink, &mut output_rate, gain) {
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
                    draining_eof_track = None;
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
        if sink.as_ref().is_some_and(|s| !s.has_space()) {
            continue;
        }

        let master_gain = perceptual_volume_gain(volume_pct, muted);
        if let Err(msg) = ensure_sink(&mut sink, &mut output_rate, master_gain) {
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
                if sink.as_ref().is_some_and(|s| s.pending_ring_ms() > 0) {
                    draining_eof_track = Some(incoming_done);
                } else {
                    emit_event(&OutEvent::Ended {
                        track_id: incoming_done,
                    });
                }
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
                mixed.push((al * g_out + bl * g_in).clamp(-1.0, 1.0));
                mixed.push((ar * g_out + br * g_in).clamp(-1.0, 1.0));
            }
            cf.elapsed_frames += mix_frames as u64;

            if let Err(msg) = write_or_reopen(
                &mut sink,
                &mut output_rate,
                &mixed,
                || open_sink_with_gain(master_gain),
            ) {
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
                if sink.as_ref().is_some_and(|s| s.pending_ring_ms() > 0) {
                    draining_eof_track = Some(finished_id);
                } else {
                    emit_event(&OutEvent::Ended {
                        track_id: finished_id,
                    });
                }
                continue;
            }

            if let Err(msg) = write_or_reopen(
                &mut sink,
                &mut output_rate,
                &scratch_a,
                || open_sink_with_gain(master_gain),
            ) {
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
                    // A otra velocidad, lo que queda por oír son más o menos
                    // segundos del episodio.
                    output_latency_ms: (sink.as_ref().map(|s| s.output_latency_ms()).unwrap_or(0)
                        as f64
                        * f64::from(deck.speed())) as u64,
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

    /// MP4 troceado como los de YouTube: AAC en silencio, trozos de ~10 s y
    /// relleno para que pesen lo mismo que los de verdad.
    fn build_fragmented_m4a(fragments: u32) -> Vec<u8> {
        const FRAMES: u32 = 430;
        const AAC: [u8; 6] = [0x21, 0x10, 0x04, 0x60, 0x8c, 0x1c];
        fn atom(kind: &[u8; 4], body: &[u8]) -> Vec<u8> {
            let mut out = ((body.len() + 8) as u32).to_be_bytes().to_vec();
            out.extend_from_slice(kind);
            out.extend_from_slice(body);
            out
        }
        fn words(w: &[u32]) -> Vec<u8> {
            w.iter().flat_map(|x| x.to_be_bytes()).collect()
        }
        let identity = [0x10000u32, 0, 0, 0, 0x10000, 0, 0, 0, 0x4000_0000];
        let mut mvhd = words(&[0, 0, 0, 44_100, 0, 0x10000, 0x0100_0000, 0, 0]);
        mvhd.extend(words(&identity));
        mvhd.extend(words(&[0, 0, 0, 0, 0, 0, 2]));
        let mut tkhd = words(&[7, 0, 0, 1, 0, 0, 0, 0, 0, 0x0100_0000]);
        tkhd.extend(words(&identity));
        tkhd.extend(words(&[0, 0]));
        let mdhd = words(&[0, 0, 0, 44_100, 0, 0x55c4_0000]);
        let mut hdlr = words(&[0, 0]);
        hdlr.extend_from_slice(b"soun");
        hdlr.extend(words(&[0, 0, 0]));
        hdlr.push(0);
        let esds: Vec<u8> = [
            &[0u8, 0, 0, 0, 3, 25, 0, 1, 0, 4, 17, 0x40, 0x15][..],
            &[0, 0, 0, 0, 1, 0xf4, 0, 0, 1, 0xf4, 0],
            &[5, 2, 0x12, 0x10, 6, 1, 2],
        ]
        .concat();
        let mut mp4a = vec![0, 0, 0, 0, 0, 0, 0, 1];
        mp4a.extend(words(&[0, 0, 0x0002_0010, 0, 44_100 << 16]));
        mp4a.extend(atom(b"esds", &esds));
        let mut stsd = words(&[0, 1]);
        stsd.extend(atom(b"mp4a", &mp4a));
        let stbl = [
            atom(b"stsd", &stsd),
            atom(b"stts", &words(&[0, 0])),
            atom(b"stsc", &words(&[0, 0])),
            atom(b"stsz", &words(&[0, 0, 0])),
            atom(b"stco", &words(&[0, 0])),
        ]
        .concat();
        let dref = [words(&[0, 1]), atom(b"url ", &words(&[1]))].concat();
        let minf = [
            atom(b"smhd", &words(&[0, 0])),
            atom(b"dinf", &atom(b"dref", &dref)),
            atom(b"stbl", &stbl),
        ]
        .concat();
        let mdia = [atom(b"mdhd", &mdhd), atom(b"hdlr", &hdlr), atom(b"minf", &minf)].concat();
        let trak = [atom(b"tkhd", &tkhd), atom(b"mdia", &mdia)].concat();
        let mvex = atom(b"trex", &words(&[0, 1, 1, 1024, 0, 0]));
        let moov = [atom(b"mvhd", &mvhd), atom(b"trak", &trak), atom(b"mvex", &mvex)].concat();

        let media = |n: u32| {
            let traf = |offset: u32| {
                let tfhd = atom(b"tfhd", &words(&[0x2_0010, 1, AAC.len() as u32]));
                let trun = atom(b"trun", &words(&[1, FRAMES, offset]));
                [tfhd, trun].concat()
            };
            let moof = |offset: u32| {
                let mfhd = atom(b"mfhd", &words(&[0, n + 1]));
                atom(b"moof", &[mfhd, atom(b"traf", &traf(offset))].concat())
            };
            let offset = moof(0).len() as u32 + 8;
            let mut data = AAC.repeat(FRAMES as usize);
            data.resize(160_000, 0);
            [moof(offset), atom(b"mdat", &data)].concat()
        };
        let size = media(0).len() as u32;
        let mut sidx = words(&[0, 1, 44_100, 0, 0, fragments]);
        for _ in 0..fragments {
            sidx.extend(words(&[size, FRAMES * 1024, 0x9000_0000]));
        }
        let mut out = atom(b"ftyp", b"dash\0\0\0\0iso6mp41");
        out.extend(atom(b"moov", &moov));
        out.extend(atom(b"sidx", &sidx));
        for n in 0..fragments {
            out.extend(media(n));
        }
        out
    }

    /// Cuenta lo que se lee, que es lo que habría que descargar.
    struct CountingSource {
        inner: MemorySource,
        read: Arc<AtomicU64>,
    }

    impl Read for CountingSource {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            let n = self.inner.read(buf)?;
            self.read.fetch_add(n as u64, Ordering::Relaxed);
            Ok(n)
        }
    }

    impl Seek for CountingSource {
        fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
            self.inner.seek(pos)
        }
    }

    impl MediaSource for CountingSource {
        fn is_seekable(&self) -> bool {
            true
        }

        fn byte_len(&self) -> Option<u64> {
            self.inner.byte_len()
        }
    }

    #[test]
    fn a_long_episode_opens_and_seeks_without_reading_it_all() {
        let bytes = build_fragmented_m4a(1100); // ~3 horas, 176 MB
        let read = Arc::new(AtomicU64::new(0));
        let mut deck = AudioDeck::from_source(
            "ep".to_string(),
            Box::new(CountingSource {
                inner: MemorySource::new(bytes),
                read: Arc::clone(&read),
            }),
            Some("m4a"),
            48_000,
            0,
        )
        .unwrap();
        assert!((10_980_000..10_990_000).contains(&deck.duration_ms), "{}", deck.duration_ms);
        assert!(read.load(Ordering::Relaxed) < 200_000, "{read:?}");

        deck.seek(9_000_000).unwrap();
        assert_eq!(deck.position_ms(), 9_000_000);
        assert!(read.load(Ordering::Relaxed) < 1_000_000, "{read:?}");

        // Lo que queda desde ahí es exactamente lo que falta para el final.
        let target = deck.duration_ms - 25_300;
        deck.seek(target).unwrap();
        let (mut frames, mut out) = (0u64, Vec::new());
        loop {
            match deck.read_frames(FRAME_BLOCK_FRAMES, &mut out).unwrap() {
                0 => break,
                n => frames += n as u64,
            }
        }
        let left = frames * 1000 / 48_000;
        assert!((25_200..25_400).contains(&left), "{left}");
        assert!(deck.position_ms().abs_diff(deck.duration_ms) < 100);

        deck.seek(1_000).unwrap();
        assert!(deck.read_frames(FRAME_BLOCK_FRAMES, &mut out).unwrap() > 0);
    }

    #[test]
    fn speed_changes_duration_but_not_pitch() {
        for speed in [0.8f32, 1.25, 1.5, 2.0] {
            let mut deck = AudioDeck::from_source(
                "voz".to_string(),
                Box::new(MemorySource::new(build_wav_mono_pcm(44_100, 6_000))),
                Some("wav"),
                48_000,
                0,
            )
            .unwrap();
            deck.set_speed(speed);
            let (mut left, mut out) = (Vec::new(), Vec::new());
            while deck.read_frames(FRAME_BLOCK_FRAMES, &mut out).unwrap() > 0 {
                left.extend(out.iter().step_by(2).copied());
            }
            let seconds = left.len() as f32 / 48_000.0;
            assert!((seconds - 6.0 / speed).abs() < 0.12, "{speed}: {seconds}");
            assert!(deck.position_ms().abs_diff(6_000) < 200, "{speed}: {}", deck.position_ms());
            // El tono de prueba es de 440 Hz y debe seguir siéndolo.
            let middle = &left[48_000..96_000];
            let rises = middle.windows(2).filter(|w| w[0] < 0.0 && w[1] >= 0.0).count();
            assert!((434..=446).contains(&rises), "{speed}: {rises} Hz");
            // Sin chasquidos en las uniones.
            let jump = middle.windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0, f32::max);
            assert!(jump < 0.06, "{speed}: {jump}");
        }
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

    #[test]
    fn order_socket_addrs_prefers_ipv4_while_keeping_ipv6() {
        let v6_a: SocketAddr = "[2607:f8b0::1]:443".parse().unwrap();
        let v4_a: SocketAddr = "142.250.1.1:443".parse().unwrap();
        let v6_b: SocketAddr = "[2607:f8b0::2]:443".parse().unwrap();
        let v4_b: SocketAddr = "142.250.1.2:443".parse().unwrap();
        let ordered = order_socket_addrs(vec![v6_a, v4_a, v6_b, v4_b]);
        assert_eq!(ordered, vec![v4_a, v4_b, v6_a, v6_b]);
    }

    #[test]
    fn pulse_buffer_bytes_aligns_to_frame_size() {
        // 48 kHz stereo f32 = 8 bytes/frame, 384 bytes/ms
        let tlength = pulse_buffer_bytes(48_000, 2, 4, PULSE_TLENGTH_MS);
        let prebuf = pulse_buffer_bytes(48_000, 2, 4, PULSE_PREBUF_MS);
        let minreq = pulse_buffer_bytes(48_000, 2, 4, PULSE_MINREQ_MS);
        assert_eq!(tlength % 8, 0);
        assert_eq!(prebuf % 8, 0);
        assert_eq!(minreq % 8, 0);
        assert!(tlength > prebuf && prebuf > minreq);
    }

    #[test]
    fn http_range_source_prefetches_ahead_and_streams_early() {
        use std::net::TcpListener;

        let total_size = CHUNK_SIZE * 3 + 4096;
        let payload: Vec<u8> = (0..total_size).map(|i| (i % 251) as u8).collect();
        let payload_srv = Arc::new(payload.clone());
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let stop = Arc::new(AtomicBool::new(false));
        let stop_srv = Arc::clone(&stop);

        let srv = thread::spawn(move || {
            listener.set_nonblocking(true).unwrap();
            while !stop_srv.load(Ordering::Relaxed) {
                match listener.accept() {
                    Ok((mut stream, _)) => {
                        let data = Arc::clone(&payload_srv);
                        thread::spawn(move || {
                            let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
                            let mut req = [0u8; 2048];
                            let n = stream.read(&mut req).unwrap_or(0);
                            let text = String::from_utf8_lossy(&req[..n]);
                            let mut start = 0usize;
                            let mut end = data.len() - 1;
                            for line in text.lines() {
                                if let Some(r) = line.strip_prefix("Range: bytes=") {
                                    let parts: Vec<&str> = r.trim().split('-').collect();
                                    if parts.len() == 2 {
                                        start = parts[0].parse().unwrap_or(0);
                                        end = parts[1]
                                            .parse()
                                            .unwrap_or(data.len() - 1)
                                            .min(data.len() - 1);
                                    }
                                }
                            }
                            if start >= data.len() {
                                let _ = stream.write_all(b"HTTP/1.1 416 Range Not Satisfiable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                                return;
                            }
                            let slice = &data[start..=end];
                            let header = format!(
                                "HTTP/1.1 206 Partial Content\r\nContent-Length: {}\r\nContent-Range: bytes {}-{}/{}\r\nConnection: close\r\n\r\n",
                                slice.len(),
                                start,
                                end,
                                data.len()
                            );
                            if stream.write_all(header.as_bytes()).is_err() {
                                return;
                            }
                            // Entrega progresiva: primeros 16 KiB al instante y el resto en pasos.
                            let head = slice.len().min(16 * 1024);
                            let _ = stream.write_all(&slice[..head]);
                            let _ = stream.flush();
                            for part in slice[head..].chunks(32 * 1024) {
                                thread::sleep(Duration::from_millis(5));
                                if stream.write_all(part).is_err() {
                                    break;
                                }
                            }
                        });
                    }
                    Err(ref e) if e.kind() == io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(5));
                    }
                    Err(_) => break,
                }
            }
        });

        let url = format!("http://{addr}/audio.m4a");
        let mut src = HttpRangeSource::open(url, "NeoFyTest/1.0".to_string()).unwrap();
        assert_eq!(src.byte_len(), Some(total_size as u64));

        // Leer los primeros 8 KiB llega de inmediato por streaming.
        let mut head = vec![0u8; 8192];
        src.read_exact(&mut head).unwrap();
        assert_eq!(&head[..], &payload[..8192]);

        // Esperar un instante para que el hilo en segundo plano precargue bloques siguientes.
        thread::sleep(Duration::from_millis(120));
        {
            let st = src.shared.0.lock().unwrap();
            assert!(
                st.chunks.contains_key(&1),
                "El bloque 1 debería haberse precargado en segundo plano"
            );
        }

        // Verificar lectura completa hasta el final y seek al principio.
        let mut rest = Vec::new();
        src.read_to_end(&mut rest).unwrap();
        assert_eq!(head.len() + rest.len(), total_size);
        assert_eq!(&rest[..], &payload[8192..]);

        src.seek(SeekFrom::Start(CHUNK_SIZE as u64 + 17)).unwrap();
        let mut probe = [0u8; 64];
        src.read_exact(&mut probe).unwrap();
        assert_eq!(&probe[..], &payload[CHUNK_SIZE + 17..CHUNK_SIZE + 17 + 64]);

        drop(src);
        stop.store(true, Ordering::Relaxed);
        let _ = srv.join();
    }

    #[test]
    fn http_range_source_surfaces_http_403_immediately() {
        use std::net::TcpListener;

        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let srv = thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut req = [0u8; 1024];
                let _ = stream.read(&mut req);
                let _ = stream.write_all(
                    b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                );
            }
        });

        let url = format!("http://{addr}/blocked.m4a");
        let err = HttpRangeSource::open(url, "NeoFyTest/1.0".to_string())
            .err()
            .expect("debe devolver error 403");
        assert_eq!(err.code(), "http_403");
        let _ = srv.join();
    }

    #[test]
    fn canciones_descargadas_se_leen_del_disco() {
        let abrir = |ruta: String| {
            open_http_deck("t".into(), format!("file:{ruta}"), 0, None, None, 48_000)
                .err()
                .expect("debe fallar")
                .code()
        };
        assert_eq!(abrir("/no/existe.m4a".into()), "io_error");
        let ruta = std::env::temp_dir().join(format!("neofy-disco-{}.m4a", std::process::id()));
        std::fs::write(&ruta, b"no es audio").unwrap();
        let codigo = abrir(ruta.display().to_string());
        let _ = std::fs::remove_file(&ruta);
        assert_eq!(codigo, "decode_error");
    }
}
