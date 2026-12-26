// librespot como DLL para Windows. `neofy.exe` se lanza a sí mismo y llama a
// `neofy_proceso_main`: así el Administrador de tareas lo agrupa con NeoFy.
// tool\build_librespot.ps1 copia este fichero a `examples/` de librespot.
include!("../src/main.rs");

#[unsafe(no_mangle)]
pub extern "C" fn neofy_proceso_main() {
    main();
}
