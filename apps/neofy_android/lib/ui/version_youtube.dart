import 'dart:async';

import 'package:flutter/material.dart';
import 'package:neofy_core/track_matcher.dart';

import '../core/idioma.dart';
import '../core/web_api.dart';
import '../core/youtube.dart';
import 'app.dart';
import 'tema.dart';
import 'widgets.dart';

/// Cambia a mano el audio de YouTube de una canción. La elección se recuerda y
/// suena al momento.
class PaginaVersionYouTube extends StatefulWidget {
  const PaginaVersionYouTube({super.key, required this.pista});
  final Item pista;

  @override
  State<PaginaVersionYouTube> createState() => _PaginaVersionYouTubeState();
}

class _PaginaVersionYouTubeState extends State<PaginaVersionYouTube> {
  late final _texto = TextEditingController(text: '${widget.pista.subtitulo} ${widget.pista.nombre}'.trim());
  late Future<List<InnertubeTrackCandidate>> _busqueda = _buscar();
  String? _actual;
  bool _manual = false;
  bool _guardando = false;

  AudioYouTube get _yt => ServiciosScope.de(context).youtube!;

  @override
  void initState() {
    super.initState();
    _yt.matcher.cache.elegida(widget.pista.uri).then((e) async {
      final previa = e ?? await _yt.matcher.cache.get(widget.pista.id);
      if (mounted) {
        setState(() {
          _actual = previa?.videoId;
          _manual = e != null;
        });
      }
    });
  }

  bool get _episodio => widget.pista.tipo == 'episode';
  late final _textoInicial = _texto.text;

  /// Episodios del mismo programa, los más parecidos primero.
  List<InnertubeTrackCandidate> _delPrograma = const [];

  Future<List<InnertubeTrackCandidate>> _buscar() async {
    final podcasts = _yt.matcher.podcasts;
    if (_episodio && podcasts != null && _delPrograma.isEmpty) {
      _delPrograma = await podcasts.opciones(pistaDe(widget.pista));
    }
    try {
      return await _yt.matcher.opciones(_texto.text, episodio: _episodio);
    } catch (_) {
      // Con los del programa ya se puede elegir.
      if (_delPrograma.isEmpty) rethrow;
      return const [];
    }
  }

  List<InnertubeTrackCandidate> get _programaVisible {
    final t = _texto.text.trim();
    if (t.isEmpty || t == _textoInicial) return _delPrograma.take(30).toList();
    final palabras = t.toLowerCase().split(RegExp(r'\s+'));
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

  Future<void> _elegir(InnertubeTrackCandidate? opcion) async {
    if (_guardando) return;
    setState(() => _guardando = true);
    final s = ServiciosScope.de(context);
    final navegador = Navigator.of(context);
    try {
      await s.youtube!.elegir(widget.pista, opcion);
      if (opcion != null) unawaited(s.motor.ponerDeYouTube(widget.pista.uri));
      if (mounted) navegador.pop();
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Elegir en YouTube'))),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargen, 4, kMargen, 8),
          child: TextField(
            controller: _texto,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => setState(() => _busqueda = _buscar()),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: tr('Buscar en YouTube'),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _busqueda,
            builder: (context, r) {
              if (r.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (r.hasError) return Aviso(tr('No se pudo buscar en YouTube. Vuelve a intentarlo.'));
              final programa = _programaVisible;
              final suyos = {for (final o in programa) o.videoId};
              final resto = [
                for (final o in r.data!)
                  if (!suyos.contains(o.videoId)) o,
              ];
              if (programa.isEmpty && resto.isEmpty) return Aviso(tr('Sin resultados. Prueba con otro título o canal.'));
              return ListView(
                children: [
                  for (final (titulo, lista) in [
                    ('Episodios de este pódcast', programa),
                    (programa.isEmpty ? '' : 'Otros resultados', resto),
                  ]) ...[
                    if (titulo.isNotEmpty && lista.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(kMargen, 12, kMargen, 4),
                        child: Text(tr(titulo), style: Theme.of(context).textTheme.titleSmall),
                      ),
                    for (final o in lista)
                      ListTile(
                      enabled: !_guardando,
                      selected: o.videoId == _actual,
                      leading: Icon(
                        o.videoId == _actual ? Icons.check_circle_rounded : Icons.play_circle_outline_rounded,
                      ),
                      title: Text(o.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        [o.autor, o.album].where((t) => t.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: o.durationMs == null ? null : Text(formatoTiempo(o.durationMs!)),
                      onTap: () => _elegir(o),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        if (_manual)
          SafeArea(
            top: false,
            child: TextButton(
              onPressed: _guardando ? null : () => _elegir(null),
              child: Text(tr('Volver a automático')),
            ),
          ),
      ],
    ),
  );
}
