import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/models.dart';
import '../core/player_state.dart';
import '../core/podcasts.dart';
import '../core/spotify_api.dart';
import 'desplegable_en_sitio.dart' show OpcionEnSitio;
import 'menu_contextual.dart';
import 'texto_traducido.dart';

/// Lo que se lleva escuchado de un episodio.
class BarraDeEpisodio extends StatelessWidget {
  const BarraDeEpisodio({super.key, required this.fraccion, this.ancho});

  final double fraccion;
  final double? ancho;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    return SizedBox(
      width: ancho,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: fraccion,
          minHeight: 4,
          backgroundColor: colores.onSurface.withValues(alpha: 0.15),
        ),
      ),
    );
  }
}

/// Vuelve a pintar [builder] cuando cambia el minuto de algún episodio.
class ConProgresoDePodcasts extends StatefulWidget {
  const ConProgresoDePodcasts({
    super.key,
    required this.progreso,
    required this.builder,
  });

  final ProgresoPodcasts? progreso;
  final WidgetBuilder builder;

  @override
  State<ConProgresoDePodcasts> createState() => _ConProgresoDePodcastsState();
}

class _ConProgresoDePodcastsState extends State<ConProgresoDePodcasts> {
  @override
  void initState() {
    super.initState();
    widget.progreso?.escuchar(_refrescar);
  }

  @override
  void didUpdateWidget(ConProgresoDePodcasts viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.progreso == widget.progreso) return;
    viejo.progreso?.dejarDeEscuchar(_refrescar);
    widget.progreso?.escuchar(_refrescar);
  }

  @override
  void dispose() {
    widget.progreso?.dejarDeEscuchar(_refrescar);
    super.dispose();
  }

  void _refrescar() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

Future<void> abrirEpisodioEnSpotify(BuildContext context, String uri) async {
  final avisos = ScaffoldMessenger.maybeOf(context);
  try {
    if (await launchUrl(Uri.parse(uri), mode: LaunchMode.externalApplication)) {
      return;
    }
  } catch (_) {
    // El protocolo puede no estar registrado, así que probamos el enlace web.
  }
  var abierta = false;
  try {
    abierta = await launchUrl(
      Uri.https('open.spotify.com', '/episode/${uri.split(':').last}'),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {}
  if (!abierta && (avisos?.mounted ?? false)) {
    avisos!.showSnackBar(
      const SnackBar(content: T('No se pudo abrir el episodio en Spotify.')),
    );
  }
}

/// Lo que se puede hacer con un episodio desde sus tres puntos o con el botón
/// derecho, además de reproducirlo.
List<OpcionEnSitio> opcionesDeEpisodio(
  BuildContext context, {
  required Track episodio,
  required PlayerController player,
  required SpotifyApi api,
  ValueChanged<Podcast>? onAbrirPodcast,
}) {
  final progreso = player.progreso;
  final ficha = api.fichas.conocida(episodio.uri);
  final escuchado = progreso?.escuchado(episodio.uri) ?? false;
  final avisos = ScaffoldMessenger.maybeOf(context);
  return [
    ...opcionesAudio(context, episodio),
    OpcionEnSitio(
      icono: Icons.queue_music,
      texto: 'Añadir a la cola',
      onTap: () => unawaited(() async {
        await player.addToQueue(episodio.uri, pista: episodio);
        if (avisos?.mounted ?? false) {
          avisos!.showSnackBar(
            const SnackBar(
              content: T('Añadido a la cola'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      }()),
    ),
    if (progreso != null)
      OpcionEnSitio(
        icono: escuchado ? Icons.remove_done : Icons.done_all,
        texto: escuchado
            ? 'Marcar como no escuchado'
            : 'Marcar como escuchado',
        onTap: () => unawaited(
          progreso.marcar(episodio, escuchado: !escuchado, ficha: ficha),
        ),
      ),
    if (onAbrirPodcast != null && ficha != null)
      OpcionEnSitio(
        icono: Icons.podcasts_outlined,
        texto: 'Ir al pódcast',
        onTap: () => onAbrirPodcast(ficha.programa),
      ),
    OpcionEnSitio(
      icono: Icons.link_rounded,
      texto: 'Copiar enlace',
      onTap: () => unawaited(copiarEnlaceSpotify(context, episodio.uri)),
      separadorAntes: true,
    ),
    OpcionEnSitio(
      icono: Icons.open_in_new,
      texto: 'Abrir en Spotify',
      onTap: () => unawaited(abrirEpisodioEnSpotify(context, episodio.uri)),
    ),
  ];
}
