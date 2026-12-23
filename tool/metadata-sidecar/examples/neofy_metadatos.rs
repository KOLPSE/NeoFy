// El mismo programa que src/main.rs, como DLL para Windows. `neofy.exe` se
// lanza a sí mismo y llama a `neofy_proceso_main`: así el Administrador de
// tareas lo agrupa con NeoFy.
include!("../src/main.rs");

#[no_mangle]
pub extern "C" fn neofy_proceso_main() {
    main();
}
