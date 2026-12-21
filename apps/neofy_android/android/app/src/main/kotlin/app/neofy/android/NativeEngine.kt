package app.neofy.android

import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList

/**
 * Puente JNI hacia libneofy_engine.so (Rust + librespot). Solo control y PCM.
 * Los eventos del motor llegan a `onEvent` como JSON y se reparten a los
 * oyentes; el ultimo de cada tipo se guarda para que una interfaz recien creada
 * recupere el estado sin sondear.
 */
object NativeEngine {
    init { System.loadLibrary("neofy_engine") }

    private val oyentes = CopyOnWriteArrayList<(String) -> Unit>()
    private val ultimos = ConcurrentHashMap<String, String>()

    @Volatile var reproduciendo = false
        private set

    fun suscribir(f: (String) -> Unit) { oyentes.add(f) }
    fun quitar(f: (String) -> Unit) { oyentes.remove(f) }
    fun instantanea(): List<String> = ultimos.values.toList()

    /** Lo llama el motor Rust desde sus hilos. */
    @Suppress("unused")
    fun onEvent(json: String) {
        val tipo = Regex("\"t\":\"([a-z]+)\"").find(json)?.groupValues?.get(1)
        if (tipo != null) {
            if (tipo == "desconectado") ultimos.clear()
            if (tipo in setOf("conectado", "pista", "estado", "volumen", "aleatorio", "repetir")) ultimos[tipo] = json
            if (tipo == "estado") reproduciendo = json.contains("\"s\":\"playing\"")
        }
        oyentes.forEach { runCatching { it(json) } }
    }

    fun iniciar(): Boolean = nativeInit()

    external fun nativeInit(): Boolean
    external fun nativeHasCredentials(dir: String): Boolean
    external fun nativeConnect(dir: String, token: String?, nombre: String)
    external fun nativeDisconnect()
    external fun nativeCommand(cmd: String, arg: String): String
    external fun nativeToken(): String
    external fun nativeTone(activo: Boolean)
    external fun nativeStart(): Boolean
    external fun nativeRead(buf: ShortArray, len: Int): Int
    external fun nativeSonando(): Boolean
    external fun nativeStop()
    external fun nativeRelease(): Boolean
    external fun nativeVersion(): String
}
