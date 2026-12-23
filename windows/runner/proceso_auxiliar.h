#ifndef RUNNER_PROCESO_AUXILIAR_H_
#define RUNNER_PROCESO_AUXILIAR_H_

// El Administrador de tareas agrupa los procesos hijos que comparten
// ejecutable con la app; los de otro .exe salen sueltos. Por eso el
// reproductor y los demás auxiliares son DLL que ejecuta otra instancia de
// neofy.exe, elegida con la variable NEOFY_PROCESO.
//
// Devuelve true si esta instancia era un auxiliar (y ya ha terminado). En ese
// caso `codigo` lleva el código de salida.
bool EjecutarProcesoAuxiliar(int* codigo);

#endif
