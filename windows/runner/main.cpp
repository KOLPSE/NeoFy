#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "proceso_auxiliar.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Antes de tocar Flutter o COM: un auxiliar no abre ventana.
  int codigo_auxiliar = EXIT_SUCCESS;
  if (EjecutarProcesoAuxiliar(&codigo_auxiliar)) {
    return codigo_auxiliar;
  }

  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // La pantalla que se ve mientras se instala una versión no toca la música.
  const bool solo_pantalla =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--pantalla-instalacion") != command_line_arguments.end();
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, solo_pantalla);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"neofy", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  // Al salir con PostQuitMessage la ventana sigue viva. Hay que destruirla
  // aquí: en el destructor, Windows avisa al padre (WM_PARENTNOTIFY) cuando el
  // motor de Flutter ya está a medio borrar, y NeoFy se cerraba con un fallo.
  window.Destroy();

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
