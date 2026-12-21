package app.neofy.android

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var oyente: ((String) -> Unit)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeEngine.iniciar()
        val mensajero = flutterEngine.dartExecutor.binaryMessenger

        EventChannel(mensajero, "neofy/eventos").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink) {
                val f: (String) -> Unit = { json -> runOnUiThread { sink.success(json) } }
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
                "version" -> r.success(NativeEngine.nativeVersion())
                "versionApp" -> r.success(
                    packageManager.getPackageInfo(packageName, 0).versionName
                )
                "dirDatos" -> r.success(filesDir.absolutePath)
                "dirCache" -> r.success(cacheDir.absolutePath)
                "nombreDispositivo" -> r.success("NeoFy (${Build.MODEL})")
                "hayCredenciales" -> r.success(NativeEngine.nativeHasCredentials(filesDir.absolutePath))
                "conectar" -> {
                    NativeEngine.nativeConnect(filesDir.absolutePath, arg("token"), arg("nombre") ?: "NeoFy")
                    r.success(null)
                }
                "desconectar" -> {
                    startService(Intent(this, AudioService::class.java).setAction(AudioService.ACCION_PARAR))
                    NativeEngine.nativeDisconnect()
                    r.success(null)
                }
                "comando" -> {
                    val cmd = arg("cmd") ?: ""
                    if (cmd in setOf("cargar", "cargarPistas", "play", "alternar")) arrancarServicio()
                    thread { r.successEnUi(NativeEngine.nativeCommand(cmd, arg("arg") ?: "")) }
                }
                "token" -> thread { r.successEnUi(NativeEngine.nativeToken(arg("scopes") ?: "")) }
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

    override fun onDestroy() {
        oyente?.let { NativeEngine.quitar(it) }
        super.onDestroy()
    }
}
