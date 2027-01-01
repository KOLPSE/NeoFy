//! Lo que sonaba, para poder seguir por el mismo sitio si se corta la sesion.
//! Se alimenta de las ordenes y de los eventos; no consulta nada.

use serde_json::{json, Value};
use std::path::Path;
use std::time::{Duration, Instant};

/// Pasado este tiempo sin red la musica no arranca sola: espera a que se pulse.
const REANUDAR_SOLO_HASTA: Duration = Duration::from_secs(5 * 60);

#[derive(Default, Clone, Debug)]
pub struct Reproduccion {
    /// Ultima orden de carga (`cargar...`, argumento) hecha desde este movil.
    pub orden: Option<(String, String)>,
    pub uri: Option<String>,
    /// Lo que se esta abriendo, para distinguirlo de lo que solo se adelanta.
    pub abriendo: Option<String>,
    pub aleatorio: bool,
    pub repetir: bool,
    pub repetir_pista: bool,
    /// Eventos `pista` y `contexto` tal cual, para pintar la interfaz al abrir.
    pub ficha: Option<Value>,
    pub contexto: Option<Value>,
    termino: bool, // la ultima cancion llego al final
    posicion_ms: u32,
    desde: Option<Instant>, // con valor mientras suena
    cortada: Option<(Instant, bool)>, // cuando se corto y si sonaba
}

impl Reproduccion {
    pub fn cargar(&mut self, cmd: &str, arg: &str) {
        self.orden = Some((cmd.to_string(), arg.to_string()));
        self.cortada = None;
        self.posicion_ms = 0;
    }

    pub fn pista(&mut self, uri: String) {
        self.uri = Some(uri);
        self.cortada = None;
        self.termino = false;
        self.posicion_ms = 0;
        self.desde = self.desde.map(|_| Instant::now());
    }

    pub fn estado(&mut self, sonando: bool, posicion_ms: u32) {
        self.posicion_ms = posicion_ms;
        self.desde = sonando.then(Instant::now);
        if sonando {
            self.cortada = None;
        }
    }

    pub fn terminada(&mut self) {
        self.termino = true;
    }

    /// Dejo de sonar aqui (se acabo la lista o la musica paso a otro
    /// dispositivo): se conserva por donde iba para poder seguir al pulsar.
    pub fn detenida(&mut self) {
        if self.uri.is_none() || self.cortada.is_some() {
            return;
        }
        self.posicion_ms = if self.termino { 0 } else { self.posicion() };
        self.termino = false;
        self.desde = None;
        self.cortada = Some((Instant::now(), false));
    }

    /// Se pulso reproducir antes de tener sesion: sonara en cuanto la haya.
    pub fn seguir_al_conectar(&mut self) {
        if let Some(c) = &mut self.cortada {
            *c = (Instant::now(), true);
        }
    }

    /// Lo minimo para seguir otro dia. No incluye nada de la cuenta.
    pub fn guardar(&self, archivo: &Path) {
        let Some(uri) = &self.uri else { return };
        let j = json!({
            "uri": uri, "pos": self.posicion(), "orden": self.orden,
            "aleatorio": self.aleatorio, "repetir": self.repetir, "repetirPista": self.repetir_pista,
            "ficha": self.ficha, "contexto": self.contexto,
        });
        let tmp = archivo.with_extension("tmp");
        if std::fs::write(&tmp, j.to_string()).is_ok() {
            let _ = std::fs::rename(&tmp, archivo);
        }
    }

    pub fn leer(archivo: &Path) -> Option<Self> {
        let j: Value = serde_json::from_str(&std::fs::read_to_string(archivo).ok()?).ok()?;
        let si = |k: &str| j[k].as_bool().unwrap_or(false);
        Some(Self {
            uri: Some(j["uri"].as_str()?.to_string()),
            orden: serde_json::from_value(j["orden"].clone()).unwrap_or(None),
            aleatorio: si("aleatorio"),
            repetir: si("repetir"),
            repetir_pista: si("repetirPista"),
            ficha: j["ficha"].is_object().then(|| j["ficha"].clone()),
            contexto: j["contexto"].is_object().then(|| j["contexto"].clone()),
            posicion_ms: j["pos"].as_u64().unwrap_or(0) as u32,
            cortada: Some((Instant::now(), false)),
            ..Self::default()
        })
    }

    pub fn mover(&mut self, posicion_ms: u32) {
        self.posicion_ms = posicion_ms;
        self.desde = self.desde.map(|_| Instant::now());
    }

    pub fn posicion(&self) -> u32 {
        let extra = self.desde.map(|d| d.elapsed().as_millis() as u32).unwrap_or(0);
        self.posicion_ms.saturating_add(extra)
    }

    /// Se perdio la sesion: congela la posicion. Repetirlo no pierde la primera.
    pub fn cortar(&mut self) {
        if self.uri.is_none() || self.cortada.is_some() {
            return;
        }
        let sonaba = self.desde.is_some();
        self.posicion_ms = self.posicion();
        self.desde = None;
        self.cortada = Some((Instant::now(), sonaba));
    }

    /// Al volver la sesion: seguir solo si sonaba y el corte fue corto.
    pub fn seguir_solo(&self) -> bool {
        matches!(self.cortada, Some((t, true)) if t.elapsed() < REANUDAR_SOLO_HASTA)
    }

    pub fn pendiente(&self) -> bool {
        self.cortada.is_some()
    }

    pub fn restaurada(&mut self) {
        self.cortada = None;
    }
}

/// Espera antes del intento `n` (desde 0): rapida al principio y cada 5 min al
/// final, para no gastar bateria sin cobertura. La vuelta de la red la corta.
pub fn espera(n: usize) -> Duration {
    const SEGUNDOS: [u64; 8] = [1, 2, 5, 10, 30, 60, 120, 300];
    Duration::from_secs(SEGUNDOS[n.min(SEGUNDOS.len() - 1)])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn un_corte_conserva_pista_y_posicion() {
        let mut r = Reproduccion::default();
        r.cargar("cargar", "spotify:playlist:1");
        r.pista("spotify:track:a".into());
        r.estado(true, 40_000);
        r.cortar();
        assert!(r.posicion() >= 40_000 && r.posicion() < 41_000);
        assert!(r.seguir_solo());
        // Un segundo corte durante la recuperacion no la da por pausada.
        r.cortar();
        assert!(r.seguir_solo());
        r.restaurada();
        assert!(!r.pendiente());
    }

    #[test]
    fn en_pausa_o_sin_pista_no_arranca_sola() {
        let mut r = Reproduccion::default();
        r.cortar();
        assert!(!r.pendiente());
        r.pista("spotify:track:a".into());
        r.estado(false, 9_000);
        r.cortar();
        assert!(r.pendiente() && !r.seguir_solo());
        assert_eq!(r.posicion(), 9_000);
        // Elegir otra cosa descarta lo pendiente.
        r.cargar("cargar", "spotify:album:2");
        assert!(!r.pendiente());
    }

    #[test]
    fn al_pasar_a_otro_dispositivo_se_puede_seguir_aqui() {
        let mut r = Reproduccion::default();
        r.pista("spotify:track:a".into());
        r.estado(true, 30_000);
        r.detenida();
        assert!(r.pendiente() && !r.seguir_solo() && r.posicion() >= 30_000);
        r.seguir_al_conectar();
        assert!(r.seguir_solo());
        // Si vuelve a sonar por otra via, no queda nada pendiente.
        r.estado(true, 31_000);
        assert!(!r.pendiente());
        r.terminada();
        r.detenida();
        assert_eq!(r.posicion(), 0);
    }

    #[test]
    fn lo_ultimo_se_recupera_en_pausa() {
        let f = std::env::temp_dir().join(format!("neofy-ultima-{}.json", std::process::id()));
        let mut r = Reproduccion::default();
        r.cargar("cargar", "spotify:playlist:1");
        r.pista("spotify:track:a".into());
        r.estado(true, 50_000);
        r.aleatorio = true;
        r.ficha = Some(json!({"t":"pista","nombre":"A"}));
        r.guardar(&f);
        let l = Reproduccion::leer(&f).unwrap();
        assert_eq!(l.uri, r.uri);
        assert_eq!(l.orden, r.orden);
        assert_eq!(l.ficha, r.ficha);
        assert!(l.aleatorio && l.pendiente() && !l.seguir_solo());
        assert!(l.posicion() >= 50_000);
        std::fs::write(&f, "{roto").unwrap();
        assert!(Reproduccion::leer(&f).is_none());
        let _ = std::fs::remove_file(&f);
    }

    #[test]
    fn la_espera_crece_y_tiene_tope() {
        assert!((0..20).all(|n| espera(n) <= espera(n + 1)));
        assert_eq!(espera(99), Duration::from_secs(300));
    }
}
