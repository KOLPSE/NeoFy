package app.neofy.android

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import java.io.File

/** Instala un APK descargado con PackageInstaller (API del sistema, sin librerias). */
object Instalador {
    private const val ACCION = "app.neofy.android.INSTALACION"

    fun instalar(c: Context, apk: File) {
        val pi = c.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        if (Build.VERSION.SDK_INT >= 31) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = pi.createSession(params)
        pi.openSession(id).use { s ->
            apk.inputStream().use { entrada ->
                s.openWrite("neofy.apk", 0, apk.length()).use { salida ->
                    entrada.copyTo(salida)
                    s.fsync(salida)
                }
            }
            val intent = Intent(c, Resultado::class.java).setAction(ACCION)
            val pend = PendingIntent.getBroadcast(
                c, id, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            )
            s.commit(pend.intentSender)
        }
    }

    class Resultado : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            if (i.getIntExtra(PackageInstaller.EXTRA_STATUS, -1) ==
                PackageInstaller.STATUS_PENDING_USER_ACTION
            ) {
                @Suppress("DEPRECATION")
                val confirmar = i.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                confirmar?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                if (confirmar != null) c.startActivity(confirmar)
            }
        }
    }
}
