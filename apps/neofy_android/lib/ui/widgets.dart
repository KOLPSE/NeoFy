import 'package:flutter/material.dart';

import '../core/web_api.dart';

/// Portada decodificada al tamaño en que se pinta (no a su resolucion original).
class Portada extends StatelessWidget {
  const Portada(this.url, {super.key, this.tam = 48, this.icono = Icons.music_note});
  final String? url;
  final double tam;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    final px = (tam * MediaQuery.devicePixelRatioOf(context)).round();
    final vacio = Container(
      width: tam,
      height: tam,
      color: const Color(0xFF2A2A2A),
      child: Icon(icono, size: tam * 0.5, color: Colors.white38),
    );
    if (url == null) return vacio;
    return Image.network(
      url!,
      width: tam,
      height: tam,
      cacheWidth: px,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => vacio,
    );
  }
}

IconData iconoDe(String tipo) => switch (tipo) {
  'track' => Icons.music_note,
  'album' => Icons.album,
  'artist' => Icons.person,
  _ => Icons.queue_music,
};

class FilaItem extends StatelessWidget {
  const FilaItem({super.key, required this.item, required this.alPulsar, this.alMantener, this.trailing});
  final Item item;
  final VoidCallback alPulsar;
  final VoidCallback? alMantener;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Portada(item.imagen, icono: iconoDe(item.tipo)),
    title: Text(item.nombre, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: item.subtitulo.isEmpty
        ? null
        : Text(item.subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: trailing,
    onTap: alPulsar,
    onLongPress: alMantener,
  );
}

/// Lista paginada: pide la pagina siguiente solo al acercarse al final y
/// construye las filas bajo demanda.
class ListaPaginada extends StatefulWidget {
  const ListaPaginada({super.key, required this.cargar, required this.fila, this.cabecera});
  final Future<Pagina> Function(int desde) cargar;
  final Widget Function(BuildContext, Item, List<Item> todos) fila;
  final Widget? cabecera;

  @override
  State<ListaPaginada> createState() => _ListaPaginadaState();
}

class _ListaPaginadaState extends State<ListaPaginada> {
  final List<Item> _items = [];
  bool _cargando = false;
  bool _hayMas = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _mas();
  }

  Future<void> _mas() async {
    if (_cargando || !_hayMas) return;
    setState(() => _cargando = true);
    try {
      final p = await widget.cargar(_items.length);
      if (!mounted) return;
      // Sin duplicados si la API devuelve paginas solapadas.
      final vistos = _items.map((i) => i.uri).toSet();
      setState(() {
        _items.addAll(p.items.where((i) => vistos.add(i.uri)));
        _hayMas = p.siguiente && p.items.isNotEmpty;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e; _hayMas = false; });
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final extra = widget.cabecera == null ? 0 : 1;
    if (_items.isEmpty && !_cargando && _error == null) {
      return Column(children: [?widget.cabecera, const Expanded(child: Center(child: Text('Nada que mostrar')))]);
    }
    return ListView.builder(
      itemCount: _items.length + extra + (_cargando || _error != null ? 1 : 0),
      itemBuilder: (context, i) {
        if (i < extra) return widget.cabecera!;
        final n = i - extra;
        if (n >= _items.length) {
          return _error != null
              ? ListTile(
                  title: Text('$_error', style: const TextStyle(color: Colors.redAccent)),
                  trailing: TextButton(
                    onPressed: () { setState(() { _error = null; _hayMas = true; }); _mas(); },
                    child: const Text('Reintentar'),
                  ),
                )
              : const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
        }
        if (n >= _items.length - 8) _mas();
        return widget.fila(context, _items[n], _items);
      },
    );
  }
}
