import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/descargas_free.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/track_catalog.dart';
import '../core/track_matcher.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'now_playing_bar.dart' show formatMs;
import 'texto_traducido.dart';

Future<void> copiarRuta(BuildContext context, String ruta) async {
  final avisos = ScaffoldMessenger.maybeOf(context);
  try {
    await Clipboard.setData(ClipboardData(text: ruta));
    if (avisos?.mounted ?? false) {
      avisos!.showSnackBar(const SnackBar(content: T('Ruta copiada')));
    }
  } catch (_) {
    if (avisos?.mounted ?? false) {
      avisos!.showSnackBar(
        const SnackBar(content: T('No se pudo copiar la ruta.')),
      );
    }
  }
}

/// Comparte el selector entre las filas, los menús contextuales y los episodios.
class VersionesAudio extends InheritedWidget {
  const VersionesAudio({
    super.key,
    required this.player,
    required this.matcher,
    required this.cambiar,
    required super.child,
  });

  final PlayerController player;
  final TrackMatcher matcher;
  final Future<void> Function(Track, InnertubeTrackCandidate?) cambiar;

  static VersionesAudio? de(BuildContext context, Track t) {
    final scope = context.getInheritedWidgetOfExactType<VersionesAudio>();
    if (scope == null ||
        !scope.disponible(t) ||
        t.id.isEmpty ||
        t.uri.isEmpty ||
        t.isLocal ||
        TrackCatalog.esMarcador(t)) {
      return null;
    }
    return scope;
  }

  /// Los episodios se pueden elegir también con Premium: suenan desde YouTube
  /// cuando Spotify no los deja oír aquí.
  bool disponible(Track t) =>
      player.enModoFallback || (t.isEpisode && player.puedeUsarYouTube);

  @override
  bool updateShouldNotify(VersionesAudio oldWidget) =>
      player != oldWidget.player || matcher != oldWidget.matcher;

  Future<void> mostrar(BuildContext context, Track pista) async {
    final que = await showDialog<_Eleccion>(
      context: context,
      builder: (_) => _Selector(pista: pista, versiones: this),
    );
    if (que == null || !pista.isEpisode) return;
    // Si era el que estaba puesto, [cambiar] ya lo ha vuelto a abrir.
    if (player.usaMotorYouTube && player.state.track?.uri == pista.uri) {
      if (que == _Eleccion.reproducir && !player.state.isPlaying) {
        await player.togglePlay();
      }
      return;
    }
    final programa = player.api.fichas.conocida(pista.uri)?.programa.id ?? '';
    await player.playEpisodio(
      pista,
      programaUri: programa.isEmpty ? null : 'spotify:show:$programa',
      bloqueado: true,
    );
  }
}

enum _Eleccion { cambiada, reproducir }

class _Selector extends StatefulWidget {
  const _Selector({required this.pista, required this.versiones});
  final Track pista;
  final VersionesAudio versiones;

  @override
  State<_Selector> createState() => _SelectorState();
}

class _SelectorState extends State<_Selector> {
  late final _texto = TextEditingController(
    text: '${widget.pista.artists} ${widget.pista.name}'.trim(),
  );
  int _revision = 0;
  bool _cargando = true;
  bool _guardando = false;
  String? _error;
  MatchEntry? _actual;
  bool _manual = false;
  List<InnertubeTrackCandidate> _resultados = const [];

  /// Episodios del mismo programa, los más parecidos primero.
  List<InnertubeTrackCandidate> _delPrograma = const [];
  late final String _textoInicial = _texto.text;

  DescargasFree? get _descargas => widget.pista.isEpisode
      ? widget.versiones.player.descargasDeEpisodios
      : widget.versiones.player.descargas;

  @override
  void initState() {
    super.initState();
    unawaited(_leerActual());
    unawaited(_leerPrograma());
    unawaited(_buscar());
  }

  Future<void> _leerPrograma() async {
    final podcasts = widget.versiones.matcher.podcasts;
    if (!widget.pista.isEpisode || podcasts == null) return;
    final lista = await podcasts.opciones(widget.pista);
    if (mounted) setState(() => _delPrograma = lista);
  }

  /// Al escribir otro título, del programa solo quedan los que lo llevan.
  List<InnertubeTrackCandidate> get _programaVisible {
    final texto = _texto.text.trim();
    if (texto.isEmpty || texto == _textoInicial) {
      return _delPrograma.take(30).toList();
    }
    final palabras = texto.toLowerCase().split(RegExp(r'\s+'));
    return [
      for (final c in _delPrograma)
        if (palabras.every(c.title.toLowerCase().contains)) c,
    ].take(30).toList();
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _leerActual() async {
    final v = widget.versiones;
    final t = widget.pista;
    final elegida = await v.matcher.cache.elegida(t.uri);
    await _descargas?.cargar();
    final actual =
        elegida ??
        _descargas?.de(t.id)?.match ??
        await v.matcher.cache.get(t.id);
    if (!mounted) return;
    setState(() {
      _manual = elegida != null;
      _actual = actual;
    });
  }

  Future<void> _buscar() async {
    final revision = ++_revision;
    setState(() {
      _cargando = true;
      _error = null;
      _resultados = const [];
    });
    try {
      final opciones = await widget.versiones.matcher.opciones(
        _texto.text,
        episodio: widget.pista.isEpisode,
      );
      if (!mounted || revision != _revision) return;
      setState(() => _resultados = opciones);
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(
        () => _error = 'No se pudo buscar en YouTube. Vuelve a intentarlo.',
      );
    } finally {
      if (mounted && revision == _revision) setState(() => _cargando = false);
    }
  }

  Future<void> _elegir(InnertubeTrackCandidate? opcion) async {
    if (_guardando || !widget.versiones.disponible(widget.pista)) return;
    final t = widget.pista;
    final v = widget.versiones;
    setState(() => _guardando = true);
    try {
      await _descargas?.cargar();
      if (!mounted) return;
      final anterior = _descargas?.de(t.id);
      if (anterior != null &&
          anterior.match.videoId != opcion?.videoId) {
        final aceptar = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const T('¿Cambiar la versión descargada?'),
            content: T(
              t.isEpisode
                  ? 'Se quitará el episodio descargado de este equipo. Vuelve a descargarlo para guardar la nueva versión.'
                  : 'Se quitará la copia de esta canción de todas las listas de este equipo. Vuelve a descargarla para guardar la nueva versión.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const T('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const T('Cambiar versión'),
              ),
            ],
          ),
        );
        if (aceptar != true || !mounted) return;
      }
      if (!v.disponible(t)) return;
      await v.cambiar(t, opcion);
      if (mounted) {
        Navigator.pop(context, opcion == null ? null : _Eleccion.cambiada);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo guardar la elección.');
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.pista;
    final tema = Theme.of(context);
    return PopScope(
      canPop: !_guardando,
      child: Dialog(
        insetPadding: const EdgeInsets.all(20),
        child: SizedBox(
          width: 540,
          height: 550,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: T(
                        'Elegir en YouTube',
                        style: tema.textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      onPressed: _guardando
                          ? null
                          : () => Navigator.pop(context),
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(
                  [
                    t.name,
                    t.artists,
                    if (t.durationMs > 0) formatMs(t.durationMs),
                  ].where((s) => s.isNotEmpty).join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _texto,
                  enabled: !_guardando,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _buscar(),
                  decoration: InputDecoration(
                    hintText: textoFijoVisible(context, 'Buscar en YouTube'),
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: textoFijoVisible(context, 'Buscar'),
                      onPressed: _guardando ? null : _buscar,
                      icon: const Icon(Icons.arrow_forward),
                    ),
                  ),
                ),
                if (_actual case final actual?)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      _manual
                          ? Icons.push_pin_outlined
                          : Icons.check_circle_outline,
                    ),
                    title: T(_manual ? 'Tu elección' : 'Versión actual'),
                    subtitle: Text(
                      [
                        actual.title,
                        actual.channel,
                        if (actual.durationMs != null)
                          formatMs(actual.durationMs!),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: t.isEpisode
                        ? IconButton(
                            icon: const Icon(Icons.play_arrow),
                            tooltip: textoFijoVisible(context, 'Reproducir'),
                            onPressed: _guardando
                                ? null
                                : () => Navigator.pop(
                                    context,
                                    _Eleccion.reproducir,
                                  ),
                          )
                        : null,
                  ),
                const SizedBox(height: 6),
                if (_guardando || _cargando) const LinearProgressIndicator(),
                if (_error != null)
                  T(_error!, style: TextStyle(color: tema.colorScheme.error)),
                Expanded(child: _lista(tema)),
                if (_manual)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _guardando ? null : () => _elegir(null),
                      child: const T('Volver a automático'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _lista(ThemeData tema) {
    final programa = _programaVisible;
    final suyos = {for (final c in programa) c.videoId};
    final resto = [
      for (final c in _resultados)
        if (!suyos.contains(c.videoId)) c,
    ];
    if (programa.isEmpty && resto.isEmpty) {
      return _cargando || _error != null
          ? const SizedBox.shrink()
          : const Center(
              child: T('Sin resultados. Prueba con otro título o canal.'),
            );
    }
    final filas = <Object>[
      if (programa.isNotEmpty) 'Episodios de este pódcast',
      ...programa,
      if (programa.isNotEmpty && resto.isNotEmpty) 'Otros resultados',
      ...resto,
    ];
    return ListView.builder(
      itemCount: filas.length,
      itemBuilder: (context, i) => switch (filas[i]) {
        final String titulo => Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
          child: T(titulo, style: tema.textTheme.titleSmall),
        ),
        final InnertubeTrackCandidate c => _opcion(c),
        _ => const SizedBox.shrink(),
      },
    );
  }

  Widget _opcion(InnertubeTrackCandidate c) {
    final actual = c.videoId == _actual?.videoId;
    return ListTile(
      key: ValueKey('version-${c.videoId}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      enabled: !_guardando,
      selected: actual,
      leading: Icon(actual ? Icons.check_circle : Icons.play_circle_outline),
      title: Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [c.autor, c.album].where((s) => s.isNotEmpty).join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(c.durationMs == null ? '—' : formatMs(c.durationMs!)),
      onTap: () => _elegir(c),
    );
  }
}
