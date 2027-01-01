import 'dart:ffi';
import 'dart:io' show Platform, pid;
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:window_manager/window_manager.dart';

/// Posición y tamaño de la ventana en píxeles de la pantalla: cada proceso
/// puede arrancar en un monitor con otra escala.
Future<List<double>> leerVentana() async {
  final r = await windowManager.getBounds();
  final escala = windowManager.getDevicePixelRatio();
  return [
    for (final v in [r.left, r.top, r.width, r.height]) v * escala,
  ];
}

Future<void> colocarVentana(List<double> v) async {
  Future<double> poner() async {
    final escala = windowManager.getDevicePixelRatio();
    await windowManager.setBounds(
      Rect.fromLTWH(v[0] / escala, v[1] / escala, v[2] / escala, v[3] / escala),
    );
    return escala;
  }

  final antes = await poner();
  // Al caer en un monitor con otra escala, Windows cambia el tamaño.
  await Future<void>.delayed(const Duration(milliseconds: 40));
  if (windowManager.getDevicePixelRatio() != antes) await poner();
}

// Atributos de ventana de dwmapi.h.
const _sinAnimaciones = 3;
const _oculta = 13;

/// Con la ventana velada, Windows la da por abierta y NeoFy pinta en ella, pero
/// no se ve: así aparece ya terminada.
void velarVentana(bool velada) => _ponerAtributo(_oculta, velada);

/// Quita a esta ventana el efecto con el que Windows abre y cierra las demás.
void quitarAnimacionesDeVentana(bool quitar) =>
    _ponerAtributo(_sinAnimaciones, quitar);

void _ponerAtributo(int atributo, bool valor) {
  if (!Platform.isWindows) return;
  final ventana = _buscarVentana();
  if (ventana == 0) return;
  final dato = calloc<Int32>()..value = valor ? 1 : 0;
  try {
    DynamicLibrary.open('dwmapi.dll')
        .lookupFunction<
          Int32 Function(IntPtr, Uint32, Pointer<Int32>, Uint32),
          int Function(int, int, Pointer<Int32>, int)
        >('DwmSetWindowAttribute')
        .call(ventana, atributo, dato, sizeOf<Int32>());
  } finally {
    calloc.free(dato);
  }
}

/// La ventana de este proceso. La clase es la de `win32_window.cpp`.
int _buscarVentana() {
  final user32 = DynamicLibrary.open('user32.dll');
  final buscar = user32
      .lookupFunction<
        IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>),
        int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)
      >('FindWindowExW');
  final duenoDe = user32
      .lookupFunction<
        Uint32 Function(IntPtr, Pointer<Uint32>),
        int Function(int, Pointer<Uint32>)
      >('GetWindowThreadProcessId');
  final clase = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
  final dueno = calloc<Uint32>();
  try {
    var ventana = 0;
    while (true) {
      ventana = buscar(0, ventana, clase, nullptr);
      if (ventana == 0) return 0;
      duenoDe(ventana, dueno);
      if (dueno.value == pid) return ventana;
    }
  } finally {
    calloc
      ..free(clase)
      ..free(dueno);
  }
}

/// Permite que la ventana de otro proceso se ponga delante de esta.
void dejarPasoAOtraVentana() {
  if (!Platform.isWindows) return;
  const cualquiera = 0xFFFFFFFF;
  DynamicLibrary.open('user32.dll')
      .lookupFunction<Int32 Function(Uint32), int Function(int)>(
        'AllowSetForegroundWindow',
      )
      .call(cualquiera);
}
