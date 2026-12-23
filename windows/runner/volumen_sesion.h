#ifndef RUNNER_VOLUMEN_SESION_H_
#define RUNNER_VOLUMEN_SESION_H_

// Pone el volumen de la sesión WASAPI del proceso indicado, 0–100. Va por pid
// porque todos los procesos de NeoFy comparten ejecutable.
// Devuelve true si encontró al menos una sesión.
bool SetVolumenProceso(unsigned long proceso, int percent);

#endif
