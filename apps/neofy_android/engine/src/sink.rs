use crate::{shared_buffer, PcmBuffer};
use librespot_playback::audio_backend::{Sink, SinkError, SinkResult};
use librespot_playback::convert::Converter;
use librespot_playback::decoder::AudioPacket;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;

/// Cortes de audio acumulados (el plan pide contabilizar interrupciones).
pub static INTERRUPCIONES: AtomicU64 = AtomicU64::new(0);

/// Salida de librespot hacia el bufer que lee AudioTrack. Se enchufa en A2 con
/// `Player::new(.., || Box::new(AndroidSink::default()))`.
#[derive(Default)]
pub struct AndroidSink;

impl AndroidSink {
    fn buf() -> &'static PcmBuffer {
        shared_buffer()
    }
}

impl Sink for AndroidSink {
    fn stop(&mut self) -> SinkResult<()> {
        Self::buf().clear();
        Ok(())
    }

    fn write(&mut self, packet: AudioPacket, converter: &mut Converter) -> SinkResult<()> {
        let samples = match packet {
            AudioPacket::Samples(s) => converter.f64_to_s16(&s),
            AudioPacket::Raw(_) => {
                return Err(SinkError::InvalidParams("paquete sin decodificar".into()))
            }
        };
        if !Self::buf().push(&samples, Duration::from_secs(2)) {
            INTERRUPCIONES.fetch_add(1, Ordering::Relaxed);
            return Err(SinkError::OnWrite("el bufer de audio no se vacia".into()));
        }
        Ok(())
    }
}
