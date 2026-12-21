package app.neofy.android

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "neofy/engine")
            .setMethodCallHandler { llamada, resultado ->
                when (llamada.method) {
                    "version" -> resultado.success(NativeEngine.nativeVersion())
                    "estado" -> resultado.success(AudioService.Estado.reproduciendo)
                    "iniciar" -> {
                        pedirNotificaciones()
                        startForegroundService(Intent(this, AudioService::class.java))
                        resultado.success(null)
                    }
                    "parar" -> {
                        startService(
                            Intent(this, AudioService::class.java).setAction(AudioService.ACTION_STOP)
                        )
                        resultado.success(null)
                    }
                    else -> resultado.notImplemented()
                }
            }
    }

    private fun pedirNotificaciones() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
    }
}
