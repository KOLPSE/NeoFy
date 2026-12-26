use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Condvar, Mutex};
use std::time::Duration;

/// Cola de muestras S16 acotada. `push` bloquea cuando esta llena
/// (contrapresion para el decodificador); `pop_wait` espera como maximo un
/// instante para que el hilo de audio no gire en vacio.
pub struct PcmBuffer {
    cap: usize,
    q: Mutex<VecDeque<i16>>,
    cambio: Condvar,
    sonando: AtomicBool,
}

impl PcmBuffer {
    pub fn new(cap: usize) -> Self {
        Self {
            cap,
            q: Mutex::new(VecDeque::with_capacity(cap)),
            cambio: Condvar::new(),
            sonando: AtomicBool::new(false),
        }
    }

    pub fn clear(&self) {
        self.q.lock().unwrap().clear();
        self.cambio.notify_all();
    }

    /// El sink marca si librespot esta reproduciendo (start/stop).
    pub fn set_sonando(&self, v: bool) {
        self.sonando.store(v, Ordering::SeqCst);
        self.cambio.notify_all();
    }

    pub fn sonando(&self) -> bool {
        self.sonando.load(Ordering::SeqCst)
    }

    /// Devuelve false si vencio `espera` sin hueco (el sink lo cuenta como corte).
    pub fn push(&self, data: &[i16], espera: Duration) -> bool {
        let mut q = self.q.lock().unwrap();
        for &s in data {
            while q.len() >= self.cap {
                let (g, t) = self.cambio.wait_timeout(q, espera).unwrap();
                q = g;
                if t.timed_out() && q.len() >= self.cap {
                    return false;
                }
            }
            q.push_back(s);
        }
        drop(q);
        self.cambio.notify_all();
        true
    }

    /// Copia hasta `out.len()` muestras. Si no hay ninguna espera hasta `espera`.
    pub fn pop_wait(&self, out: &mut [i16], espera: Duration) -> usize {
        let mut q = self.q.lock().unwrap();
        if q.is_empty() {
            let (g, _) = self.cambio.wait_timeout(q, espera).unwrap();
            q = g;
        }
        let n = out.len().min(q.len());
        for o in out.iter_mut().take(n) {
            *o = q.pop_front().unwrap_or(0);
        }
        drop(q);
        self.cambio.notify_all();
        n
    }

    pub fn len(&self) -> usize {
        self.q.lock().unwrap().len()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }
}
