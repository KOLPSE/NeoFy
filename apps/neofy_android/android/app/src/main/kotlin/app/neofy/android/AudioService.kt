package app.neofy.android

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.IBinder

/**
 * Dueno unico del motor y de la salida de audio. Vive aparte de la interfaz:
 * destruir la vista Flutter no lo para ni lo duplica.
 */
class AudioService : Service() {
    @Volatile private var hilo: Thread? = null
    @Volatile private var activo = false
    private var foco: AudioFocusRequest? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> detener()
            else -> iniciar()
        }
        return START_NOT_STICKY
    }

    private fun iniciar() {
        if (activo) return // una sola instancia del motor
        crearCanal()
        startForeground(
            ID_NOTIF, notificacion(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        )
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val atributos = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()
        foco = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(atributos)
            .setOnAudioFocusChangeListener { cambio ->
                if (cambio == AudioManager.AUDIOFOCUS_LOSS) detener()
            }
            .build()
        if (audio.requestAudioFocus(foco!!) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            detener(); return
        }
        if (!NativeEngine.nativeStart()) { detener(); return }
        activo = true
        hilo = Thread({ bucle(atributos) }, "neofy-audio").also { it.start() }
        Estado.reproduciendo = true
    }

    private fun bucle(atributos: AudioAttributes) {
        val formato = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(44100)
            .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
            .build()
        val minimo = AudioTrack.getMinBufferSize(
            44100, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT
        )
        val pista = AudioTrack.Builder()
            .setAudioAttributes(atributos)
            .setAudioFormat(formato)
            .setBufferSizeInBytes(minimo * 2)
            .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_POWER_SAVING)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        val trozo = ShortArray(4096)
        try {
            pista.play()
            while (activo) {
                val n = NativeEngine.nativeRead(trozo, trozo.size)
                if (n <= 0) break
                pista.write(trozo, 0, n) // bloquea al ritmo de la salida
            }
        } finally {
            pista.stop()
            pista.release()
        }
    }

    private fun detener() {
        activo = false
        hilo?.join(500)
        hilo = null
        NativeEngine.nativeStop()
        NativeEngine.nativeRelease()
        foco?.let { (getSystemService(Context.AUDIO_SERVICE) as AudioManager).abandonAudioFocusRequest(it) }
        foco = null
        Estado.reproduciendo = false
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        if (activo) detener()
        super.onDestroy()
    }

    private fun crearCanal() {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CANAL, "Reproduccion", NotificationManager.IMPORTANCE_LOW)
        )
    }

    private fun notificacion(): Notification {
        val parar = PendingIntent.getService(
            this, 0,
            Intent(this, AudioService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE
        )
        val abrir = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Builder(this, CANAL)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("NeoFy")
            .setContentText("Reproduciendo")
            .setContentIntent(abrir)
            .addAction(Notification.Action.Builder(null, "Parar", parar).build())
            .setOngoing(true)
            .build()
    }

    object Estado { @Volatile var reproduciendo = false }

    companion object {
        const val ACTION_STOP = "app.neofy.android.STOP"
        private const val CANAL = "reproduccion"
        private const val ID_NOTIF = 1
    }
}
