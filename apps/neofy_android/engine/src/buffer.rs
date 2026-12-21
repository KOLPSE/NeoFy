use std::collections::VecDeque;
use std::sync::{Condvar, Mutex};
use std::time::Duration;

/// Cola de muestras S16 acotada. `push` bloquea cuando esta llena
/// (contrapresion para el decodificador) y `pop` nunca bloquea al hilo de audio.
pub struct PcmBuffer {
    cap: usize,
    q: Mutex<VecDeque<i16>>,
    libre: Condvar,
}

impl PcmBuffer {
    pub fn new(cap: usize) -> Self {
        Self { cap, q: Mutex::new(VecDeque::with_capacity(cap)), libre: Condvar::new() }
    }

    pub fn clear(&self) {
        self.q.lock().unwrap().clear();
        self.libre.notify_all();
    }

    /// Devuelve false si vencio `espera` sin hueco (el sink lo cuenta como corte).
    pub fn push(&self, data: &[i16], espera: Duration) -> bool {
        let mut q = self.q.lock().unwrap();
        for &s in data {
            while q.len() >= self.cap {
                let (g, t) = self.libre.wait_timeout(q, espera).unwrap();
                q = g;
                if t.timed_out() && q.len() >= self.cap {
                    return false;
                }
            }
            q.push_back(s);
        }
        true
    }

    /// Copia hasta `out.len()` muestras y devuelve cuantas hubo.
    pub fn pop(&self, out: &mut [i16]) -> usize {
        let mut q = self.q.lock().unwrap();
        let n = out.len().min(q.len());
        for o in out.iter_mut().take(n) {
            *o = q.pop_front().unwrap_or(0);
        }
        drop(q);
        self.libre.notify_all();
        n
    }

    pub fn len(&self) -> usize {
        self.q.lock().unwrap().len()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }
}
