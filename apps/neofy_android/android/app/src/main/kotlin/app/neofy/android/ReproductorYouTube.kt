package app.neofy.android

import android.content.Context
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.mkv.MatroskaExtractor
import androidx.media3.extractor.mp4.FragmentedMp4Extractor
import androidx.media3.extractor.mp4.Mp4Extractor
import androidx.media3.extractor.text.SubtitleParser
import org.json.JSONObject

/**
 * Salida de audio de las cuentas sin Premium. Solo reproduce lo que le manda
 * Dart (`core/libre.dart`), que lleva la cola: aqui no hay listas ni busquedas.
 * Se usa siempre desde el hilo principal. El foco, la notificacion y los
 * bloqueos de energia los lleva AudioService, igual que con Spotify.
 */
@OptIn(UnstableApi::class)
object ReproductorYouTube {
    private var exo: ExoPlayer? = null
    private val agentes = HashMap<String, String>()

    private fun crear(c: Context): ExoPlayer {
        val red = DefaultHttpDataSource.Factory()
            .setConnectTimeoutMs(8000).setReadTimeoutMs(8000).setAllowCrossProtocolRedirects(false)
        val datos = ResolvingDataSource.Factory(DefaultDataSource.Factory(c, red)) { spec ->
            // Cada direccion solo vale con el agente con el que se pidio.
            agentes[spec.uri.toString()]?.let { spec.withAdditionalHeaders(mapOf("User-Agent" to it)) } ?: spec
        }
        val formatos = ExtractorsFactory {
            arrayOf<Extractor>(
                FragmentedMp4Extractor(SubtitleParser.Factory.UNSUPPORTED),
                Mp4Extractor(SubtitleParser.Factory.UNSUPPORTED),
                MatroskaExtractor(SubtitleParser.Factory.UNSUPPORTED),
            )
        }
        return ExoPlayer.Builder(c, ProgressiveMediaSource.Factory(datos, formatos))
            .setLoadControl(
                DefaultLoadControl.Builder()
                    .setBufferDurationsMs(30_000, 90_000, 500, 1500)
                    .setTargetBufferBytes(4 shl 20).build()
            )
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),
                false,
            )
            .build().also { it.addListener(Oyente(it)) }
    }

    private class Oyente(private val p: ExoPlayer) : Player.Listener {
        override fun onIsPlayingChanged(sonando: Boolean) {
            if (sonando) avisar("sonando")
            else if (p.playbackState == Player.STATE_READY && !p.playWhenReady) avisar("pausa")
        }

        override fun onPlaybackStateChanged(estado: Int) {
            if (estado == Player.STATE_BUFFERING) avisar("carga")
            if (estado == Player.STATE_ENDED) avisar("fin")
            if (estado == Player.STATE_READY && !p.playWhenReady) avisar("pausa")
        }

        override fun onMediaItemTransition(item: MediaItem?, motivo: Int) {
            if (motivo != Player.MEDIA_ITEM_TRANSITION_REASON_AUTO) return
            // Lo ya sonado no hace falta: solo quedan esta y la siguiente.
            while (p.currentMediaItemIndex > 0) p.removeMediaItem(0)
            avisar("cambio")
        }

        override fun onPlayerError(e: PlaybackException) {
            var causa: Throwable? = e
            while (causa != null && causa !is HttpDataSource.InvalidResponseCodeException) causa = causa.cause
            avisar("error", (causa as? HttpDataSource.InvalidResponseCodeException)?.responseCode ?: 0)
        }

        private fun avisar(que: String, codigo: Int = 0) = NativeEngine.publicar(
            JSONObject().put("t", "yt").put("e", que).put("pos", p.currentPosition.coerceAtLeast(0))
                .put("id", p.currentMediaItem?.mediaId ?: "").put("codigo", codigo)
                .put("dur", p.duration.coerceAtLeast(0)).toString()
        )
    }

    private fun pista(id: String, url: String, agente: String): MediaItem {
        if (agentes.size > 20) agentes.clear()
        agentes[Uri.parse(url).toString()] = agente
        return MediaItem.Builder().setMediaId(id).setUri(url).build()
    }

    fun cargar(c: Context, id: String, url: String, agente: String, ms: Long, sonar: Boolean, velocidad: Float) {
        val p = exo ?: crear(c.applicationContext).also { exo = it }
        p.setPlaybackSpeed(velocidad)
        p.setMediaItem(pista(id, url, agente), ms)
        p.playWhenReady = sonar
        p.prepare()
    }

    /** La que va despues, para enlazar sin silencio. Sin direccion, se quita. */
    fun siguiente(id: String?, url: String?, agente: String?) {
        val p = exo ?: return
        while (p.mediaItemCount > p.currentMediaItemIndex + 1) p.removeMediaItem(p.mediaItemCount - 1)
        if (id != null && url != null && p.mediaItemCount > 0) p.addMediaItem(pista(id, url, agente ?: ""))
    }

    /** `false` si no hay nada cargado que continuar. */
    fun seguir(): Boolean {
        val p = exo ?: return false
        if (p.mediaItemCount == 0 || p.playbackState == Player.STATE_IDLE || p.playbackState == Player.STATE_ENDED) return false
        p.play()
        return true
    }

    fun pausar() { exo?.pause() }

    fun posicion(ms: Long) { exo?.seekTo(ms) }

    fun volumen(v: Float) { exo?.volume = v }

    /** Mas rapido o mas lento sin cambiar el tono de la voz. */
    fun velocidad(v: Float) { exo?.setPlaybackSpeed(v) }

    fun parar() { exo?.run { stop(); clearMediaItems() } }

    fun liberar() {
        exo?.release()
        exo = null
        agentes.clear()
    }
}
