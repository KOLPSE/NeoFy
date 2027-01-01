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
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.view.KeyEvent
import android.net.wifi.WifiManager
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
    private var tieneFoco = false
    private var reanudar = false // tras una llamada o un aviso
    private var sesion: MediaSession? = null
    private val principal = Handler(Looper.getMainLooper())
    private val ocioso = Runnable { detener() }
    private val apagado = Runnable { apagarPorTiempo() }
    private var pistaDeApagado: String? = null // apagar al acabar esta cancion
    private var uri = ""
    private var cpu: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null

    private var titulo = "NeoFy"
    private var artista = ""
    private var album = ""
    private var duracion = 0L
    private var urlPortada: String? = null
    private var portada: Bitmap? = null
    private var posicion = 0L
    private var instante = 0L // cuando se supo la posicion
    private var velocidad = 1f
    private val esEpisodio get() = uri.contains(":episode:")
    @Volatile private var estado = PlaybackState.STATE_STOPPED

    private val oyente: (String) -> Unit = { json -> principal.post { alEvento(JSONObject(json)) } }

    private val ruidoso = object : BroadcastReceiver() {
        override fun onReceive(c: Context?, i: Intent?) {
            if (i?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                NativeEngine.orden("pausa", "")
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACCION_PARAR -> detener()
            ACCION_ALTERNAR -> NativeEngine.orden("alternar", "")
            ACCION_SIGUIENTE -> NativeEngine.orden("siguiente", "")
            ACCION_ANTERIOR -> NativeEngine.orden("anterior", "")
            ACCION_ATRAS -> moverse(-SALTO_ATRAS)
            ACCION_ADELANTE -> moverse(SALTO_ADELANTE)
            ACCION_TEMPORIZADOR -> programarApagado(intent.getIntExtra("minutos", 0))
            else -> iniciar()
        }
        return START_NOT_STICKY
    }

    private fun iniciar() {
        if (activo) { programarOcio(); return } // una sola instancia
        crearCanal()
        startForeground(ID_NOTIF, notificacion(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        val atributos = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()
        foco = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(atributos)
            .setOnAudioFocusChangeListener { cambio ->
                when (cambio) {
                    AudioManager.AUDIOFOCUS_LOSS -> perderFoco(volvera = false)
                    AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> perderFoco(volvera = true)
                    AudioManager.AUDIOFOCUS_GAIN -> {
                        tieneFoco = true
                        if (reanudar) NativeEngine.orden("play", "")
                        reanudar = false
                    }
                }
            }
            .build()
        // El foco se pide al sonar: abrir el servicio no debe callar a otra app.
        registerReceiver(ruidoso, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))

        sesion = MediaSession(this, "NeoFy").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() { NativeEngine.orden("play", "") }
                override fun onPause() { NativeEngine.orden("pausa", "") }
                override fun onSkipToNext() { NativeEngine.orden("siguiente", "") }
                override fun onSkipToPrevious() { NativeEngine.orden("anterior", "") }
                override fun onSeekTo(pos: Long) { NativeEngine.orden("posicion", pos.toString()) }
                override fun onFastForward() = moverse(SALTO_ADELANTE)
                override fun onRewind() = moverse(-SALTO_ATRAS)
                override fun onCustomAction(accion: String, extras: Bundle?) {
                    when (accion) {
                        ACCION_ATRAS -> moverse(-SALTO_ATRAS)
                        ACCION_ADELANTE -> moverse(SALTO_ADELANTE)
                    }
                }

                // Con un episodio no se ofrecen anterior y siguiente, pero los
                // botones de los auriculares siguen cambiando de episodio.
                override fun onMediaButtonEvent(i: Intent): Boolean {
                    @Suppress("DEPRECATION")
                    val tecla = i.getParcelableExtra<KeyEvent>(Intent.EXTRA_KEY_EVENT)
                    val orden = when (tecla?.keyCode) {
                        KeyEvent.KEYCODE_MEDIA_NEXT -> "siguiente"
                        KeyEvent.KEYCODE_MEDIA_PREVIOUS -> "anterior"
                        else -> null
                    }
                    if (!esEpisodio || orden == null) return super.onMediaButtonEvent(i)
                    if (tecla?.action == KeyEvent.ACTION_DOWN) NativeEngine.orden(orden, "")
                    return true
                }
            })
            isActive = true
        }
        NativeEngine.nativeStart()
        NativeEngine.suscribir(oyente)
        activo = true
        enMarcha = true
        cpu = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "neofy:audio").apply { setReferenceCounted(false) }
        @Suppress("DEPRECATION")
        wifi = (applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
            .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "neofy:audio").apply { setReferenceCounted(false) }
        hilo = Thread({ bucle(atributos) }, "neofy-audio").also { it.start() }
        // Estado ya conocido (p. ej. la pista que acaba de cargar la orden).
        NativeEngine.instantanea().forEach { alEvento(JSONObject(it)) }
        programarOcio()
    }

    /**
     * Con la pantalla apagada el movil se duerme entre dos canciones, justo
     * cuando hay que pedir la siguiente. Solo mientras suena o carga.
     */
    private fun mantenerDespierto() {
        val hace = estado == PlaybackState.STATE_PLAYING || estado == PlaybackState.STATE_BUFFERING
        if (hace) {
            // Tope por si se pierde la red cargando: se renueva con cada cambio.
            cpu?.acquire(if (estado == PlaybackState.STATE_PLAYING) (duracion / velocidad).toLong() + 60_000L else 120_000L)
            wifi?.acquire()
        } else {
            cpu?.release()
            wifi?.release()
        }
    }

    private fun moverse(ms: Long) {
        val pasado = if (estado == PlaybackState.STATE_PLAYING) {
            ((SystemClock.elapsedRealtime() - instante) * velocidad).toLong()
        } else 0L
        val destino = (posicion + pasado + ms).coerceIn(0L, if (duracion > 0) duracion else Long.MAX_VALUE)
        NativeEngine.orden("posicion", destino.toString())
    }

    private fun programarApagado(minutos: Int) {
        principal.removeCallbacks(apagado)
        pistaDeApagado = null
        if (!activo) { stopSelf(); return }
        val e = JSONObject().put("t", "temporizador")
        when {
            minutos > 0 -> {
                principal.postDelayed(apagado, minutos * 60_000L)
                e.put("hasta", System.currentTimeMillis() + minutos * 60_000L)
            }
            minutos < 0 -> { pistaDeApagado = uri; e.put("fin", true) }
        }
        NativeEngine.publicar(e.toString())
    }

    private fun apagarPorTiempo() {
        NativeEngine.orden("pausa", "")
        programarApagado(0)
    }

    /** Otra app pudo quedarse el foco: se pide al empezar a sonar, no solo al abrir. */
    private fun pedirFoco() {
        val f = foco ?: return
        if (tieneFoco) return
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        tieneFoco = audio.requestAudioFocus(f) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        // Durante una llamada el sistema lo niega: no sonar encima.
        if (!tieneFoco && estado == PlaybackState.STATE_PLAYING) NativeEngine.orden("pausa", "")
    }

    private fun perderFoco(volvera: Boolean) {
        tieneFoco = false
        reanudar = volvera && estado == PlaybackState.STATE_PLAYING
        NativeEngine.orden("pausa", "")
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
        fun crear() = AudioTrack.Builder()
            .setAudioAttributes(atributos)
            .setAudioFormat(formato)
            .setBufferSizeInBytes(minimo * 3)
            .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_POWER_SAVING)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        // Se abre al sonar: en espera no ocupa la salida del movil.
        var pista: AudioTrack? = null
        val trozo = ShortArray(4096)
        var sonando = false
        try {
            while (activo) {
                if (NativeEngine.externo || !NativeEngine.nativeSonando()) {
                    if (sonando) { pista?.pause(); sonando = false }
                    // Sin audio: dormir hasta que un evento despierte el hilo. Si esta a
                    // punto de sonar se mira a menudo: el motor no espera a la salida.
                    val pronto = !NativeEngine.externo && (estado == PlaybackState.STATE_PLAYING || estado == PlaybackState.STATE_BUFFERING)
                    synchronized(lock) { if (activo) lock.wait(if (pronto) 50 else 2000) }
                    continue
                }
                val salida = pista ?: crear().also { pista = it }
                if (!sonando) { salida.play(); sonando = true }
                val n = NativeEngine.nativeRead(trozo, trozo.size)
                if (n < 0) break
                if (n > 0) salida.write(trozo, 0, n) // bloquea al ritmo de la salida
            }
        } finally {
            runCatching { pista?.run { pause(); flush(); release() } }
        }
    }

    private fun alEvento(e: JSONObject) {
        when (e.optString("t")) {
            "pista" -> {
                uri = e.optString("uri")
                pistaDeApagado?.let { if (it != uri) apagarPorTiempo() }
                titulo = e.optString("nombre", "NeoFy")
                artista = e.optString("artistas")
                album = e.optString("album")
                duracion = e.optLong("dur")
                cargarPortada(if (e.isNull("portada")) null else e.optString("portada"))
            }
            "estado" -> {
                posicion = e.optLong("pos")
                instante = SystemClock.elapsedRealtime()
                velocidad = e.optDouble("vel", 1.0).toFloat()
                estado = when (e.optString("s")) {
                    "playing" -> PlaybackState.STATE_PLAYING
                    "paused" -> PlaybackState.STATE_PAUSED
                    "loading" -> PlaybackState.STATE_BUFFERING
                    else -> PlaybackState.STATE_STOPPED
                }
                if (estado == PlaybackState.STATE_PLAYING) {
                    principal.removeCallbacks(ocioso)
                    pedirFoco()
                } else programarOcio()
            }
            "posicion" -> {
                posicion = e.optLong("pos")
                instante = SystemClock.elapsedRealtime()
            }
            "reconectando" -> {
                // Lo que suena no depende de la sesion de Spotify.
                if (NativeEngine.externo) return
                // El servicio sigue vivo para continuar cuando vuelva la red.
                if (estado == PlaybackState.STATE_PLAYING) estado = PlaybackState.STATE_BUFFERING
                programarOcio()
            }
            "desconectado" -> { detener(); return }
            else -> return
        }
        synchronized(lock) { lock.notifyAll() }
        mantenerDespierto()
        publicarMetadatos()
        val comunes = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SEEK_TO
        val b = PlaybackState.Builder()
            .setState(estado, posicion, if (estado == PlaybackState.STATE_PLAYING) velocidad else 0f)
        if (esEpisodio) {
            b.setActions(comunes or PlaybackState.ACTION_FAST_FORWARD or PlaybackState.ACTION_REWIND)
                .addCustomAction(ACCION_ATRAS, getString(R.string.atras15), R.drawable.ic_atras_15)
                .addCustomAction(ACCION_ADELANTE, getString(R.string.adelante30), R.drawable.ic_adelante_30)
        } else {
            b.setActions(comunes or PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS)
        }
        sesion?.setPlaybackState(b.build())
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
        enMarcha = false
        principal.removeCallbacks(ocioso)
        principal.removeCallbacks(apagado)
        if (pistaDeApagado != null || NativeEngine.hay("temporizador")) NativeEngine.publicar("{\"t\":\"temporizador\"}")
        pistaDeApagado = null
        cpu?.release()
        wifi?.release()
        NativeEngine.quitar(oyente)
        NativeEngine.orden("pausa", "")
        NativeEngine.nativeTone(false)
        synchronized(lock) { lock.notifyAll() }
        hilo?.join(800)
        hilo = null
        NativeEngine.nativeStop()
        runCatching { unregisterReceiver(ruidoso) }
        foco?.let { (getSystemService(Context.AUDIO_SERVICE) as AudioManager).abandonAudioFocusRequest(it) }
        foco = null
        tieneFoco = false
        reanudar = false
        sesion?.release()
        sesion = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        ReproductorYouTube.liberar()
        NativeEngine.dormirSiSobra()
        stopSelf()
        // Sin pantalla ni musica no hace falta conservar la interfaz.
        principal.post { MainActivity.soltarMotor() }
    }

    /** App cerrada desde recientes: la musica sigue; en pausa no queda nada. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        if (estado != PlaybackState.STATE_PLAYING && estado != PlaybackState.STATE_BUFFERING) detener()
    }

    override fun onDestroy() {
        if (activo) detener()
        super.onDestroy()
    }

    private fun crearCanal() {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CANAL, getString(R.string.canal), NotificationManager.IMPORTANCE_LOW)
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
            .setContentText(if (uri.isEmpty()) getString(R.string.disponible) else artista)
            .setContentIntent(abrir)
            .setOnlyAlertOnce(true)
            .setOngoing(jugando)
            .addAction(
                if (esEpisodio) accion(getString(R.string.atras15), R.drawable.ic_atras_15, ACCION_ATRAS)
                else accion(getString(R.string.anterior), android.R.drawable.ic_media_previous, ACCION_ANTERIOR)
            )
            .addAction(
                accion(
                    getString(if (jugando) R.string.pausa else R.string.reproducir),
                    if (jugando) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                    ACCION_ALTERNAR
                )
            )
            .addAction(
                if (esEpisodio) accion(getString(R.string.adelante30), R.drawable.ic_adelante_30, ACCION_ADELANTE)
                else accion(getString(R.string.siguiente), android.R.drawable.ic_media_next, ACCION_SIGUIENTE)
            )
        sesion?.let {
            b.setStyle(
                Notification.MediaStyle().setMediaSession(it.sessionToken).setShowActionsInCompactView(0, 1, 2)
            )
        }
        return b.build()
    }

    companion object {
        @Volatile var enMarcha = false
            private set
        const val ACCION_PARAR = "app.neofy.android.PARAR"
        const val ACCION_ALTERNAR = "app.neofy.android.ALTERNAR"
        const val ACCION_SIGUIENTE = "app.neofy.android.SIGUIENTE"
        const val ACCION_ANTERIOR = "app.neofy.android.ANTERIOR"
        const val ACCION_ATRAS = "app.neofy.android.ATRAS"
        const val ACCION_ADELANTE = "app.neofy.android.ADELANTE"
        private const val SALTO_ATRAS = 15_000L
        private const val SALTO_ADELANTE = 30_000L
        const val ACCION_TEMPORIZADOR = "app.neofy.android.TEMPORIZADOR"
        private const val CANAL = "reproduccion"
        private const val ID_NOTIF = 1
    }
}
