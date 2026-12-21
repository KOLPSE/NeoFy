use crate::shared_buffer;
use librespot_playback::audio_backend::{Sink, SinkError, SinkResult};
use librespot_playback::convert::Converter;
use librespot_playback::decoder::AudioPacket;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;

/// Cortes de audio acumulados (el plan pide contabilizar interrupciones).
pub static INTERRUPCIONES: AtomicU64 = AtomicU64::new(0);

/// Salida de librespot hacia el bufer que lee AudioTrack.
#[derive(Default)]
pub struct AndroidSink;

impl Sink for AndroidSink {
    fn start(&mut self) -> SinkResult<()> {
        shared_buffer().set_sonando(true);
        Ok(())
    }

    fn stop(&mut self) -> SinkResult<()> {
        shared_buffer().set_sonando(false);
        Ok(())
    }

    fn write(&mut self, packet: AudioPacket, converter: &mut Converter) -> SinkResult<()> {
        let samples = match packet {
            AudioPacket::Samples(s) => converter.f64_to_s16(&s),
            AudioPacket::Raw(_) => {
                return Err(SinkError::InvalidParams("paquete sin decodificar".into()))
            }
        };
        if !shared_buffer().push(&samples, Duration::from_secs(2)) {
            INTERRUPCIONES.fetch_add(1, Ordering::Relaxed);
            return Err(SinkError::OnWrite("el bufer de audio no se vacia".into()));
        }
        Ok(())
    }
}
