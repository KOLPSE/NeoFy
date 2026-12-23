//! Motor de NeoFy Android.
//!
//! Una sola salida: Kotlin (AudioTrack) tira de `nativeRead` y el motor llena
//! el bufer con el `Sink` de librespot (o con una senal de prueba). Las
//! muestras no pasan por Dart. El control va por JNI y los eventos suben a
//! Kotlin como JSON, sin sondeos.

mod buffer;
mod reproduccion;
mod session;
mod sink;

use jni::objects::{JObject, JShortArray, JString};
use jni::sys::{jboolean, jint, jstring, JNI_FALSE, JNI_TRUE};
use jni::JNIEnv;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::OnceLock;
use std::time::Duration;

pub use buffer::PcmBuffer;
pub use sink::AndroidSink;

pub const SAMPLE_RATE: u32 = librespot_playback::SAMPLE_RATE;
pub const CHANNELS: u32 = librespot_playback::NUM_CHANNELS as u32;

static RUNNING: AtomicBool = AtomicBool::new(false);
static TONO: AtomicBool = AtomicBool::new(false);
static PHASE: AtomicU32 = AtomicU32::new(0);

/// Bufer compartido entre el `Sink` de librespot y AudioTrack.
pub fn shared_buffer() -> &'static PcmBuffer {
    static B: OnceLock<PcmBuffer> = OnceLock::new();
    // 0,5 s de audio estereo: acotado para no disparar la RAM.
    B.get_or_init(|| PcmBuffer::new((SAMPLE_RATE * CHANNELS / 2) as usize))
}

/// Senal de prueba: seno de 440 Hz al 20 % del fondo de escala.
fn tone(out: &mut [i16]) {
    let step = 440.0_f32 / SAMPLE_RATE as f32;
    let mut phase = PHASE.load(Ordering::Relaxed) as f32 / u32::MAX as f32;
    for frame in out.chunks_mut(CHANNELS as usize) {
        let v = ((phase * std::f32::consts::TAU).sin() * 0.2 * i16::MAX as f32) as i16;
        frame.fill(v);
        phase = (phase + step).fract();
    }
    PHASE.store((phase * u32::MAX as f32) as u32, Ordering::Relaxed);
}

fn texto(env: &mut JNIEnv, s: &JString) -> Option<String> {
    if s.is_null() {
        return None;
    }
    env.get_string(s).ok().map(Into::into)
}

fn a_jstring(env: &mut JNIEnv, s: &str) -> jstring {
    env.new_string(s).map(|j| j.into_raw()).unwrap_or(std::ptr::null_mut())
}

/// Registra la JVM y el objeto que recibe los eventos (`onEvent(String)`).
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeInit(
    env: JNIEnv,
    this: JObject,
) -> jboolean {
    let (Ok(vm), Ok(cb)) = (env.get_java_vm(), env.new_global_ref(&this)) else {
        return JNI_FALSE;
    };
    if session::iniciar(vm, cb) { JNI_TRUE } else { JNI_FALSE }
}

#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeHasCredentials(
    mut env: JNIEnv,
    _this: JObject,
    dir: JString,
) -> jboolean {
    match texto(&mut env, &dir) {
        Some(d) if session::hay_credenciales(&d) => JNI_TRUE,
        _ => JNI_FALSE,
    }
}

/// `token` nulo = usar las credenciales guardadas.
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeConnect(
    mut env: JNIEnv,
    _this: JObject,
    dir: JString,
    token: JString,
    nombre: JString,
) {
    let (Some(dir), Some(nombre)) = (texto(&mut env, &dir), texto(&mut env, &nombre)) else {
        return;
    };
    session::conectar(dir, texto(&mut env, &token), nombre);
}

#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeDisconnect(
    _env: JNIEnv,
    _this: JObject,
) {
    session::desconectar();
}

/// Ha vuelto la red: no esperar al siguiente intento de reconexion.
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeRetry(
    _env: JNIEnv,
    _this: JObject,
    cambio: jboolean,
) {
    session::reintentar(cambio != 0);
}

/// Devuelve "" si salio bien o el motivo del fallo.
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeCommand(
    mut env: JNIEnv,
    _this: JObject,
    cmd: JString,
    arg: JString,
) -> jstring {
    let cmd = texto(&mut env, &cmd).unwrap_or_default();
    let arg = texto(&mut env, &arg).unwrap_or_default();
    let r = session::comando(&cmd, &arg).err().unwrap_or_default();
    a_jstring(&mut env, &r)
}

/// Token de la API web. Bloquea: llamar fuera del hilo principal.
/// Devuelve "ERROR:..." si falla.
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeToken(
    mut env: JNIEnv,
    _this: JObject,
) -> jstring {
    let r = session::token().unwrap_or_else(|e| format!("ERROR:{e}"));
    a_jstring(&mut env, &r)
}

/// Devuelve al sistema la memoria que el motor ya libero. Bloquea unos ms.
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeTrim(_env: JNIEnv, _this: JObject) {
    // M_PURGE_ALL recoge mas, pero solo existe desde Android 14.
    if !ajustar_memoria(-104, 0) {
        ajustar_memoria(-101, 0); // M_PURGE
    }
}

/// `false` si este Android no conoce el ajuste.
#[cfg_attr(not(target_os = "android"), allow(unused_variables))]
fn ajustar_memoria(parametro: i32, valor: i32) -> bool {
    #[cfg(target_os = "android")]
    {
        extern "C" {
            fn mallopt(param: i32, value: i32) -> i32;
        }
        // SAFETY: existe desde Android 8 y admite cualquier hilo.
        return unsafe { mallopt(parametro, valor) } != 0;
    }
    #[cfg(not(target_os = "android"))]
    false
}

/// Token de cliente que acompaña al de la sesion, o cadena vacia. Bloquea.
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeClientToken(
    mut env: JNIEnv,
    _this: JObject,
) -> jstring {
    a_jstring(&mut env, &session::token_cliente().unwrap_or_default())
}

/// Dispositivos y cola de la cuenta segun Connect (JSON) o cadena vacia.
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeAccount(
    mut env: JNIEnv,
    _this: JObject,
) -> jstring {
    a_jstring(&mut env, &session::cuenta())
}

/// Creditos de una cancion (JSON de Spotify) o cadena vacia.
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeCredits(
    mut env: JNIEnv,
    _this: JObject,
    id: JString,
) -> jstring {
    let r = texto(&mut env, &id).and_then(|id| session::creditos(&id).ok()).unwrap_or_default();
    a_jstring(&mut env, &r)
}

#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeTone(
    _env: JNIEnv,
    _this: JObject,
    activo: jboolean,
) {
    TONO.store(activo != 0, Ordering::SeqCst);
}

#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeStart(
    _env: JNIEnv,
    _this: JObject,
) -> jboolean {
    PHASE.store(0, Ordering::Relaxed);
    RUNNING.store(true, Ordering::SeqCst);
    JNI_TRUE
}

/// Rellena `buf` y devuelve cuantas muestras escribio. Devuelve -1 si el motor
/// esta parado y 0 si no hay audio (espera hasta 50 ms antes de volver).
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeRead(
    env: JNIEnv,
    _this: JObject,
    buf: JShortArray,
    len: jint,
) -> jint {
    if !RUNNING.load(Ordering::SeqCst) {
        return -1;
    }
    if len <= 0 {
        return 0;
    }
    let mut tmp = vec![0i16; len as usize];
    let n = if TONO.load(Ordering::SeqCst) {
        tone(&mut tmp);
        tmp.len()
    } else {
        shared_buffer().pop_wait(&mut tmp, Duration::from_millis(50))
    };
    if n == 0 {
        return 0;
    }
    match env.set_short_array_region(&buf, 0, &tmp[..n]) {
        Ok(()) => n as jint,
        Err(_) => 0,
    }
}

/// Indica si hay algo que sonar (librespot reproduciendo, datos en cola o tono).
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeSonando(
    _env: JNIEnv,
    _this: JObject,
) -> jboolean {
    if TONO.load(Ordering::SeqCst) || shared_buffer().sonando() || !shared_buffer().is_empty() {
        JNI_TRUE
    } else {
        JNI_FALSE
    }
}

#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeStop(
    _env: JNIEnv,
    _this: JObject,
) {
    RUNNING.store(false, Ordering::SeqCst);
    TONO.store(false, Ordering::SeqCst);
    shared_buffer().clear();
}

/// Libera el motor. Es idempotente y cierra la sesion.
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeRelease(
    _env: JNIEnv,
    _this: JObject,
) -> jboolean {
    RUNNING.store(false, Ordering::SeqCst);
    TONO.store(false, Ordering::SeqCst);
    session::desconectar();
    shared_buffer().clear();
    JNI_TRUE
}

#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeVersion(
    mut env: JNIEnv,
    _this: JObject,
) -> jstring {
    let text = format!("neofy-engine/librespot-{}", librespot_core::version::SEMVER);
    a_jstring(&mut env, &text)
}
