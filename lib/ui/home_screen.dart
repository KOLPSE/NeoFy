import 'dart:async';

import 'package:flutter/material.dart';

import '../core/home_store.dart';
import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/settings.dart' show modoRendimiento;
import '../core/temas.dart';
import 'art_image.dart';
import 'menu_contextual.dart';
import 'movimiento.dart';
import 'tira_horizontal.dart';
import 'texto_traducido.dart';
import 'track_tile.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.home,
    required this.player,
    required this.likes,
    required this.onReauth,
    required this.onAbrirArtista,
    this.onAbrirAlbum,
    this.onAbrirAlbumDePista,
    this.onAbrirPodcasts,
  });

  final HomeStore home;
  final PlayerController player;
  final LikedStore likes;
  final Future<void> Function() onReauth;

  final void Function(Artist) onAbrirArtista;
  final void Function(Album)? onAbrirAlbum;
  final void Function(Track)? onAbrirAlbumDePista;
  final VoidCallback? onAbrirPodcasts;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _filtro = 'todo';

  @override
  void initState() {
    super.initState();
    unawaited(widget.home.cargar());
  }

  Future<void> _reauthYRecargar() async {
    await widget.onReauth();
    // Tras el login el State de esta pantalla se reutiliza: initState no
    // vuelve a correr y, si la primera carga salió por falta de permisos,
    // aquí seguiría el hueco vacío para siempre.
    await widget.home.cargar(forzar: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = EstiloNeoFy.de(context);
    final nocturno = estilo.usaInterfazNocturna;
    final experimental = estilo.esExperimental;

    if (!widget.home.puedeLeer) return _avisoPermisos(theme);

    return AnimatedBuilder(
      animation: widget.home,
      builder: (context, _) {
        final home = widget.home;
        final accesosExp = experimental
            ? home.recientes.take(8).toList()
            : const <Track>[];
        final destacada = !experimental && nocturno && home.recientes.isNotEmpty
            ? home.recientes.first
            : null;
        final accesos = destacada == null
            ? const <Track>[]
            : home.recientes.skip(1).take(4).toList();
        final cantidadAccesos = experimental
            ? accesosExp.length
            : (destacada == null ? 0 : 1 + accesos.length);
        final recientes = cantidadAccesos == 0
            ? home.recientes
            : home.recientes.skip(cantidadAccesos).toList();
        Future<void> reproducirReciente(int indice) => widget.player.playLista([
          for (final t in home.recientes) t.uri,
        ], desde: indice);
        // Permisos llegaron después (reauth desde otra pantalla, scopes
        // tardíos): dispara la carga que initState no pudo hacer. Si ya
        // falló, no insistir en cada rebuild — el botón de actualizar sí.
        if (!home.cargado && !home.cargando && home.error == null) {
          unawaited(home.cargar());
        }
        if (home.cargando && home.vacio) {
          return const Center(child: CircularProgressIndicator());
        }
        if (home.error != null && home.vacio) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(home.error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.error)),
            ),
          );
        }

        final episodiosRecientes = [
          for (final t in home.recientes)
            if (t.isEpisode) t,
        ];

        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
              child: Row(
                children: [
                  T(
                    'Inicio',
                    style: nocturno
                        ? theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                          )
                        : theme.textTheme.headlineSmall,
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Actualizar',
                    icon: const Icon(Icons.refresh),
                    onPressed: home.cargando
                        ? null
                        : () => unawaited(home.cargar(forzar: true)),
                  ),
                ],
              ),
            ),
            if (experimental)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _ChipInicio(
                      etiqueta: 'Todo',
                      seleccionado: _filtro == 'todo',
                      onTap: () => setState(() => _filtro = 'todo'),
                    ),
                    _ChipInicio(
                      etiqueta: 'Música',
                      seleccionado: _filtro == 'musica',
                      onTap: () => setState(() => _filtro = 'musica'),
                    ),
                    _ChipInicio(
                      etiqueta: 'Pódcasts',
                      seleccionado: _filtro == 'podcasts',
                      onTap: () => setState(() => _filtro = 'podcasts'),
                    ),
                  ],
                ),
              ),
            if (experimental && _filtro == 'podcasts') ...[
              if (episodiosRecientes.isNotEmpty) ...[
                const _Titulo('Episodios recientes'),
                TiraDeCanciones(
                  tracks: episodiosRecientes,
                  likes: widget.likes,
                  onPlay: (i) => widget.player.playLista([
                    for (final e in episodiosRecientes) e.uri,
                  ], desde: i),
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      T(
                        'Aún no has reproducido pódcasts recientemente.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (widget.onAbrirPodcasts != null) ...[
                        const SizedBox(height: 12),
                        FilledButton.tonalIcon(
                          onPressed: widget.onAbrirPodcasts,
                          icon: const Icon(Icons.podcasts_outlined),
                          label: const T('Explorar pódcasts'),
                        ),
                      ],
                    ],
                  ),
                ),
            ] else ...[
            if (experimental && accesosExp.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: _GridAccesosRapidosExperimental(
                  pistas: accesosExp,
                  likes: widget.likes,
                  onPlay: reproducirReciente,
                  onQueue: (t) async {
                    await widget.player.addToQueue(t.uri);
                    if (!context.mounted) return;
                    final msg = await traducirTexto(context, 'Añadida a la cola');
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(msg),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                  onIrAlbum: widget.onAbrirAlbumDePista,
                  onIrArtista: widget.onAbrirArtista,
                ),
              ),
            if (destacada != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                child: LayoutBuilder(
                  builder: (context, espacio) {
                    final enParalelo = accesos.isNotEmpty && espacio.maxWidth >= 1000;
                    final destacadaActual = _EscuchaDestacada(
                      pista: destacada,
                      reproducir: () => reproducirReciente(0),
                    );
                    final recientesRapidas = _AccesosRecientes(
                      pistas: accesos,
                      onPlay: (i) => reproducirReciente(i + 1),
                      alLado: enParalelo,
                    );
                    if (enParalelo) {
                      return Row(
                        children: [
                          Expanded(flex: 5, child: destacadaActual),
                          const SizedBox(width: 12),
                          Expanded(flex: 4, child: recientesRapidas),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        destacadaActual,
                        if (accesos.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          recientesRapidas,
                        ],
                      ],
                    );
                  },
                ),
              ),
            if (recientes.isNotEmpty) ...[
              _Titulo('Vuelve a escuchar'),
              TiraDeCanciones(
                tracks: recientes,
                likes: widget.likes,
                onPlay: (i) => reproducirReciente(i + cantidadAccesos),
                onQueue: (t) async {
                  await widget.player.addToQueue(t.uri);
                  if (!context.mounted) return;
                  final msg = await traducirTexto(context, 'Añadida a la cola');
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
                  );
                },
                onIrAlbum: widget.onAbrirAlbumDePista,
                onIrArtista: widget.onAbrirArtista,
              ),
            ],
            if (home.paraTi.isNotEmpty) ...[
              _Titulo('Hecho para ti'),
              if (!nocturno) Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: T(
                  '   Canciones de tus artistas top que no has escuchado hace poco',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              TiraDeCanciones(
                tracks: home.paraTi,
                likes: widget.likes,
                onPlay: (i) => widget.player.playLista(
                  [for (final t in home.paraTi) t.uri],
                  desde: i,
                ),
                onQueue: (t) async {
                  await widget.player.addToQueue(t.uri);
                  if (!context.mounted) return;
                  final msg = await traducirTexto(context, 'Añadida a la cola');
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
                  );
                },
                onIrAlbum: widget.onAbrirAlbumDePista,
                onIrArtista: widget.onAbrirArtista,
              ),
            ],
            if (home.artistas.isNotEmpty) ...[
              _Titulo('Tus artistas'),
              TiraDeArtistas(
                artistas: home.artistas,
                onAbrir: widget.onAbrirArtista,
                onPlayArtist: (a) => unawaited(widget.player.playContext(a.uri)),
              ),
            ],
            if (home.novedades.isNotEmpty) ...[
              _Titulo('Novedades'),
              if (!nocturno) Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: T(
                  '   Lo último publicado en Spotify',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              TiraDeAlbumes(
                albumes: home.novedades,
                onAbrir: widget.onAbrirAlbum ??
                    (a) => widget.player.playContext(a.uri),
                onPlayAlbum: (a) => widget.player.playContext(a.uri),
                onAbrirArtista: widget.onAbrirArtista,
              ),
            ],
            if (home.masEscuchadas.isNotEmpty) ...[
              _Titulo('Lo que más escuchas'),
              if (!nocturno) Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: T(
                  '   De las últimas semanas',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              ListenableBuilder(
                listenable: Listenable.merge([
                  widget.player.currentUri,
                  widget.player,
                ]),
                builder: (context, _) {
                  final currentUri = widget.player.currentUri.value;
                  final sonando = widget.player.state.isPlaying;
                  return Column(
                    children: [
                      for (var i = 0; i < home.masEscuchadas.length; i++)
                        TrackTile(
                          track: home.masEscuchadas[i],
                          likes: widget.likes,
                          leadingNumber: i + 1,
                          isCurrent: currentUri == home.masEscuchadas[i].uri,
                          isPlaying: sonando,
                          actions: TrackActions(
                            onPlay: () => widget.player.playLista(
                              [for (final t in home.masEscuchadas) t.uri],
                              desde: i,
                            ),
                            onPause: () =>
                                unawaited(widget.player.togglePlay()),
                            onQueue: () async {
                              await widget.player
                                  .addToQueue(home.masEscuchadas[i].uri);
                              if (!context.mounted) return;
                              final t = await traducirTexto(
                                  context, 'Añadida a la cola');
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(t),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            },
                            onIrAlbum: widget.onAbrirAlbumDePista != null &&
                                    home.masEscuchadas[i].album.isNotEmpty
                                ? () => widget.onAbrirAlbumDePista!(
                                      home.masEscuchadas[i],
                                    )
                                : null,
                            onIrArtista:
                                home.masEscuchadas[i].listaDeArtistas.isNotEmpty
                                    ? () => widget.onAbrirArtista(
                                          home.masEscuchadas[i]
                                              .listaDeArtistas
                                              .first
                                              .comoArtista,
                                        )
                                    : null,
                            onArtistaTap: widget.onAbrirArtista,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
            if (!home.cargando && home.vacio)
              Padding(
                padding: const EdgeInsets.all(32),
                child: T(
                  'Todavía no hay historial que enseñar. Pon algo de música y '
                  'vuelve por aquí.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _avisoPermisos(ThemeData theme) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.home_outlined, size: 40, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              T('Falta un permiso para la portada',
                  style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              T(
                'Para enseñarte lo que más escuchas y tu historial hacen falta '
                'dos permisos que tu sesión no incluye, porque se pidieron '
                'después de que la iniciaras.\n\n'
                'Un inicio de sesión antiguo no gana permisos al renovarse: hay '
                'que volver a pasar por Spotify una vez. No perderás nada.',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => unawaited(_reauthYRecargar()),
                icon: const Icon(Icons.refresh),
                label: T('Volver a iniciar sesión'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EscuchaDestacada extends StatelessWidget {
  const _EscuchaDestacada({required this.pista, required this.reproducir});

  final Track pista;
  final VoidCallback reproducir;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(EstiloNeoFy.de(context).radio),
        gradient: LinearGradient(
          colors: [
            colores.surfaceContainerHigh,
            Color.lerp(colores.surfaceContainerHigh, colores.primary, 0.12)!,
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T(
                    'Última escucha',
                    style: tema.textTheme.bodySmall?.copyWith(
                      color: colores.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    pista.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      height: 1.12,
                    ),
                  ),
                  Text(
                    pista.artists,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.bodyMedium?.copyWith(
                      color: colores.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: reproducir,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const T('Reproducir'),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            ArtImage(
              url: pista.artSmall,
              urlGrande: pista.artMedium,
              size: 128,
            ),
          ],
        ),
      ),
    );
  }
}

class _AccesosRecientes extends StatelessWidget {
  const _AccesosRecientes({
    required this.pistas,
    required this.onPlay,
    required this.alLado,
  });

  final List<Track> pistas;
  final ValueChanged<int> onPlay;
  final bool alLado;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    const hueco = 8.0;
    const radio = BorderRadius.all(Radius.circular(8));
    final lado = alLado ? 76.0 : 48.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columnas = !alLado && constraints.maxWidth >= 850 ? 4 : 2;
        final ancho =
            (constraints.maxWidth - hueco * (columnas - 1)) / columnas;
        return Wrap(
          spacing: hueco,
          runSpacing: hueco,
          children: [
            for (final (i, pista) in pistas.indexed)
              SizedBox(
                width: ancho,
                child: Material(
                  color: colores.surfaceContainerHigh,
                  borderRadius: radio,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onPlay(i),
                    borderRadius: radio,
                    child: Row(
                      children: [
                        ArtImage(
                          url: pista.artSmall,
                          urlGrande: pista.artMedium,
                          size: lado,
                          radius: 0,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            pista.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: tema.textTheme.titleSmall,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            size: 18,
                            color: colores.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
    child: T(
      texto,
      style: EstiloNeoFy.de(context).usaInterfazNocturna
          ? Theme.of(context).textTheme.titleLarge
          : Theme.of(context).textTheme.titleMedium,
    ),
  );
}

const double _huecoTarjeta = 6;
const double _margenTarjeta = 4;

double _altoDeTarjeta(
  BuildContext context,
  TextStyle estilo, {
  required double lado,
  required int lineas,
}) {
  final tamano = MediaQuery.textScalerOf(context).scale(estilo.fontSize ?? 14);
  final altoDeLinea = tamano * (estilo.height ?? 1.4);
  return _margenTarjeta * 2 +
      lado +
      _huecoTarjeta +
      (altoDeLinea * lineas).ceilToDouble();
}

class TiraDeCanciones extends StatelessWidget {
  const TiraDeCanciones({
    super.key,
    required this.tracks,
    required this.onPlay,
    this.likes,
    this.onQueue,
    this.onIrAlbum,
    this.onIrArtista,
  });

  static const double _ladoTarjeta = 128;

  final List<Track> tracks;

  final void Function(int indice) onPlay;
  final LikedStore? likes;
  final Future<void> Function(Track)? onQueue;
  final void Function(Track)? onIrAlbum;
  final void Function(Artist)? onIrArtista;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12);
    return TiraHorizontal(
      alto: _altoDeTarjeta(context, estilo, lado: _ladoTarjeta, lineas: 2),
      centroDeFlechas: _margenTarjeta + _ladoTarjeta / 2,
      itemCount: tracks.length,
      itemBuilder: (context, i) {
        final t = tracks[i];
        return RegionContextual(
          opciones: () => accionesContextualesDePista(
            context,
            pista: t,
            likes: likes,
            actions: TrackActions(
              onPlay: () => onPlay(i),
              onQueue: onQueue != null ? () => unawaited(onQueue!(t)) : null,
              onIrAlbum: onIrAlbum != null && t.album.isNotEmpty
                  ? () => onIrAlbum!(t)
                  : null,
              onIrArtista: onIrArtista != null && t.listaDeArtistas.isNotEmpty
                  ? () => onIrArtista!(t.listaDeArtistas.first.comoArtista)
                  : null,
            ),
          ),
          child: _TarjetaConPlayFlotante(
            ancho: _ladoTarjeta,
            radio: EstiloNeoFy.de(context).radio,
            onTap: () => onPlay(i),
            onPlay: () => onPlay(i),
            imagen: ArtImage(
              url: t.artSmall,
              urlGrande: t.artMedium,
              size: _ladoTarjeta,
            ),
            textos: [
              Text(
                t.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: estilo.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                t.artists,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: estilo.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class TiraDeArtistas extends StatelessWidget {
  const TiraDeArtistas({
    super.key,
    required this.artistas,
    required this.onAbrir,
    this.subtituloDe,
    this.onPlayArtist,
  });

  static const double _lado = 108;

  final List<Artist> artistas;

  final void Function(Artist) onAbrir;
  final String? Function(Artist)? subtituloDe;
  final void Function(Artist)? onPlayArtist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12);
    final extra = subtituloDe != null;
    return TiraHorizontal(
      alto: _altoDeTarjeta(context, estilo, lado: _lado, lineas: extra ? 2 : 1),
      centroDeFlechas: _margenTarjeta + _lado / 2,
      itemCount: artistas.length,
      itemBuilder: (context, i) {
        final a = artistas[i];
        return RegionContextual(
          opciones: () => accionesContextualesDeArtista(
            context,
            artist: a,
            onPlay: onPlayArtist != null ? () => onPlayArtist!(a) : null,
            onAbrir: () => onAbrir(a),
          ),
          child: _TarjetaConPlayFlotante(
            ancho: _lado,
            radio: _lado,
            onTap: () => onAbrir(a),
            onPlay: onPlayArtist != null ? () => onPlayArtist!(a) : null,
            centrada: true,
            imagen: ArtImage(url: a.art, size: _lado, radius: _lado / 2),
            textos: [
              Text(
                a.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: estilo,
              ),
              if (subtituloDe != null)
                Text(
                  subtituloDe!(a) ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: estilo.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class TiraDeAlbumes extends StatelessWidget {
  const TiraDeAlbumes({
    super.key,
    required this.albumes,
    required this.onAbrir,
    this.subtituloDe,
    this.onPlayAlbum,
    this.onAbrirArtista,
  });

  static const double _ladoTarjeta = 128;

  final List<Album> albumes;
  final void Function(Album) onAbrir;
  final String Function(Album)? subtituloDe;
  final void Function(Album)? onPlayAlbum;
  final void Function(Artist)? onAbrirArtista;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12);
    return TiraHorizontal(
      alto: _altoDeTarjeta(context, estilo, lado: _ladoTarjeta, lineas: 2),
      centroDeFlechas: _margenTarjeta + _ladoTarjeta / 2,
      itemCount: albumes.length,
      itemBuilder: (context, i) {
        final a = albumes[i];
        return RegionContextual(
          opciones: () => accionesContextualesDeAlbum(
            context,
            album: a,
            onPlay: onPlayAlbum != null ? () => onPlayAlbum!(a) : null,
            onAbrir: () => onAbrir(a),
            onAbrirArtista: onAbrirArtista != null && a.listaDeArtistas.isNotEmpty
                ? () => onAbrirArtista!(a.listaDeArtistas.first.comoArtista)
                : null,
          ),
          child: _TarjetaConPlayFlotante(
            ancho: _ladoTarjeta,
            radio: EstiloNeoFy.de(context).radio,
            onTap: () => onAbrir(a),
            onPlay: onPlayAlbum != null ? () => onPlayAlbum!(a) : null,
            imagen: ArtImage(url: a.art, size: _ladoTarjeta),
            textos: [
              Text(
                a.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: estilo.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                subtituloDe?.call(a) ?? a.artists,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: estilo.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class TiraDePlaylists extends StatelessWidget {
  const TiraDePlaylists({
    super.key,
    required this.playlists,
    required this.onAbrir,
    this.onPlayPlaylist,
  });

  static const double _ladoTarjeta = 128;

  final List<Playlist> playlists;
  final void Function(Playlist) onAbrir;
  final void Function(Playlist)? onPlayPlaylist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12);
    return TiraHorizontal(
      alto: _altoDeTarjeta(context, estilo, lado: _ladoTarjeta, lineas: 2),
      centroDeFlechas: _margenTarjeta + _ladoTarjeta / 2,
      itemCount: playlists.length,
      itemBuilder: (context, i) {
        final pl = playlists[i];
        return RegionContextual(
          opciones: () => accionesContextualesDePlaylist(
            context,
            playlist: pl,
            onPlay: onPlayPlaylist != null ? () => onPlayPlaylist!(pl) : null,
            onAbrir: () => onAbrir(pl),
          ),
          child: _TarjetaConPlayFlotante(
            ancho: _ladoTarjeta,
            radio: EstiloNeoFy.de(context).radio,
            onTap: () => onAbrir(pl),
            onPlay: onPlayPlaylist != null ? () => onPlayPlaylist!(pl) : null,
            imagen: ArtImage(url: pl.art, size: _ladoTarjeta),
            textos: [
              Text(
                pl.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: estilo.copyWith(fontWeight: FontWeight.w600),
              ),
              T(
                pl.owner.isEmpty ? 'Lista de reproducción' : pl.owner,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: estilo.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ChipInicio extends StatelessWidget {
  const _ChipInicio({
    required this.etiqueta,
    required this.seleccionado,
    required this.onTap,
  });

  final String etiqueta;
  final bool seleccionado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    return Material(
      color: seleccionado ? colores.primary : colores.surfaceContainerHigh,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: T(
            etiqueta,
            style: tema.textTheme.labelMedium?.copyWith(
              color: seleccionado ? colores.onPrimary : colores.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _GridAccesosRapidosExperimental extends StatelessWidget {
  const _GridAccesosRapidosExperimental({
    required this.pistas,
    required this.likes,
    required this.onPlay,
    required this.onQueue,
    this.onIrAlbum,
    this.onIrArtista,
  });

  final List<Track> pistas;
  final LikedStore likes;
  final ValueChanged<int> onPlay;
  final Future<void> Function(Track) onQueue;
  final void Function(Track)? onIrAlbum;
  final void Function(Artist)? onIrArtista;

  @override
  Widget build(BuildContext context) {
    const hueco = 8.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columnas = constraints.maxWidth >= 820 ? 4 : 2;
        final ancho =
            (constraints.maxWidth - hueco * (columnas - 1)) / columnas;
        return Wrap(
          spacing: hueco,
          runSpacing: hueco,
          children: [
            for (final (i, pista) in pistas.indexed)
              _TarjetaAccesoRapido(
                ancho: ancho,
                pista: pista,
                likes: likes,
                onPlay: () => onPlay(i),
                onQueue: () => unawaited(onQueue(pista)),
                onIrAlbum: onIrAlbum != null && pista.album.isNotEmpty
                    ? () => onIrAlbum!(pista)
                    : null,
                onIrArtista: onIrArtista != null &&
                        pista.listaDeArtistas.isNotEmpty
                    ? () => onIrArtista!(
                          pista.listaDeArtistas.first.comoArtista,
                        )
                    : null,
              ),
          ],
        );
      },
    );
  }
}

class _TarjetaAccesoRapido extends StatefulWidget {
  const _TarjetaAccesoRapido({
    required this.ancho,
    required this.pista,
    required this.likes,
    required this.onPlay,
    required this.onQueue,
    this.onIrAlbum,
    this.onIrArtista,
  });

  final double ancho;
  final Track pista;
  final LikedStore likes;
  final VoidCallback onPlay;
  final VoidCallback onQueue;
  final VoidCallback? onIrAlbum;
  final VoidCallback? onIrArtista;

  @override
  State<_TarjetaAccesoRapido> createState() => _TarjetaAccesoRapidoState();
}

class _TarjetaAccesoRapidoState extends State<_TarjetaAccesoRapido> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final sinAnimar =
        modoRendimiento.value || MediaQuery.disableAnimationsOf(context);
    return RegionContextual(
      opciones: () => accionesContextualesDePista(
        context,
        pista: widget.pista,
        likes: widget.likes,
        actions: TrackActions(
          onPlay: widget.onPlay,
          onQueue: widget.onQueue,
          onIrAlbum: widget.onIrAlbum,
          onIrArtista: widget.onIrArtista,
        ),
      ),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: SizedBox(
          width: widget.ancho,
          height: 52,
          child: Material(
            color: _hovered
                ? colores.surfaceContainerHighest
                : colores.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(6),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onPlay,
              borderRadius: BorderRadius.circular(6),
              child: Row(
                children: [
                  ArtImage(
                    url: widget.pista.artSmall,
                    urlGrande: widget.pista.artMedium,
                    size: 52,
                    radius: 0,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.pista.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tema.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                  ),
                  AnimatedOpacity(
                    opacity: _hovered ? 1 : 0,
                    duration: sinAnimar
                        ? Duration.zero
                        : const Duration(milliseconds: 120),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colores.primary,
                          shape: BoxShape.circle,
                        ),
                        child: SizedBox.square(
                          dimension: 32,
                          child: Icon(
                            Icons.play_arrow_rounded,
                            size: 20,
                            color: colores.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TarjetaConPlayFlotante extends StatefulWidget {
  const _TarjetaConPlayFlotante({
    required this.ancho,
    required this.radio,
    required this.imagen,
    required this.textos,
    required this.onTap,
    this.onPlay,
    this.centrada = false,
  });

  final double ancho;
  final double radio;
  final Widget imagen;
  final List<Widget> textos;
  final VoidCallback onTap;
  final VoidCallback? onPlay;
  final bool centrada;

  @override
  State<_TarjetaConPlayFlotante> createState() =>
      _TarjetaConPlayFlotanteState();
}

class _TarjetaConPlayFlotanteState extends State<_TarjetaConPlayFlotante> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final mostrarBoton = experimental && _hovered && widget.onPlay != null;
    final sinAnimar =
        modoRendimiento.value || MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Pulsable(
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(widget.radio),
          child: Padding(
            padding: const EdgeInsets.all(_margenTarjeta),
            child: SizedBox(
              width: widget.ancho,
              child: Column(
                crossAxisAlignment: widget.centrada
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    children: [
                      widget.imagen,
                      if (experimental && widget.onPlay != null)
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: AnimatedOpacity(
                            opacity: mostrarBoton ? 1 : 0,
                            duration: sinAnimar
                                ? Duration.zero
                                : const Duration(milliseconds: 140),
                            child: IgnorePointer(
                              ignoring: !mostrarBoton,
                              child: Material(
                                color: colores.primary,
                                shape: const CircleBorder(),
                                elevation: modoRendimiento.value ? 0 : 4,
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: widget.onPlay,
                                  customBorder: const CircleBorder(),
                                  child: SizedBox.square(
                                    dimension: 36,
                                    child: Icon(
                                      Icons.play_arrow_rounded,
                                      size: 22,
                                      color: colores.onPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: _huecoTarjeta),
                  ...widget.textos,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

