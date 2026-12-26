import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
        !scope.player.enModoFallback ||
        t.id.isEmpty ||
        t.uri.isEmpty ||
        t.isLocal ||
        TrackCatalog.esMarcador(t)) {
      return null;
    }
    return scope;
  }

  @override
  bool updateShouldNotify(VersionesAudio oldWidget) =>
      player != oldWidget.player || matcher != oldWidget.matcher;

  Future<void> mostrar(BuildContext context, Track pista) async {
    final reproducir = await showDialog<bool>(
      context: context,
      builder: (_) => _Selector(pista: pista, versiones: this),
    );
    if (reproducir == true && pista.isEpisode && player.enModoFallback) {
      await player.playEpisodio(pista);
    }
  }
}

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

  @override
  void initState() {
    super.initState();
    unawaited(_leerActual());
    unawaited(_buscar());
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
    await v.player.descargas?.cargar();
    final actual =
        elegida ??
        (t.isEpisode
            ? null
            : v.player.descargas?.de(t.id)?.match ??
                  await v.matcher.cache.get(t.id));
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
      final opciones = await widget.versiones.matcher.opciones(_texto.text);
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
    if (_guardando || !widget.versiones.player.enModoFallback) return;
    final t = widget.pista;
    final v = widget.versiones;
    setState(() => _guardando = true);
    try {
      await v.player.descargas?.cargar();
      if (!mounted) return;
      final anterior = v.player.descargas?.de(t.id);
      if (!t.isEpisode &&
          anterior != null &&
          anterior.match.videoId != opcion?.videoId) {
        final aceptar = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const T('¿Cambiar la versión descargada?'),
            content: const T(
              'Se quitará la copia de esta canción de todas las listas de este equipo. Vuelve a descargarla para guardar la nueva versión.',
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
      if (!v.player.enModoFallback) return;
      await v.cambiar(t, opcion);
      if (mounted) Navigator.pop(context, opcion != null);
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
                    trailing: _manual && t.isEpisode
                        ? IconButton(
                            icon: const Icon(Icons.play_arrow),
                            tooltip: textoFijoVisible(context, 'Reproducir'),
                            onPressed: _guardando
                                ? null
                                : () => Navigator.pop(context, true),
                          )
                        : null,
                  ),
                const SizedBox(height: 6),
                if (_guardando || _cargando) const LinearProgressIndicator(),
                if (_error != null)
                  T(_error!, style: TextStyle(color: tema.colorScheme.error)),
                Expanded(
                  child: !_cargando && _resultados.isEmpty && _error == null
                      ? const Center(
                          child: T(
                            'Sin resultados. Prueba con otro título o canal.',
                          ),
                        )
                      : ListView.builder(
                          itemCount: _resultados.length,
                          itemBuilder: (context, i) {
                            final c = _resultados[i];
                            final actual = c.videoId == _actual?.videoId;
                            return ListTile(
                              key: ValueKey('version-${c.videoId}'),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              enabled: !_guardando,
                              selected: actual,
                              leading: Icon(
                                actual
                                    ? Icons.check_circle
                                    : Icons.play_circle_outline,
                              ),
                              title: Text(
                                c.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                [
                                  c.autor,
                                  c.album,
                                ].where((s) => s.isNotEmpty).join(' · '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Text(
                                c.durationMs == null
                                    ? '—'
                                    : formatMs(c.durationMs!),
                              ),
                              onTap: () => _elegir(c),
                            );
                          },
                        ),
                ),
                if (_manual)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _guardando ? null : () => _elegir(null),
                      child: T(
                        t.isEpisode
                            ? 'Olvidar elección'
                            : 'Volver a automático',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
