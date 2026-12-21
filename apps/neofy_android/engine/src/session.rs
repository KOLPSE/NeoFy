//! Sesion de librespot: credenciales en cache, dispositivo Connect propio y
//! eventos hacia Kotlin. Una sola sesion, un solo `Player`, una sola salida.

use crate::sink::AndroidSink;
use jni::objects::{GlobalRef, JValue};
use jni::JavaVM;
use librespot_connect::{
    ConnectConfig, LoadContextOptions, LoadRequest, LoadRequestOptions, Options, PlayingTrack, Spirc,
};
use librespot_core::authentication::Credentials;
use librespot_core::cache::Cache;
use librespot_core::config::{DeviceType, SessionConfig};
use librespot_core::session::Session;
use librespot_core::Error;
use librespot_metadata::audio::UniqueFields;
use librespot_playback::config::PlayerConfig;
use librespot_playback::mixer::softmixer::SoftMixer;
use librespot_playback::mixer::{Mixer, MixerConfig};
use librespot_playback::player::{Player, PlayerEvent};
use serde_json::{json, Value};
use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock};
use tokio::runtime::Runtime;

const LIMITE_CACHE_AUDIO: u64 = 256 * 1024 * 1024;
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
    m.rt.spawn(async move {
        if let Err(e) = ejecutar(m, gen, dir, token, nombre).await {
            emitir(m, json!({"t":"error","etapa":"sesion","m":e.to_string()}));
        }
        if *m.generacion.lock().unwrap() == gen {
            emitir(m, json!({"t":"desconectado"}));
        }
    });
}

async fn ejecutar(
    m: &'static Motor,
    gen: u64,
    dir: String,
    token: Option<String>,
    nombre: String,
) -> Result<(), Error> {
    let base = PathBuf::from(&dir);
    let cache = Cache::new(
        Some(base.join("cred")),
        Some(base.join("vol")),
        Some(base.join("audio")),
        Some(LIMITE_CACHE_AUDIO),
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
        device_id: id_dispositivo(&nombre),
        ..SessionConfig::default()
    };
    let sesion = Session::new(sesion_cfg, Some(cache));
    let mezclador: Arc<dyn Mixer> = Arc::new(SoftMixer::open(MixerConfig::default())?);
    let jugador = Player::new(
        PlayerConfig::default(),
        sesion.clone(),
        mezclador.get_soft_volume(),
        || Box::new(AndroidSink),
    );

    let cfg = ConnectConfig {
        name: nombre,
        device_type: DeviceType::Smartphone,
        // El volumen lo llevan los botones del movil; librespot empezaria al 50 %.
        initial_volume: u16::MAX,
        ..ConnectConfig::default()
    };
    let (spirc, tarea) =
        Spirc::new(cfg, sesion.clone(), credenciales, jugador.clone(), mezclador).await?;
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
            if let Some(v) = evento(e) {
                emitir(m, v);
            }
        }
    });

    tarea.await;
    reenvio.abort();
    Ok(())
}

fn evento(e: PlayerEvent) -> Option<Value> {
    Some(match e {
        PlayerEvent::Playing { position_ms, .. } => json!({"t":"estado","s":"playing","pos":position_ms}),
        PlayerEvent::Paused { position_ms, .. } => json!({"t":"estado","s":"paused","pos":position_ms}),
        PlayerEvent::Stopped { .. } => json!({"t":"estado","s":"stopped","pos":0}),
        PlayerEvent::Loading { .. } => json!({"t":"estado","s":"loading","pos":0}),
        PlayerEvent::EndOfTrack { .. } => json!({"t":"estado","s":"loading","pos":0}),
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
    desconectar_sin_evento(m);
}

/// Ordenes de la interfaz. Nunca se envian a otro dispositivo.
pub fn comando(cmd: &str, arg: &str) -> Result<(), String> {
    let m = motor().ok_or("motor sin iniciar")?;
    let spirc = m.spirc.lock().unwrap().clone().ok_or("sin sesion")?;
    let r = match cmd {
        "activar" => spirc.activate(),
        "play" => spirc.play(),
        "pausa" => spirc.pause(),
        "alternar" => spirc.play_pause(),
        "siguiente" => spirc.next(),
        "anterior" => spirc.prev(),
        "aleatorio" => spirc.shuffle(arg == "1"),
        "repetir" => spirc.repeat(arg == "1"),
        "repetirPista" => spirc.repeat_track(arg == "1"),
        "volumen" => spirc.set_volume(arg.parse::<u16>().map_err(|e| e.to_string())?),
        "posicion" => spirc.set_position_ms(arg.parse::<u32>().map_err(|e| e.to_string())?),
        "cargar" | "cargarPistas" | "cargarAleatorio" | "cargarPistasAleatorio" => {
            // Con contexto: `contexto` o `contexto#pista` para empezar en esa pista.
            // Con pistas: `posicion|uri,uri,...`.
            let mut opciones = LoadRequestOptions { start_playing: true, ..Default::default() };
            if cmd.ends_with("Aleatorio") {
                opciones.context_options =
                    Some(LoadContextOptions::Options(Options { shuffle: true, ..Default::default() }));
            }
            let peticion = if cmd.starts_with("cargarPistas") {
                let (desde, uris) = arg.split_once('|').unwrap_or(("0", arg));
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
