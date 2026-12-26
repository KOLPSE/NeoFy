package app.neofy.android

import android.Manifest
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Intent
import android.content.pm.PackageManager
import android.net.TrafficStats
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Debug
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var oyente: ((String) -> Unit)? = null
    private val ordenes = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeEngine.iniciar()
        NativeEngine.vigilarRed(this)
        val mensajero = flutterEngine.dartExecutor.binaryMessenger

        EventChannel(mensajero, "neofy/eventos").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink) {
                val f: (String) -> Unit = { json ->
                    runOnUiThread {
                        // Reproduccion pedida desde otro dispositivo Connect: tambien
                        // necesita la salida de audio, que solo abre el servicio.
                        if (NativeEngine.reproduciendo && !AudioService.enMarcha) {
                            // En segundo plano Android puede negarlo: mejor en pausa
                            // que avanzando en silencio.
                            runCatching { arrancarServicio() }
                                .onFailure { thread { NativeEngine.nativeCommand("pausa", "") } }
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
        if (NativeEngine.hay("conectado") && !AudioService.enMarcha && !isChangingConfigurations) {
            runCatching { startForegroundService(Intent(this, AudioService::class.java)) }
        }
        thread { NativeEngine.nativeTrim() }
    }

    override fun onDestroy() {
        oyente?.let { NativeEngine.quitar(it) }
        ordenes.shutdown()
        super.onDestroy()
    }
}
