package app.neofy.android

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.os.SystemClock
import org.json.JSONObject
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

    /** Hay sesion o se esta recuperando: una interfaz nueva no debe reconectar. */
    @Volatile var viva = false
        private set
    @Volatile private var instanteEstado = 0L
    private var vigilaRed = false

    /** Estado actual en el orden en que se aplica, con la posicion al dia. */
    fun instantanea(): List<String> = ORDEN.mapNotNull { tipo ->
        val json = ultimos[tipo] ?: return@mapNotNull null
        if (tipo != "estado" || !reproduciendo) return@mapNotNull json
        val e = JSONObject(json)
        val pasado = (SystemClock.elapsedRealtime() - instanteEstado) * e.optDouble("vel", 1.0)
        e.put("pos", e.optLong("pos") + pasado.toLong()).toString()
    }

    /** Hay una interfaz en pantalla. */
    @Volatile var visible = false
    private var cuenta: Pair<String, String>? = null // carpeta y nombre del dispositivo
    private var dormida = false

    fun conectar(dir: String, token: String?, nombre: String) {
        cuenta = dir to nombre
        if (viva && token == null) return
        viva = true
        dormida = false
        nativeConnect(dir, token, nombre)
    }

    fun desconectar() {
        viva = false
        dormida = false
        reproduciendo = false
        ultimos.clear()
        nativeDisconnect()
    }

    /**
     * Mucho rato en pausa y sin nadie delante: se cierra la sesion para no gastar
     * bateria ni aparecer como un dispositivo que no puede sonar. La interfaz lo
     * ve como un corte de red y `despertar` la recupera donde estaba.
     */
    fun dormirSiSobra() {
        if (visible || !viva) return
        nativeDisconnect()
        dormida = true
        publicar("{\"t\":\"reconectando\"}")
    }

    fun despertar() {
        val (dir, nombre) = cuenta ?: return
        if (!dormida) return
        dormida = false
        nativeConnect(dir, null, nombre)
    }

    /** Que lista suena: sobrevive a la interfaz y, en el motor, al cierre de la app. */
    fun recordarContexto(json: String) {
        ultimos["contexto"] = json
        nativeCommand("contexto", json)
    }

    /**
     * La musica sale de ReproductorYouTube (cuenta sin Premium) y la cola la lleva
     * Dart: las ordenes van alli y el motor de Spotify no manda en el estado.
     */
    @Volatile var externo = false

    /** Orden de la notificacion, los auriculares o el foco, para quien este sonando. */
    fun orden(cmd: String, arg: String) {
        if (externo) publicar(JSONObject().put("t", "orden").put("cmd", cmd).put("arg", arg).toString())
        else nativeCommand(cmd, arg)
    }

    fun hay(tipo: String) = ultimos.containsKey(tipo)

    /** Evento del lado Kotlin, por el mismo camino que los del motor. */
    fun publicar(json: String) = repartir(json)

    /** Al volver la red se reintenta en el momento, sin sondear mientras no la hay. */
    fun vigilarRed(c: Context) {
        if (vigilaRed) return
        vigilaRed = true
        val cm = c.applicationContext.getSystemService(ConnectivityManager::class.java)
        cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            private var actual: Network? = null
            override fun onAvailable(n: Network) {
                // De wifi a datos (o al reves) los sockets abiertos ya no sirven.
                val cambio = actual != null && actual != n
                actual = n
                nativeRetry(cambio)
            }
        })
    }

    private fun tipoDe(json: String) = Regex("\"t\":\"([a-z]+)\"").find(json)?.groupValues?.get(1)

    /**
     * Lo llama el motor Rust desde sus hilos. Con Premium puede estar sonando un
     * episodio de YouTube: lo que Spotify diga de su propia cola no cuenta.
     */
    @Suppress("unused")
    fun onEvent(json: String) {
        if (externo && tipoDe(json) in DE_LA_COLA) return
        repartir(json)
    }

    private fun repartir(json: String) {
        val tipo = tipoDe(json)
        if (tipo != null) {
            when (tipo) {
                "desconectado" -> { ultimos.clear(); viva = false; reproduciendo = false }
                "conectado" -> ultimos.remove("reconectando")
                "reconectando" -> { ultimos.remove("conectado"); if (!externo) reproduciendo = false }
                "estado" -> {
                    reproduciendo = json.contains("\"s\":\"playing\"")
                    if (reproduciendo) ultimos.remove("aqui")
                    instanteEstado = SystemClock.elapsedRealtime()
                }
                "posicion" -> ultimos["estado"]?.let {
                    ultimos["estado"] = JSONObject(it).put("pos", JSONObject(json).optLong("pos")).toString()
                    instanteEstado = SystemClock.elapsedRealtime()
                }
            }
            if (tipo in ORDEN) ultimos[tipo] = json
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
    external fun nativeClientToken(): String
    external fun nativeAccount(): String
    external fun nativeCredits(id: String): String
    external fun nativeRetry(cambio: Boolean)
    external fun nativeTone(activo: Boolean)
    external fun nativeStart(): Boolean
    external fun nativeRead(buf: ShortArray, len: Int): Int
    external fun nativeSonando(): Boolean
    external fun nativeStop()
    external fun nativeRelease(): Boolean
    external fun nativeVersion(): String
    /** Devuelve al sistema la memoria nativa ya liberada. */
    external fun nativeTrim()

    private val DE_LA_COLA = setOf("pista", "estado", "posicion", "aleatorio", "repetir")
    private val ORDEN =
        listOf("conectado", "reconectando", "contexto", "pista", "aleatorio", "repetir", "volumen", "estado",
            "aqui", "cuenta", "temporizador")
}
