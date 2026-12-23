#include "proceso_auxiliar.h"

#include <windows.h>

#include <string>

namespace {

constexpr const wchar_t* kAuxiliares[] = {
    L"neofy_reproductor",
    L"neofy_metadatos",
    L"neofy_respaldo",
};

// Lee la variable y la borra, para que no la hereden otros programas (el
// navegador del inicio de sesión, por ejemplo).
std::wstring TomarVariable(const wchar_t* nombre) {
  wchar_t valor[64];
  const DWORD largo = ::GetEnvironmentVariableW(nombre, valor, 64);
  ::SetEnvironmentVariableW(nombre, nullptr);
  return largo > 0 && largo < 64 ? std::wstring(valor, largo) : std::wstring();
}

DWORD WINAPI EsperarAlPadre(void* padre) {
  ::WaitForSingleObject(padre, INFINITE);
  ::TerminateProcess(::GetCurrentProcess(), 0);
  return 0;
}

// Sin NeoFy no debe quedar nada sonando: el auxiliar se cierra con su padre,
// aunque este se cuelgue o lo maten.
bool VigilarPadre(const std::wstring& pid) {
  HANDLE padre =
      ::OpenProcess(SYNCHRONIZE, FALSE, std::wcstoul(pid.c_str(), nullptr, 10));
  if (padre == nullptr) {
    return false;
  }
  HANDLE hilo = ::CreateThread(nullptr, 0, EsperarAlPadre, padre, 0, nullptr);
  if (hilo == nullptr) {
    ::CloseHandle(padre);
    return false;
  }
  ::CloseHandle(hilo);
  return true;
}

}  // namespace

bool EjecutarProcesoAuxiliar(int* codigo) {
  const std::wstring proceso = TomarVariable(L"NEOFY_PROCESO");
  const std::wstring padre = TomarVariable(L"NEOFY_PADRE");
  if (proceso.empty()) {
    return false;
  }

  *codigo = EXIT_FAILURE;
  bool conocido = false;
  for (const wchar_t* nombre : kAuxiliares) {
    conocido = conocido || proceso == nombre;
  }
  if (!conocido || !VigilarPadre(padre)) {
    return true;
  }

  wchar_t ruta[MAX_PATH];
  const DWORD largo = ::GetModuleFileNameW(nullptr, ruta, MAX_PATH);
  if (largo == 0 || largo == MAX_PATH) {
    return true;
  }
  std::wstring dll(ruta, largo);
  dll = dll.substr(0, dll.find_last_of(L'\\') + 1) + proceso + L".dll";

  HMODULE modulo = ::LoadLibraryExW(
      dll.c_str(), nullptr,
      LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (modulo == nullptr) {
    return true;
  }
  auto principal = reinterpret_cast<void (*)()>(
      ::GetProcAddress(modulo, "neofy_proceso_main"));
  if (principal == nullptr) {
    return true;
  }
  principal();
  *codigo = EXIT_SUCCESS;
  return true;
}
