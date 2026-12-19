import 'dart:ffi';
import 'dart:io';

typedef _OpenProcessC = IntPtr Function(Uint32, Int32, Uint32);
typedef _OpenProcessDart = int Function(int, int, int);
typedef _SetPriorityClassC = Int32 Function(IntPtr, Uint32);
typedef _SetPriorityClassDart = int Function(int, int);
typedef _CloseHandleC = Int32 Function(IntPtr);
typedef _CloseHandleDart = int Function(int);

const int _procesoSetInformation = 0x0200;
const int _prioridadSobreNormal = 0x00008000;

/// Sube el proceso de audio a «por encima de lo normal» en Windows. No es
/// tiempo real (no puede congelar el equipo) pero gana a las tareas de fondo
/// cuando la CPU va justa. En Linux no hace nada: PulseAudio/PipeWire ya
/// gestionan la prioridad del audio.
bool subirPrioridadDeAudio(int pid) {
  if (!Platform.isWindows) return false;
  try {
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final abrir = kernel32.lookupFunction<_OpenProcessC, _OpenProcessDart>(
      'OpenProcess',
    );
    final fijar = kernel32
        .lookupFunction<_SetPriorityClassC, _SetPriorityClassDart>(
          'SetPriorityClass',
        );
    final cerrar = kernel32.lookupFunction<_CloseHandleC, _CloseHandleDart>(
      'CloseHandle',
    );
    final handle = abrir(_procesoSetInformation, 0, pid);
    if (handle == 0) return false;
    try {
      return fijar(handle, _prioridadSobreNormal) != 0;
    } finally {
      cerrar(handle);
    }
  } catch (_) {
    return false;
  }
}
