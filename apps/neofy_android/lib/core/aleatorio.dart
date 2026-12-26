import 'dart:math';

import 'web_api.dart';

/// Aleatorio inteligente, con la receta de escritorio: 40 canciones, seis de
/// cada diez conocidas (tus «Me gusta» y lo que mas escuchas) y el resto de tus
/// artistas pero sin guardar. Lo recien escuchado se deja fuera.
Future<List<String>> mezclaInteligente(WebApi api, {String? actual, Random? azar}) async {
  final rand = azar ?? Random();
  Future<List<Item>> o(Future<List<Item>> f) => f.catchError((_) => const <Item>[]);

  final (recientes, top, artistas, primera) = await (
    o(api.recientes()),
    o(api.masEscuchadas()),
    o(api.misArtistasTop()),
    api.meGustan(0).then<Pagina?>((p) => p, onError: (_) => null),
  ).wait;
  final fuera = {for (final t in recientes.take(20)) t.uri, ?actual};

  final guardadas = [...?primera?.items];
  final total = primera?.total ?? 0;
  if (total > 50) {
    // Tres ventanas repartidas por toda la coleccion, no solo lo ultimo.
    final tope = total - 50;
    final tramos = [for (var i = 0; i < 3; i++) (tope * i ~/ 3) + rand.nextInt(tope ~/ 3 + 1)];
    guardadas.clear();
    for (final l in await Future.wait([for (final d in tramos) o(api.meGustan(d).then((p) => p.items))])) {
      guardadas.addAll(l);
    }
  }
  final conocidas = {
    for (final t in [...guardadas, ...top.take(10)])
      if (!fuera.contains(t.uri)) t.uri,
  };
  final nuevas = <String>{
    for (final l in await Future.wait([for (final a in artistas.take(8)) o(api.popularesDe(a.id, discos: 1))]))
      for (final t in l)
        if (!fuera.contains(t.uri) && !conocidas.contains(t.uri)) t.uri,
  };
  return repartir(conocidas.toList()..shuffle(rand), nuevas.toList()..shuffle(rand), actual: actual);
}

/// Intercala tres conocidas y dos nuevas. Si falta de un lado, completa el otro.
List<String> repartir(List<String> conocidas, List<String> nuevas, {String? actual, int total = 40}) {
  var c = total * 6 ~/ 10;
  var n = total - c;
  if (nuevas.length < n) {
    n = nuevas.length;
    c = min(total - n, conocidas.length);
  } else if (conocidas.length < c) {
    c = conocidas.length;
    n = min(total - c, nuevas.length);
  }
  final salida = [?actual];
  for (var i = 0, j = 0; i < c || j < n;) {
    for (var k = 0; k < 3 && i < c; k++) {
      salida.add(conocidas[i++]);
    }
    for (var k = 0; k < 2 && j < n; k++) {
      salida.add(nuevas[j++]);
    }
  }
  return salida;
}
