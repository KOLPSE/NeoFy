package app.neofy.android

import android.Manifest
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.TrafficStats
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.Settings
import com.google.zxing.integration.android.IntentIntegrator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.lang.ref.WeakReference
import java.util.concurrent.Executors
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var escaneo: MethodChannel.Result? = null

    companion object {
        private const val PEDIR_ESCANEO = 71
        private val ordenes = Executors.newSingleThreadExecutor()
        private var oyente: ((String) -> Unit)? = null
        private var actual: WeakReference<MainActivity>? = null

        /**
         * Sin Premium la cola la lleva Dart: si se cierra la pantalla con musica, la
         * interfaz sigue viva sin dibujarse y la proxima actividad la recupera.
         */
        private var retenido: FlutterEngine? = null

        fun soltarMotor() {
            if (actual?.get() != null) return
            oyente?.let { NativeEngine.quitar(it) }
            oyente = null
            retenido?.destroy()
            retenido = null
        }
    }

    override fun onCreate(estado: Bundle?) {
        actual = WeakReference(this)
        super.onCreate(estado)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? = retenido

    override fun shouldDestroyEngineWithHost() = flutterEngine !== retenido

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeEngine.iniciar()
        NativeEngine.vigilarRed(this)
        val mensajero = flutterEngine.dartExecutor.binaryMessenger

        val app = applicationContext
        val principal = Handler(Looper.getMainLooper())
        // Una interfaz recuperada ya esta escuchando: no volvera a suscribirse.
        if (flutterEngine !== retenido) EventChannel(mensajero, "neofy/eventos").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink) {
                val f: (String) -> Unit = { json ->
                    principal.post {
                        // Reproduccion pedida desde otro dispositivo Connect: tambien
                        // necesita la salida de audio, que solo abre el servicio.
                        if (NativeEngine.reproduciendo && !AudioService.enMarcha) {
                            // En segundo plano Android puede negarlo: mejor en pausa
                            // que avanzando en silencio.
                            runCatching {
                                actual?.get()?.arrancarServicio()
                                    ?: app.startForegroundService(Intent(app, AudioService::class.java))
                            }.onFailure { thread { NativeEngine.orden("pausa", "") } }
                        }
                        sink.success(json)
                    }
                }
                oyente = f
                NativeEngine.suscribir(f)
                // Una interfaz nueva recupera el estado sin preguntar al motor.
                NativeEngine.instantanea().forEach(f)
            }
            override fun onCancel(args: Any?) {
                oyente?.let { NativeEngine.quitar(it) }
                oyente = null
            }
        })

        MethodChannel(mensajero, "neofy/engine").setMethodCallHandler { llamada, r ->
            fun arg(k: String) = llamada.argument<String>(k)
            when (llamada.method) {
                "instalacionActualizada" -> r.success(runCatching {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    info.firstInstallTime > 0 && info.lastUpdateTime > info.firstInstallTime
                }.getOrDefault(false))
                "ultimoCierre" -> thread {
                    // Android conserva el motivo del cierre incluso si fue
                    // nativo. No leemos trazas, cuentas ni datos de la sesión.
                    val motivo = if (Build.VERSION.SDK_INT >= 30) runCatching {
                        val salida = getSystemService(ActivityManager::class.java)
                            .getHistoricalProcessExitReasons(packageName, 0, 1).firstOrNull()
                        // Cada cierre se avisa una vez: la actividad puede volver
                        // a crearse con el mismo proceso todavía vivo.
                        val avisos = getSharedPreferences("cierres", MODE_PRIVATE)
                        if (salida == null || salida.timestamp <= avisos.getLong("ultimo", 0L)) {
                            return@runCatching null
                        }
                        avisos.edit().putLong("ultimo", salida.timestamp).apply()
                        when (salida.reason) {
                            ApplicationExitInfo.REASON_CRASH -> "Android"
                            ApplicationExitInfo.REASON_CRASH_NATIVE -> "Native"
                            ApplicationExitInfo.REASON_ANR -> "ANR"
                            // Que Android cierre una app en segundo plano para
                            // recuperar memoria es normal, no un fallo.
                            ApplicationExitInfo.REASON_LOW_MEMORY ->
                                if (salida.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND) "RAM" else null
                            ApplicationExitInfo.REASON_SIGNALED -> if (salida.status in setOf(6, 11)) "SIG ${salida.status}" else null
                            else -> null
                        }
                    }.getOrNull() else null
                    r.successEnUi(motivo)
                }
                "version" -> r.success(NativeEngine.nativeVersion())
                "versionApp" -> r.success(
                    packageManager.getPackageInfo(packageName, 0).versionName
                )
                "dirDatos" -> r.success(filesDir.absolutePath)
                "dirCache" -> r.success(cacheDir.absolutePath)
                "nombreDispositivo" -> r.success("NeoFy (${Build.MODEL})")
                "hayCredenciales" -> r.success(NativeEngine.nativeHasCredentials(filesDir.absolutePath))
                "conectar" -> {
                    NativeEngine.conectar(filesDir.absolutePath, arg("token"), arg("nombre") ?: "NeoFy")
                    r.success(null)
                }
                "desconectar" -> {
                    startService(Intent(this, AudioService::class.java).setAction(AudioService.ACCION_PARAR))
                    NativeEngine.desconectar()
                    r.success(null)
                }
                "comando" -> {
                    val cmd = arg("cmd") ?: ""
                    if (cmd.startsWith("cargar") || cmd in setOf("play", "alternar", "siguiente", "anterior", "saltar")) {
                        arrancarServicio()
                    }
                    val contexto = arg("contexto")
                    // En orden y fuera del hilo de la interfaz.
                    ordenes.execute {
                        contexto?.let { NativeEngine.recordarContexto(it) }
                        r.successEnUi(NativeEngine.nativeCommand(cmd, arg("arg") ?: ""))
                    }
                }
                "publicar" -> { NativeEngine.publicar(arg("json") ?: "{}"); r.success(null) }
                "externo" -> {
                    NativeEngine.externo = llamada.argument<Boolean>("v") == true
                    if (!NativeEngine.externo) ReproductorYouTube.liberar()
                    r.success(null)
                }
                "yt.cargar" -> {
                    if (!AudioService.enMarcha) runCatching { arrancarServicio() }
                    ReproductorYouTube.cargar(
                        app, arg("id") ?: "", arg("url") ?: "", arg("agente") ?: "",
                        llamada.argument<Number>("ms")?.toLong() ?: 0L,
                        llamada.argument<Boolean>("sonar") != false,
                        llamada.argument<Number>("vel")?.toFloat() ?: 1f,
                    )
                    r.success(null)
                }
                "yt.siguiente" -> { ReproductorYouTube.siguiente(arg("id"), arg("url"), arg("agente")); r.success(null) }
                "yt.seguir" -> {
                    if (!AudioService.enMarcha) runCatching { arrancarServicio() }
                    r.success(ReproductorYouTube.seguir())
                }
                "yt.pausar" -> { ReproductorYouTube.pausar(); r.success(null) }
                "yt.parar" -> { ReproductorYouTube.parar(); r.success(null) }
                "yt.posicion" -> {
                    ReproductorYouTube.posicion(llamada.argument<Number>("ms")?.toLong() ?: 0L)
                    r.success(null)
                }
                "yt.volumen" -> {
                    ReproductorYouTube.volumen(llamada.argument<Number>("v")?.toFloat() ?: 1f)
                    r.success(null)
                }
                "yt.velocidad" -> {
                    ReproductorYouTube.velocidad(llamada.argument<Number>("v")?.toFloat() ?: 1f)
                    r.success(null)
                }
                "cifrar", "descifrar" -> thread {
                    // Una clave perdida (copia de otro movil) equivale a no tener sesion.
                    val texto = arg("texto") ?: ""
                    r.successEnUi(runCatching {
                        if (llamada.method == "cifrar") Boveda.cifrar(texto) else Boveda.descifrar(texto)
                    }.getOrNull())
                }
                "escanear" -> {
                    escaneo?.success(null)
                    escaneo = r
                    val leer = IntentIntegrator(this).setDesiredBarcodeFormats(IntentIntegrator.QR_CODE)
                        .setBeepEnabled(false).setOrientationLocked(false).setPrompt(arg("texto") ?: "")
                        .createScanIntent()
                    @Suppress("DEPRECATION")
                    startActivityForResult(leer, PEDIR_ESCANEO)
                }
                "modelo" -> r.success(Build.MODEL)
                "token" -> thread { r.successEnUi(NativeEngine.nativeToken()) }
                "tokenCliente" -> thread { r.successEnUi(NativeEngine.nativeClientToken()) }
                "cuenta" -> thread { r.successEnUi(NativeEngine.nativeAccount()) }
                "creditos" -> thread { r.successEnUi(NativeEngine.nativeCredits(arg("id") ?: "")) }
                "memoria" -> thread { r.successEnUi(Debug.getPss().toInt()) }
                "liberarMemoria" -> {
                    // Recoge la memoria de Dart y las texturas sin usar.
                    flutterEngine.dartExecutor.notifyLowMemoryWarning()
                    thread {
                        // Evita forzar una pausa global de Java al dibujar Inicio.
                        NativeEngine.nativeTrim()
                        r.successEnUi(null)
                    }
                }
                "consumo" -> thread {
                    val bateria = getSystemService(BatteryManager::class.java)
                    val m = Debug.MemoryInfo().also { Debug.getMemoryInfo(it) }
                    fun kb(k: String) = m.getMemoryStat("summary.$k")?.toLongOrNull() ?: 0L
                    r.successEnUi(
                        mapOf(
                            "pssKb" to m.totalPss.toLong(),
                            "graficosKb" to kb("graphics"),
                            "nativaKb" to kb("native-heap"),
                            "codigoKb" to kb("code"),
                            "redBytes" to TrafficStats.getUidRxBytes(Process.myUid()) +
                                TrafficStats.getUidTxBytes(Process.myUid()),
                            "nucleos" to Runtime.getRuntime().availableProcessors(),
                            "cpuMs" to Process.getElapsedCpuTime(),
                            "cargaUah" to bateria.getLongProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER),
                            "enchufado" to bateria.isCharging,
                        )
                    )
                }
                "temporizador" -> {
                    // Minutos; -1 = al acabar la cancion; 0 = quitarlo.
                    val minutos = llamada.argument<Int>("minutos") ?: 0
                    startService(
                        Intent(this, AudioService::class.java)
                            .setAction(AudioService.ACCION_TEMPORIZADOR).putExtra("minutos", minutos)
                    )
                    r.success(null)
                }
                "compartir" -> {
                    val envio = Intent(Intent.ACTION_SEND).setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT, arg("texto"))
                    startActivity(Intent.createChooser(envio, null))
                    r.success(null)
                }
                "tono" -> {
                    val on = llamada.argument<Boolean>("activo") == true
                    if (on) arrancarServicio()
                    NativeEngine.nativeTone(on)
                    r.success(null)
                }
                "abrirUrl" -> {
                    // Navegador del sistema, solo para el consentimiento de la cuenta.
                    val uri = Uri.parse(arg("url"))
                    if (uri.scheme != "https") r.error("url", "solo https", null)
                    else {
                        startActivity(Intent(Intent.ACTION_VIEW, uri))
                        r.success(null)
                    }
                }
                "puedeInstalar" -> r.success(packageManager.canRequestPackageInstalls())
                "permitirInstalar" -> {
                    startActivity(
                        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                    )
                    r.success(null)
                }
                "instalarApk" -> thread {
                    try {
                        Instalador.instalar(this, File(arg("ruta") ?: ""))
                        r.successEnUi(null)
                    } catch (e: Exception) {
                        runOnUiThread { r.error("instalar", e.message, null) }
                    }
                }
                else -> r.notImplemented()
            }
        }
    }

    private fun MethodChannel.Result.successEnUi(v: Any?) = runOnUiThread { success(v) }

    private fun arrancarServicio() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        startForegroundService(Intent(this, AudioService::class.java))
    }

    @Deprecated("FlutterActivity no usa la API nueva")
    override fun onActivityResult(peticion: Int, resultado: Int, datos: Intent?) {
        if (peticion != PEDIR_ESCANEO) {
            @Suppress("DEPRECATION")
            return super.onActivityResult(peticion, resultado, datos)
        }
        escaneo?.success(IntentIntegrator.parseActivityResult(resultado, datos)?.contents)
        escaneo = null
    }

    override fun onStart() {
        super.onStart()
        NativeEngine.visible = true
        NativeEngine.despertar()
    }

    /**
     * En segundo plano Android ya no deja abrir la salida de audio. Se deja lista al
     * salir para que la musica pueda llegar desde otro dispositivo con la pantalla
     * apagada; si no llega nada en diez minutos el servicio se cierra solo.
     */
    override fun onStop() {
        super.onStop()
        NativeEngine.visible = false
        if (NativeEngine.hay("conectado") && !NativeEngine.externo && !AudioService.enMarcha && !isChangingConfigurations) {
            runCatching { startForegroundService(Intent(this, AudioService::class.java)) }
        }
        thread { NativeEngine.nativeTrim() }
    }

    override fun onDestroy() {
        // Con otra actividad ya abierta, la interfaz es suya.
        val mia = actual?.get() === this
        retenido = when {
            !mia -> retenido
            NativeEngine.externo && AudioService.enMarcha -> flutterEngine
            else -> null
        }
        if (mia && retenido == null) {
            oyente?.let { NativeEngine.quitar(it) }
            oyente = null
        }
        super.onDestroy()
        if (mia) actual = null
    }
}
