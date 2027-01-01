//! Sesion de librespot: credenciales en cache, dispositivo Connect propio y
//! eventos hacia Kotlin. Una sola sesion, un solo `Player`, una sola salida.

use crate::reproduccion::{espera, Reproduccion};
use crate::sink::AndroidSink;
use futures_util::StreamExt;
use http::Method;
use jni::objects::{GlobalRef, JValue};
use jni::JavaVM;
use librespot_connect::{
    ConnectConfig, LoadContextOptions, LoadRequest, LoadRequestOptions, Options, PlayingTrack, Spirc,
};
use librespot_core::authentication::Credentials;
use librespot_core::cache::Cache;
use librespot_core::config::{DeviceType, SessionConfig};
use librespot_core::dealer::protocol::Message;
use librespot_core::session::Session;
use librespot_core::error::ErrorKind;
use librespot_core::Error;
use librespot_metadata::audio::UniqueFields;
use librespot_protocol::connect::{Cluster, ClusterUpdate};
use librespot_playback::config::{Bitrate, PlayerConfig};
use librespot_playback::mixer::softmixer::SoftMixer;
use librespot_playback::mixer::{Mixer, MixerConfig};
use librespot_playback::player::{Player, PlayerEvent};
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;
use tokio::runtime::Runtime;
use tokio::sync::Notify;

/// Entrar en la cuenta no puede quedarse esperando para siempre.
const LIMITE_CONEXION: Duration = Duration::from_secs(45);
/// Pasado este rato nadie espera ya que suene lo que toco.
const PEDIDA_VALE: Duration = Duration::from_secs(60);
/// Mismo cliente OAuth que `SpotifyAuth.clientId` en Dart.
const CLIENTE_KEYMASTER: &str = "65b708073fc0480ea92a077233ca87bd";

pub struct Motor {
    rt: Runtime,
    vm: JavaVM,
    callback: GlobalRef,
    spirc: Mutex<Option<Arc<Spirc>>>,
    sesion: Mutex<Option<Session>>,
    /// Generacion de conexion: descarta eventos de una sesion ya sustituida.
    generacion: Mutex<u64>,
    reproduccion: Mutex<Reproduccion>,
    /// Dispositivos de la cuenta y cola, tal como los anuncia Spotify Connect.
    cuenta: Mutex<Option<Value>>,
    red: Notify,
    /// Hay que rehacer la sesion ya: cambio de red o de ajustes de audio.
    rehacer: Notify,
    /// Lo que se pidio mientras la sesion entraba: suena en cuanto la haya.
    pedida: Mutex<Option<(std::time::Instant, String, String)>>,
    dir: Mutex<Option<PathBuf>>,
}

/// Ajustes de audio que escribe la interfaz en `motor.json`.
struct Opciones {
    bitrate: Bitrate,
    cache: u64,
}

impl Opciones {
    fn leer(dir: &Path) -> Self {
        let j: Value = std::fs::read_to_string(dir.join("motor.json"))
            .ok()
            .and_then(|t| serde_json::from_str(&t).ok())
            .unwrap_or_default();
        Self {
            bitrate: match j["bitrate"].as_u64() {
                Some(96) => Bitrate::Bitrate96,
                Some(320) => Bitrate::Bitrate320,
                _ => Bitrate::Bitrate160,
            },
            cache: j["cacheMb"].as_u64().unwrap_or(256).clamp(64, 4096) << 20,
        }
    }
}

static MOTOR: OnceLock<Motor> = OnceLock::new();

pub fn iniciar(vm: JavaVM, callback: GlobalRef) -> bool {
    if MOTOR.get().is_some() {
        return true;
    }
    let rt = match tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .thread_name("neofy-rt")
        .enable_all()
        .build()
    {
        Ok(rt) => rt,
        Err(_) => return false,
    };
    MOTOR
        .set(Motor {
            rt,
            vm,
            callback,
            spirc: Mutex::new(None),
            sesion: Mutex::new(None),
            generacion: Mutex::new(0),
            reproduccion: Mutex::new(Reproduccion::default()),
            cuenta: Mutex::new(None),
            red: Notify::new(),
            rehacer: Notify::new(),
            pedida: Mutex::new(None),
            dir: Mutex::new(None),
        })
        .is_ok()
}

fn motor() -> Option<&'static Motor> {
    MOTOR.get()
}

fn emitir(m: &Motor, v: Value) {
    if let Ok(mut env) = m.vm.attach_current_thread() {
        if let Ok(s) = env.new_string(v.to_string()) {
            let _ = env.call_method(
                &m.callback,
                "onEvent",
                "(Ljava/lang/String;)V",
                &[JValue::Object(&s)],
            );
        }
        if env.exception_check().unwrap_or(false) {
            let _ = env.exception_clear();
        }
    }
}

fn id_dispositivo(nombre: &str) -> String {
    use sha1::{Digest, Sha1};
    Sha1::digest(nombre.as_bytes()).iter().map(|b| format!("{b:02x}")).collect()
}

pub fn hay_credenciales(dir: &str) -> bool {
    Cache::new(Some(PathBuf::from(dir).join("cred")), None::<PathBuf>, None::<PathBuf>, None)
        .map(|c| c.credentials().is_some())
        .unwrap_or(false)
}

/// Conecta con `token` (primer inicio de sesion) o con las credenciales de la
/// cache (inicios posteriores). Los fallos salen como evento, nunca con panico.
pub fn conectar(dir: String, token: Option<String>, nombre: String) {
    let Some(m) = motor() else { return };
    let gen = {
        let mut g = m.generacion.lock().unwrap();
        *g += 1;
        *g
    };
    desconectar_sin_evento(m);
    let base = PathBuf::from(&dir);
    // Las transiciones se leen de este archivo mientras suena la musica.
    std::env::set_var("NEOFY_TRANSITIONS_FILE", base.join("transiciones"));
    *m.dir.lock().unwrap() = Some(base.clone());
    if token.is_none() {
        recuperar_ultima(m, &base);
    } else {
        *m.reproduccion.lock().unwrap() = Reproduccion::default();
    }
    m.rt.spawn(async move {
        let vigente = || *m.generacion.lock().unwrap() == gen;
        let mut token = token;
        let mut intento = 0;
        loop {
            let autorizando = token.is_some();
            let mut conecto = false;
            let r = ejecutar(m, gen, &dir, token.take(), &nombre, &mut conecto).await;
            if !vigente() {
                return;
            }
            // Solo un rechazo de la cuenta (o fallar recien autorizado) lleva a
            // iniciar sesion. Lo demas es la red: se conserva todo y se reintenta.
            if let Err(e) = &r {
                if (autorizando && !conecto) || rechazo_de_cuenta(e) {
                    emitir(m, json!({"t":"error","etapa":"sesion","m":e.to_string()}));
                    emitir(m, json!({"t":"desconectado"}));
                    return;
                }
                log::warn!("sesion: {e}");
            }
            m.spirc.lock().unwrap().take();
            if let Some(s) = m.sesion.lock().unwrap().take() {
                s.shutdown();
            }
            {
                let mut rep = m.reproduccion.lock().unwrap();
                rep.cortar();
                rep.guardar(&base.join(ULTIMA));
            }
            crate::shared_buffer().set_sonando(false);
            if conecto {
                intento = 0;
            }
            emitir(m, json!({"t":"reconectando"}));
            if !matches!(r, Ok(true)) {
                let _ = tokio::time::timeout(espera(intento), m.red.notified()).await;
                intento += 1;
            }
            if !vigente() {
                return;
            }
        }
    });
}

fn rechazo_de_cuenta(e: &Error) -> bool {
    matches!(e.kind, ErrorKind::PermissionDenied | ErrorKind::Unauthenticated)
        && !e.to_string().contains("another access point")
}

const ULTIMA: &str = "ultima.json";

/// Al abrir la app se ve, en pausa, lo que sonaba la ultima vez.
fn recuperar_ultima(m: &Motor, dir: &Path) {
    let mut g = m.reproduccion.lock().unwrap();
    if g.uri.is_some() {
        return;
    }
    let Some(r) = Reproduccion::leer(&dir.join(ULTIMA)) else { return };
    let (ficha, contexto, pos) = (r.ficha.clone(), r.contexto.clone(), r.posicion());
    let (aleatorio, repetir, pista) = (r.aleatorio, r.repetir, r.repetir_pista);
    *g = r;
    drop(g);
    let Some(ficha) = ficha else { return };
    if let Some(c) = contexto {
        emitir(m, c);
    }
    emitir(m, ficha);
    emitir(m, json!({"t":"aleatorio","v":aleatorio}));
    emitir(m, json!({"t":"repetir","contexto":repetir,"pista":pista}));
    emitir(m, json!({"t":"estado","s":"paused","pos":pos}));
}

fn guardar_ultima(m: &Motor) {
    if let Some(d) = m.dir.lock().unwrap().as_ref() {
        m.reproduccion.lock().unwrap().guardar(&d.join(ULTIMA));
    }
}

/// `cambio`: la red ya no es la misma y los sockets abiertos no sirven. Sin
/// rehacer la sesion, la cancion siguiente tardaria mas de un minuto en fallar.
pub fn reintentar(cambio: bool) {
    let Some(m) = motor() else { return };
    m.red.notify_waiters();
    if cambio {
        m.rehacer.notify_waiters();
    }
}

async fn ejecutar(
    m: &'static Motor,
    gen: u64,
    dir: &str,
    token: Option<String>,
    nombre: &str,
    conecto: &mut bool,
) -> Result<bool, Error> {
    let base = PathBuf::from(dir);
    let opciones = Opciones::leer(&base);
    let cache = Cache::new(
        Some(base.join("cred")),
        Some(base.join("vol")),
        Some(base.join("audio")),
        Some(opciones.cache),
    )?;
    let credenciales = match token {
        Some(t) => Credentials::with_access_token(t),
        None => cache
            .credentials()
            .ok_or_else(|| Error::unauthenticated("no hay credenciales guardadas"))?,
    };

    // El token de la autorizacion se pide con el cliente Keymaster (el de Desktop,
    // con retorno en 127.0.0.1). La sesion, el client-token y el user-agent deben
    // declarar ese mismo cliente o login5 responde "invalid credentials": lo primero
    // se fija aqui y lo demas en tool/librespot/android-keymaster.patch.
    let sesion_cfg = SessionConfig {
        client_id: CLIENTE_KEYMASTER.to_string(),
        device_id: id_dispositivo(nombre),
        ..SessionConfig::default()
    };
    let sesion = Session::new(sesion_cfg, Some(cache));
    let mezclador: Arc<dyn Mixer> = Arc::new(SoftMixer::open(MixerConfig::default())?);
    let jugador = Player::new(
        PlayerConfig { bitrate: opciones.bitrate, ..PlayerConfig::default() },
        sesion.clone(),
        mezclador.get_soft_volume(),
        || Box::new(AndroidSink),
    );

    let cfg = ConnectConfig {
        name: nombre.to_string(),
        device_type: DeviceType::Smartphone,
        // El volumen lo llevan los botones del movil; librespot empezaria al 50 %.
        initial_volume: u16::MAX,
        ..ConnectConfig::default()
    };
    *m.cuenta.lock().unwrap() = None;
    let mut avisos = sesion
        .dealer()
        .listen_for("hm://connect-state/v1/cluster", Message::from_raw::<ClusterUpdate>)?;
    m.rt.spawn(async move {
        while let Some(aviso) = avisos.next().await {
            if *m.generacion.lock().unwrap() != gen {
                break;
            }
            if let Some(c) = aviso.ok().and_then(|mut a| a.cluster.take()) {
                *m.cuenta.lock().unwrap() = Some(resumir(&c));
            }
        }
    });
    let entrada = Spirc::new(cfg, sesion.clone(), credenciales, jugador.clone(), mezclador);
    let (spirc, tarea) = tokio::time::timeout(LIMITE_CONEXION, entrada)
        .await
        .map_err(|_| Error::deadline_exceeded("Spotify no responde"))??;
    if *m.generacion.lock().unwrap() != gen {
        let _ = spirc.shutdown();
        return Ok(false);
    }
    *conecto = true;
    let spirc = Arc::new(spirc);
    *m.spirc.lock().unwrap() = Some(spirc.clone());
    *m.sesion.lock().unwrap() = Some(sesion.clone());
    emitir(
        m,
        json!({"t":"conectado","usuario":sesion.username(),"dispositivo":sesion.device_id()}),
    );

    let mut eventos = jugador.get_player_event_channel();
    let reenvio = m.rt.spawn(async move {
        while let Some(e) = eventos.recv().await {
            if *m.generacion.lock().unwrap() != gen {
                break;
            }
            // Otro dispositivo de la cuenta tambien puede mandar musica aqui.
            if matches!(e, PlayerEvent::Loading { .. } | PlayerEvent::Playing { .. }) && sin_premium(m) {
                if let Some(s) = m.spirc.lock().unwrap().as_ref() {
                    let _ = s.pause();
                }
            }
            let guardar = matches!(
                e,
                PlayerEvent::Playing { .. } | PlayerEvent::Paused { .. } | PlayerEvent::Stopped { .. }
            );
            let v = {
                let mut r = m.reproduccion.lock().unwrap();
                anotar(&mut r, &e);
                let v = evento(e, &r);
                if let Some(v) = v.as_ref().filter(|v| v["t"] == "pista") {
                    r.ficha = Some(v.clone());
                }
                v
            };
            if guardar {
                guardar_ultima(m);
            }
            if let Some(v) = v {
                emitir(m, v);
            }
        }
    });

    let pedida = m.pedida.lock().unwrap().take().filter(|(t, ..)| t.elapsed() < PEDIDA_VALE);
    if let Some((_, cmd, arg)) = pedida {
        if let Err(e) = comando(&cmd, &arg) {
            emitir(m, json!({"t":"error","etapa":"sesion","m":e}));
        }
    } else if m.reproduccion.lock().unwrap().seguir_solo() {
        if let Err(e) = restaurar(m, &spirc) {
            emitir(m, json!({"t":"error","etapa":"sesion","m":e.to_string()}));
        }
    }

    // El tipo de cuenta llega poco despues de entrar.
    let producto = {
        let sesion = sesion.clone();
        m.rt.spawn(async move {
            for _ in 0..10 {
                tokio::time::sleep(Duration::from_secs(1)).await;
                if let Some(tipo) = sesion.get_user_attribute("type") {
                    emitir(m, json!({"t":"cuenta","tipo":tipo}));
                    return;
                }
            }
        })
    };

    let rehacer = tokio::select! {
        _ = tarea => false,
        _ = m.rehacer.notified() => true,
    };
    producto.abort();
    reenvio.abort();
    Ok(rehacer)
}

fn anotar(r: &mut Reproduccion, e: &PlayerEvent) {
    match e {
        PlayerEvent::Loading { track_id, .. } => r.abriendo = track_id.to_uri().ok(),
        PlayerEvent::Playing { position_ms, .. } => r.estado(true, *position_ms),
        PlayerEvent::Paused { position_ms, .. } => r.estado(false, *position_ms),
        PlayerEvent::Stopped { .. } => r.detenida(),
        PlayerEvent::EndOfTrack { .. } => r.terminada(),
        PlayerEvent::PositionCorrection { position_ms, .. }
        | PlayerEvent::Seeked { position_ms, .. } => r.mover(*position_ms),
        PlayerEvent::TrackChanged { audio_item } => r.pista(audio_item.uri.clone()),
        PlayerEvent::ShuffleChanged { shuffle } => r.aleatorio = *shuffle,
        PlayerEvent::RepeatChanged { context, track } => {
            r.repetir = *context;
            r.repetir_pista = *track;
        }
        _ => {}
    }
}

/// Vuelve a cargar lo que sonaba en la misma pista y posicion.
fn restaurar(m: &Motor, spirc: &Spirc) -> Result<(), Error> {
    let r = {
        let mut g = m.reproduccion.lock().unwrap();
        let copia = g.clone();
        g.restaurada();
        copia
    };
    let Some(uri) = r.uri.clone() else { return Ok(()) };
    let opciones = LoadRequestOptions {
        start_playing: true,
        seek_to: r.posicion(),
        context_options: Some(LoadContextOptions::Options(Options {
            shuffle: r.aleatorio,
            repeat: r.repetir,
            repeat_track: r.repetir_pista,
        })),
        playing_track: Some(PlayingTrack::Uri(uri.clone())),
    };
    let peticion = match r.orden {
        Some((cmd, arg)) if cmd.starts_with("cargarPistas") => {
            let uris = arg.split_once('|').map(|(_, u)| u).unwrap_or(&arg);
            LoadRequest::from_tracks(uris.split(',').map(str::to_string).collect(), opciones)
        }
        Some((_, arg)) => {
            let contexto = arg.split_once('#').map(|(c, _)| c).unwrap_or(&arg);
            LoadRequest::from_context_uri(contexto.to_string(), opciones)
        }
        None => LoadRequest::from_tracks(vec![uri], opciones),
    };
    spirc.activate().and_then(|_| spirc.load(peticion))
}

fn evento(e: PlayerEvent, r: &Reproduccion) -> Option<Value> {
    Some(match e {
        PlayerEvent::Playing { position_ms, .. } => json!({"t":"estado","s":"playing","pos":position_ms}),
        PlayerEvent::Paused { position_ms, .. } => json!({"t":"estado","s":"paused","pos":position_ms}),
        // Se queda en pausa donde iba: al pulsar reproducir sigue desde ahi.
        PlayerEvent::Stopped { .. } if r.uri.is_some() => {
            json!({"t":"estado","s":"paused","pos":r.posicion()})
        }
        PlayerEvent::Stopped { .. } => json!({"t":"estado","s":"stopped","pos":0}),
        PlayerEvent::SessionConnected { .. } => json!({"t":"aqui","v":true}),
        PlayerEvent::SessionDisconnected { .. } => json!({"t":"aqui","v":false}),
        PlayerEvent::Loading { .. } => json!({"t":"estado","s":"loading","pos":0}),
        PlayerEvent::EndOfTrack { .. } => json!({"t":"estado","s":"loading","pos":0}),
        // Spotify no deja oir aqui este episodio: la interfaz lo busca en YouTube.
        PlayerEvent::Unavailable { ref track_id, .. }
            if track_id.to_uri().ok().is_some_and(|u| {
                u.starts_with("spotify:episode:") && r.abriendo.as_ref() == Some(&u)
            }) =>
        {
            json!({"t":"bloqueado","uri":r.abriendo})
        }
        PlayerEvent::Unavailable { .. } => json!({"t":"error","etapa":"catalogo","m":"pista no disponible"}),
        PlayerEvent::VolumeChanged { volume } => json!({"t":"volumen","v":volume}),
        PlayerEvent::ShuffleChanged { shuffle } => json!({"t":"aleatorio","v":shuffle}),
        PlayerEvent::RepeatChanged { context, track } => {
            json!({"t":"repetir","contexto":context,"pista":track})
        }
        PlayerEvent::PositionCorrection { position_ms, .. }
        | PlayerEvent::Seeked { position_ms, .. } => json!({"t":"posicion","pos":position_ms}),
        PlayerEvent::TrackChanged { audio_item } => {
            let (artistas, album) = match &audio_item.unique_fields {
                UniqueFields::Track { artists, album, .. } => (
                    artists.0.iter().map(|a| a.name.clone()).collect::<Vec<_>>().join(", "),
                    album.clone(),
                ),
                UniqueFields::Local { artists, album, .. } => {
                    (artists.clone().unwrap_or_default(), album.clone().unwrap_or_default())
                }
                UniqueFields::Episode { show_name, .. } => (show_name.clone(), String::new()),
            };
            json!({
                "t":"pista","uri":audio_item.uri,"nombre":audio_item.name,
                "artistas":artistas,"album":album,"dur":audio_item.duration_ms,
                "portada":audio_item.covers.first().map(|c| c.url.clone()),
            })
        }
        _ => return None,
    })
}

fn desconectar_sin_evento(m: &Motor) {
    if let Some(s) = m.spirc.lock().unwrap().take() {
        let _ = s.shutdown();
    }
    if let Some(s) = m.sesion.lock().unwrap().take() {
        s.shutdown();
    }
}

pub fn desconectar() {
    let Some(m) = motor() else { return };
    *m.generacion.lock().unwrap() += 1;
    *m.dir.lock().unwrap() = None;
    *m.pedida.lock().unwrap() = None;
    *m.reproduccion.lock().unwrap() = Reproduccion::default();
    desconectar_sin_evento(m);
    m.red.notify_waiters();
}

const SIN_PREMIUM: &str = "Esta cuenta no es Premium: Spotify no permite reproducir aquí.";

/// Spotify solo permite sonar aqui con Premium. Falso mientras no se sepa.
fn sin_premium(m: &Motor) -> bool {
    let sesion = m.sesion.lock().unwrap().clone();
    sesion.and_then(|s| s.get_user_attribute("type")).is_some_and(|t| t != "premium")
}

/// Ordenes de la interfaz. Nunca se envian a otro dispositivo.
pub fn comando(cmd: &str, arg: &str) -> Result<(), String> {
    let m = motor().ok_or("motor sin iniciar")?;
    match cmd {
        // Que lista suena, para recordarlo la proxima vez.
        "contexto" => {
            m.reproduccion.lock().unwrap().contexto = serde_json::from_str(arg).ok();
            return Ok(());
        }
        // Cambio la calidad o la cache: se aplica rehaciendo la sesion.
        "rehacer" => {
            m.rehacer.notify_waiters();
            return Ok(());
        }
        "transferir" | "encolar" => return por_connect(cmd, arg),
        _ => {}
    }
    let Some(spirc) = m.spirc.lock().unwrap().clone() else {
        if cmd == "pausa" {
            *m.pedida.lock().unwrap() = None;
        }
        if cmd.starts_with("cargar") && m.dir.lock().unwrap().is_some() {
            *m.pedida.lock().unwrap() = Some((std::time::Instant::now(), cmd.into(), arg.into()));
            m.red.notify_waiters();
            return Ok(());
        }
        let mut r = m.reproduccion.lock().unwrap();
        if matches!(cmd, "play" | "alternar") && r.pendiente() {
            r.seguir_al_conectar();
            m.red.notify_waiters();
            return Ok(());
        }
        return Err("Sin conexión con Spotify".into());
    };
    if cmd != "pausa" && sin_premium(m) {
        return Err(SIN_PREMIUM.into());
    }
    // Tras un corte largo la musica espera a que se pulse reproducir.
    if matches!(cmd, "play" | "alternar" | "siguiente" | "anterior" | "saltar")
        && m.reproduccion.lock().unwrap().pendiente()
    {
        restaurar(m, &spirc).map_err(|e| e.to_string())?;
        if matches!(cmd, "play" | "alternar") {
            return Ok(());
        }
    }
    let r = match cmd {
        "activar" => spirc.activate(),
        "play" => spirc.play(),
        "pausa" => spirc.pause(),
        "alternar" => spirc.play_pause(),
        "siguiente" => spirc.next(),
        "anterior" => spirc.prev(),
        // Avanza en la cola hasta la posicion tocada, sin perder lo demas.
        "saltar" => {
            let n = arg.parse::<usize>().map_err(|e| e.to_string())?.clamp(1, 20);
            (0..n).try_for_each(|_| spirc.next())
        }
        "aleatorio" => spirc.shuffle(arg == "1"),
        "repetir" => spirc.repeat(arg == "1"),
        "repetirPista" => spirc.repeat_track(arg == "1"),
        "volumen" => spirc.set_volume(arg.parse::<u16>().map_err(|e| e.to_string())?),
        "posicion" => spirc.set_position_ms(arg.parse::<u32>().map_err(|e| e.to_string())?),
        "cargar" | "cargarPistas" | "cargarAleatorio" | "cargarPistasAleatorio" => {
            // Con contexto: `contexto` o `contexto#pista` para empezar en esa pista.
            // Con pistas: `posicion|uri,uri,...` o `posicion@ms|uri,...`.
            m.reproduccion.lock().unwrap().cargar(cmd, arg);
            let mut opciones = LoadRequestOptions { start_playing: true, ..Default::default() };
            if cmd.ends_with("Aleatorio") {
                opciones.context_options =
                    Some(LoadContextOptions::Options(Options { shuffle: true, ..Default::default() }));
            }
            let peticion = if cmd.starts_with("cargarPistas") {
                let (desde, uris) = arg.split_once('|').unwrap_or(("0", arg));
                let (desde, ms) = desde.split_once('@').unwrap_or((desde, "0"));
                opciones.seek_to = ms.parse().unwrap_or(0);
                let desde = desde.parse::<u32>().unwrap_or(0);
                if desde > 0 {
                    opciones.playing_track = Some(PlayingTrack::Index(desde));
                }
                LoadRequest::from_tracks(uris.split(',').map(str::to_string).collect(), opciones)
            } else {
                let (contexto, pista) = arg.split_once('#').unwrap_or((arg, ""));
                if !pista.is_empty() {
                    opciones.playing_track = Some(PlayingTrack::Uri(pista.to_string()));
                }
                LoadRequest::from_context_uri(contexto.to_string(), opciones)
            };
            spirc.activate().and_then(|_| spirc.load(peticion))
        }
        otro => return Err(format!("orden desconocida: {otro}")),
    };
    r.map_err(|e| e.to_string())
}

/// Token de la sesion para la API web. Sale de login5 (lo guarda y renueva
/// librespot); `hm://keymaster/token` responde 403 desde agosto de 2025.
pub fn token() -> Result<String, String> {
    let m = motor().ok_or("motor sin iniciar")?;
    let sesion = m.sesion.lock().unwrap().clone().ok_or("sin sesion")?;
    m.rt.block_on(async { sesion.login5().auth_token().await })
        .map(|t| t.access_token)
        .map_err(|e| e.to_string())
}

/// Acompaña a `token` en las peticiones a los servidores internos de Spotify.
pub fn token_cliente() -> Result<String, String> {
    let m = motor().ok_or("motor sin iniciar")?;
    let sesion = m.sesion.lock().unwrap().clone().ok_or("sin sesion")?;
    m.rt.block_on(async {
        let sp = sesion.spclient();
        tokio::time::timeout(Duration::from_secs(12), sp.client_token()).await
    })
    .map_err(|_| "Spotify no responde".to_string())?
    .map_err(|e| e.to_string())
}

fn resumir(c: &Cluster) -> Value {
    let dispositivos: Vec<Value> = c
        .device
        .iter()
        .filter(|(_, d)| d.can_play)
        .map(|(id, d)| {
            let tipo = format!("{:?}", d.device_type.enum_value_or_default()).to_lowercase();
            json!({"id":id,"name":d.name,"type":tipo,"is_active":*id == c.active_device_id})
        })
        .collect();
    let siguientes: Vec<&str> = c
        .player_state
        .next_tracks
        .iter()
        .map(|t| t.uri.as_str())
        .filter(|u| u.starts_with("spotify:track:") || u.starts_with("spotify:episode:"))
        .take(30)
        .collect();
    json!({"devices":dispositivos,"siguientes":siguientes})
}

/// Ultimo estado de la cuenta en Connect (JSON) o cadena vacia si no ha llegado.
pub fn cuenta() -> String {
    motor()
        .and_then(|m| m.cuenta.lock().unwrap().as_ref().map(Value::to_string))
        .unwrap_or_default()
}

/// Lleva la musica a otro dispositivo o añade a la cola por Connect, sin la API web.
fn por_connect(cmd: &str, arg: &str) -> Result<(), String> {
    let m = motor().ok_or("motor sin iniciar")?;
    let sesion = m.sesion.lock().unwrap().clone().ok_or("Sin conexión con Spotify")?;
    let yo = sesion.device_id().to_string();
    m.rt.block_on(async {
        let sp = sesion.spclient();
        let peticion = async {
            if cmd == "transferir" {
                // Mismo origen y destino: desde el dispositivo que este activo.
                return sp.transfer(arg, arg, None).await;
            }
            let cuerpo = json!({"command":{
                "endpoint":"add_to_queue",
                "track":{"uri":arg,"metadata":{"is_queued":"true"},"provider":"queue"},
                "logging_params":{},
            }})
            .to_string();
            let ruta = format!("/connect-state/v1/player/command/from/{yo}/to/{yo}");
            sp.request_as_json(&Method::POST, &ruta, None, Some(&cuerpo)).await
        };
        tokio::time::timeout(Duration::from_secs(12), peticion).await
    })
    .map_err(|_| "Spotify no responde".to_string())?
    .map(|_| ())
    .map_err(|e| e.to_string())
}

/// Quien compuso, produjo e interpreta una cancion.
pub fn creditos(id: &str) -> Result<String, String> {
    if id.is_empty() || !id.chars().all(|c| c.is_ascii_alphanumeric()) {
        return Err("id no valido".into());
    }
    let m = motor().ok_or("motor sin iniciar")?;
    let sesion = m.sesion.lock().unwrap().clone().ok_or("sin sesion")?;
    let ruta = format!("/track-credits-view/v0/experimental/{id}/credits");
    let r = m
        .rt
        .block_on(async {
            let sp = sesion.spclient();
            let peticion = sp.request_as_json(&Method::GET, &ruta, None, None);
            tokio::time::timeout(Duration::from_secs(12), peticion).await
        })
        .map_err(|_| "Spotify no responde")?
        .map_err(|e| e.to_string())?;
    String::from_utf8(r.to_vec()).map_err(|e| e.to_string())
}
