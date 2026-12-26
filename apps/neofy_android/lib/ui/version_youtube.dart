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

  Future<List<InnertubeTrackCandidate>> _buscar() => _yt.matcher.opciones(_texto.text);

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
      if (opcion != null) await s.motor.libre?.cambiada(widget.pista.uri);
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
              final opciones = r.data!;
              if (opciones.isEmpty) return Aviso(tr('Sin resultados. Prueba con otro título o canal.'));
              return ListView(
                children: [
                  for (final o in opciones)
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
