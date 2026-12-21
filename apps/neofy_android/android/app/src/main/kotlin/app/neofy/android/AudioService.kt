package app.neofy.android

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * Dueno unico de la salida de audio. Vive aparte de la interfaz: destruir la
 * vista Flutter no lo para ni lo duplica. Una sola AudioTrack, un solo hilo.
 */
class AudioService : Service() {
    private val lock = Object()
    @Volatile private var activo = false
    private var hilo: Thread? = null
    private var foco: AudioFocusRequest? = null
    private var sesion: MediaSession? = null
    private val principal = Handler(Looper.getMainLooper())
    private val ocioso = Runnable { detener() }

    private var titulo = "NeoFy"
    private var artista = ""
    private var album = ""
    private var duracion = 0L
    private var urlPortada: String? = null
    private var portada: Bitmap? = null
    private var posicion = 0L
    private var estado = PlaybackState.STATE_STOPPED

    private val oyente: (String) -> Unit = { json -> principal.post { alEvento(JSONObject(json)) } }

    private val ruidoso = object : BroadcastReceiver() {
        override fun onReceive(c: Context?, i: Intent?) {
            if (i?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                NativeEngine.nativeCommand("pausa", "")
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACCION_PARAR -> detener()
            ACCION_ALTERNAR -> NativeEngine.nativeCommand("alternar", "")
            ACCION_SIGUIENTE -> NativeEngine.nativeCommand("siguiente", "")
            ACCION_ANTERIOR -> NativeEngine.nativeCommand("anterior", "")
            else -> iniciar()
        }
        return START_NOT_STICKY
    }

    private fun iniciar() {
        if (activo) { programarOcio(); return } // una sola instancia
        crearCanal()
        startForeground(ID_NOTIF, notificacion(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val atributos = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()
        foco = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(atributos)
            .setOnAudioFocusChangeListener { cambio ->
                when (cambio) {
                    AudioManager.AUDIOFOCUS_LOSS,
                    AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> NativeEngine.nativeCommand("pausa", "")
                }
            }
            .build()
        audio.requestAudioFocus(foco!!)
        registerReceiver(ruidoso, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))

        sesion = MediaSession(this, "NeoFy").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() { NativeEngine.nativeCommand("play", "") }
                override fun onPause() { NativeEngine.nativeCommand("pausa", "") }
                override fun onSkipToNext() { NativeEngine.nativeCommand("siguiente", "") }
                override fun onSkipToPrevious() { NativeEngine.nativeCommand("anterior", "") }
                override fun onSeekTo(pos: Long) { NativeEngine.nativeCommand("posicion", pos.toString()) }
            })
            isActive = true
        }
        NativeEngine.nativeStart()
        NativeEngine.suscribir(oyente)
        activo = true
        hilo = Thread({ bucle(atributos) }, "neofy-audio").also { it.start() }
        // Estado ya conocido (p. ej. la pista que acaba de cargar la orden).
        NativeEngine.instantanea().forEach { alEvento(JSONObject(it)) }
        programarOcio()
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
            .setBufferSizeInBytes(minimo * 3)
            .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_POWER_SAVING)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        val trozo = ShortArray(4096)
        var sonando = false
        try {
            while (activo) {
                if (!NativeEngine.nativeSonando()) {
                    if (sonando) { pista.pause(); sonando = false }
                    // Sin audio: dormir hasta que un evento despierte el hilo.
                    synchronized(lock) { if (activo) lock.wait(1000) }
                    continue
                }
                if (!sonando) { pista.play(); sonando = true }
                val n = NativeEngine.nativeRead(trozo, trozo.size)
                if (n < 0) break
                if (n > 0) pista.write(trozo, 0, n) // bloquea al ritmo de la salida
            }
        } finally {
            runCatching { pista.pause(); pista.flush(); pista.release() }
        }
    }

    private fun alEvento(e: JSONObject) {
        when (e.optString("t")) {
            "pista" -> {
                titulo = e.optString("nombre", "NeoFy")
                artista = e.optString("artistas")
                album = e.optString("album")
                duracion = e.optLong("dur")
                cargarPortada(if (e.isNull("portada")) null else e.optString("portada"))
            }
            "estado" -> {
                posicion = e.optLong("pos")
                estado = when (e.optString("s")) {
                    "playing" -> PlaybackState.STATE_PLAYING
                    "paused" -> PlaybackState.STATE_PAUSED
                    "loading" -> PlaybackState.STATE_BUFFERING
                    else -> PlaybackState.STATE_STOPPED
                }
                if (estado == PlaybackState.STATE_PLAYING) principal.removeCallbacks(ocioso)
                else programarOcio()
            }
            "posicion" -> posicion = e.optLong("pos")
            "desconectado" -> { detener(); return }
            else -> return
        }
        synchronized(lock) { lock.notifyAll() }
        publicarMetadatos()
        sesion?.setPlaybackState(
            PlaybackState.Builder()
                .setActions(
                    PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                        PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SKIP_TO_NEXT or
                        PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_SEEK_TO
                )
                .setState(estado, posicion, if (estado == PlaybackState.STATE_PLAYING) 1f else 0f)
                .build()
        )
        getSystemService(NotificationManager::class.java).notify(ID_NOTIF, notificacion())
    }

    private fun publicarMetadatos() {
        sesion?.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, titulo)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, artista)
                .putString(MediaMetadata.METADATA_KEY_ALBUM, album)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, duracion)
                .apply { portada?.let { putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, it) } }
                .build()
        )
    }

    /** Portada para la pantalla bloqueada: una descarga por disco, fuera del hilo principal. */
    private fun cargarPortada(url: String?) {
        if (url == urlPortada) return
        urlPortada = url
        portada = null
        if (url == null || !url.startsWith("https://")) return
        thread(name = "neofy-portada") {
            val bmp = runCatching {
                val c = URL(url).openConnection() as HttpURLConnection
                c.connectTimeout = 8000
                c.readTimeout = 8000
                try { c.inputStream.use { BitmapFactory.decodeStream(it) } } finally { c.disconnect() }
            }.getOrNull() ?: return@thread
            principal.post {
                if (!activo || urlPortada != url) return@post
                portada = bmp
                publicarMetadatos()
                getSystemService(NotificationManager::class.java).notify(ID_NOTIF, notificacion())
            }
        }
    }

    /** Si nadie reproduce durante 10 min, se libera el servicio (plan: liberar al detenerse). */
    private fun programarOcio() {
        principal.removeCallbacks(ocioso)
        if (estado != PlaybackState.STATE_PLAYING) principal.postDelayed(ocioso, 10 * 60 * 1000L)
    }

    private fun detener() {
        if (!activo) { stopSelf(); return }
        activo = false
        principal.removeCallbacks(ocioso)
        NativeEngine.quitar(oyente)
        NativeEngine.nativeCommand("pausa", "")
        NativeEngine.nativeTone(false)
        synchronized(lock) { lock.notifyAll() }
        hilo?.join(800)
        hilo = null
        NativeEngine.nativeStop()
        runCatching { unregisterReceiver(ruidoso) }
        foco?.let { (getSystemService(Context.AUDIO_SERVICE) as AudioManager).abandonAudioFocusRequest(it) }
        foco = null
        sesion?.release()
        sesion = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        if (activo) detener()
        super.onDestroy()
    }

    private fun crearCanal() {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CANAL, "Reproduccion", NotificationManager.IMPORTANCE_LOW)
        )
    }

    private fun accion(texto: String, icono: Int, accion: String): Notification.Action {
        val pi = PendingIntent.getService(
            this, accion.hashCode(),
            Intent(this, AudioService::class.java).setAction(accion),
            PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Action.Builder(
            android.graphics.drawable.Icon.createWithResource(this, icono), texto, pi
        ).build()
    }

    private fun notificacion(): Notification {
        val abrir = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        val jugando = estado == PlaybackState.STATE_PLAYING
        val b = Notification.Builder(this, CANAL)
            .setSmallIcon(R.drawable.ic_notificacion)
            .setColor(getColor(R.color.neofy_marca))
            .setContentTitle(titulo)
            .setContentText(artista)
            .setContentIntent(abrir)
            .setOnlyAlertOnce(true)
            .setOngoing(jugando)
            .addAction(accion("Anterior", android.R.drawable.ic_media_previous, ACCION_ANTERIOR))
            .addAction(
                accion(
                    if (jugando) "Pausa" else "Reproducir",
                    if (jugando) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                    ACCION_ALTERNAR
                )
            )
            .addAction(accion("Siguiente", android.R.drawable.ic_media_next, ACCION_SIGUIENTE))
        sesion?.let {
            b.setStyle(
                Notification.MediaStyle().setMediaSession(it.sessionToken).setShowActionsInCompactView(0, 1, 2)
            )
        }
        return b.build()
    }

    companion object {
        const val ACCION_PARAR = "app.neofy.android.PARAR"
        const val ACCION_ALTERNAR = "app.neofy.android.ALTERNAR"
        const val ACCION_SIGUIENTE = "app.neofy.android.SIGUIENTE"
        const val ACCION_ANTERIOR = "app.neofy.android.ANTERIOR"
        private const val CANAL = "reproduccion"
        private const val ID_NOTIF = 1
    }
}
