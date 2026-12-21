//! Motor de NeoFy Android (A1).
//!
//! Una sola salida: Kotlin (AudioTrack) tira de `nativeRead` y el motor llena
//! el bufer con una senal de prueba o, en A2, con el `Sink` de librespot. Las
//! muestras no pasan por Dart.

mod buffer;
mod sink;

use jni::objects::{JObject, JShortArray};
use jni::sys::{jboolean, jint, jstring, JNI_FALSE, JNI_TRUE};
use jni::JNIEnv;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::OnceLock;

pub use buffer::PcmBuffer;
pub use sink::AndroidSink;

pub const SAMPLE_RATE: u32 = librespot_playback::SAMPLE_RATE;
pub const CHANNELS: u32 = librespot_playback::NUM_CHANNELS as u32;

static RUNNING: AtomicBool = AtomicBool::new(false);
static PHASE: AtomicU32 = AtomicU32::new(0);

/// Bufer compartido que alimentara la sesion de librespot en A2.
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

#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeStart(
    _env: JNIEnv,
    _this: JObject,
) -> jboolean {
    PHASE.store(0, Ordering::Relaxed);
    shared_buffer().clear();
    RUNNING.store(true, Ordering::SeqCst);
    JNI_TRUE
}

/// Rellena `buf` y devuelve cuantas muestras escribio (0 si esta parado).
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeRead(
    env: JNIEnv,
    _this: JObject,
    buf: JShortArray,
    len: jint,
) -> jint {
    if !RUNNING.load(Ordering::SeqCst) || len <= 0 {
        return 0;
    }
    let mut tmp = vec![0i16; len as usize];
    tone(&mut tmp);
    match env.set_short_array_region(&buf, 0, &tmp) {
        Ok(()) => len,
        Err(_) => 0,
    }
}

#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeStop(
    _env: JNIEnv,
    _this: JObject,
) {
    RUNNING.store(false, Ordering::SeqCst);
    shared_buffer().clear();
}

/// Libera el motor. Es idempotente y no deja hilos vivos.
#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeRelease(
    _env: JNIEnv,
    _this: JObject,
) -> jboolean {
    RUNNING.store(false, Ordering::SeqCst);
    shared_buffer().clear();
    if RUNNING.load(Ordering::SeqCst) {
        JNI_FALSE
    } else {
        JNI_TRUE
    }
}

#[no_mangle]
pub extern "system" fn Java_app_neofy_android_NativeEngine_nativeVersion(
    env: JNIEnv,
    _this: JObject,
) -> jstring {
    let text = format!("neofy-engine/librespot-{}", librespot_core::version::SEMVER);
    env.new_string(text)
        .map(|s| s.into_raw())
        .unwrap_or(std::ptr::null_mut())
}
