import 'package:flutter/foundation.dart';

import 'app_config.dart';
import 'auth.dart';
import 'carga_visible.dart';
import 'models.dart';
import 'spotify_api.dart';

class HomeStore extends ChangeNotifier {
  HomeStore({required this.api, required this.auth});

  final SpotifyApi api;
  final SpotifyAuth auth;

  List<Track> recientes = const [];
  List<Track> masEscuchadas = const [];
  List<Artist> artistas = const [];
  List<Album> novedades = const [];
  List<Track> paraTi = const [];

  bool _cargando = false;
  bool _cargado = false;
  bool _cargaIncompleta = false;
  int _revision = 0;
  bool _disposed = false;
  String? error;

  bool get cargando => _cargando;
  bool get cargado => _cargado;
  bool get cargaIncompleta => _cargaIncompleta;
  bool get vacio =>
      recientes.isEmpty && masEscuchadas.isEmpty && artistas.isEmpty;

  bool get puedeLeer =>
      auth.hasScope(kScopeTopRead) && auth.hasScope(kScopeRecentlyPlayed);

  Future<({T? valor, Object? error})> _intentarSeccion<T>(
    Future<T> Function() pedir,
  ) async {
    try {
      return (valor: await pedir(), error: null);
    } catch (e) {
      return (valor: null, error: e);
    }
  }

  /// Reducido solo necesita el historial. No marca el Inicio completo como
  /// cargado: al cambiar de diseño aún deben pedirse las demás secciones.
  Future<void> cargarRecientes({bool forzar = false}) async {
    if (_cargando || (!forzar && recientes.isNotEmpty) ||
        !auth.hasScope(kScopeRecentlyPlayed)) {
      return;
    }
    final rev = ++_revision;
    CargaVisible.empieza(this);
    final resultado = await _intentarSeccion(() => api.recentlyPlayed(limit: 20));
    CargaVisible.termina(this);
    if (_disposed || rev != _revision || resultado.valor == null) return;
    recientes = resultado.valor!;
    notifyListeners();
  }

  Future<void> cargar({bool forzar = false}) async {
    if (_cargando || (_cargado && !forzar && !_cargaIncompleta)) return;
    if (!puedeLeer) return;
    final rev = ++_revision;
    _cargando = true;
    error = null;
    CargaVisible.empieza(this);
    notifyListeners();
    try {
      // Spotify a veces contesta [] en short_term y sí rellena medium/long.
      final (rRecientes, rMasEscuchadas, rArtistas) = await (
        _intentarSeccion(() => api.recentlyPlayed(limit: 20)),
        _intentarSeccion(
          () => _topConRespaldo((r, n) => api.topTracks(timeRange: r, limit: n)),
        ),
        _intentarSeccion(
          () => _topConRespaldo((r, n) => api.topArtists(timeRange: r, limit: n)),
        ),
      ).wait;
      if (_disposed || rev != _revision) return;

      if (rRecientes.error == null) recientes = rRecientes.valor!;
      if (rMasEscuchadas.error == null) masEscuchadas = rMasEscuchadas.valor!;
      if (rArtistas.error == null) artistas = rArtistas.valor!;

      final primerError =
          rRecientes.error ?? rMasEscuchadas.error ?? rArtistas.error;

      if (primerError != null && vacio) {
        _cargado = false;
        _cargaIncompleta = false;
        error = '$primerError';
        return;
      }

      novedades = await _cargarNovedades();
      if (_disposed || rev != _revision) return;
      paraTi = await _armarParaTi();
      if (_disposed || rev != _revision) return;

      _cargado = true;
      _cargaIncompleta = primerError != null;
    } catch (e) {
      if (_disposed || rev != _revision) return;
      error = '$e';
    } finally {
      CargaVisible.termina(this);
      if (!_disposed && rev == _revision) {
        _cargando = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static const _rangosTop = ['short_term', 'medium_term', 'long_term'];

  Future<List<T>> _topConRespaldo<T>(
    Future<List<T>> Function(String rango, int limite) pedir,
  ) async {
    for (final rango in _rangosTop) {
      final lista = await pedir(rango, 20);
      if (lista.isNotEmpty) return lista;
    }
    return const [];
  }

  Future<List<Album>> _cargarNovedades() async {
    try {
      return await api.newReleases(limit: 20);
    } catch (_) {
      return const [];
    }
  }

  Future<List<Track>> _armarParaTi() async {
    if (artistas.isEmpty) return const [];
    final base = artistas.take(8).toList();
    final listas = await Future.wait([
      for (final a in base)
        api
            .artistTopTracks(a.id, discosDeRespaldo: 1)
            .catchError((_) => const <Track>[]),
    ]);

    final conocidas = {
      for (final t in recientes) t.uri,
      for (final t in masEscuchadas) t.uri,
    };
    final vistas = <String>{};
    final pool = <Track>[];
    for (final lista in listas) {
      for (final t in lista) {
        if (t.uri.isEmpty || conocidas.contains(t.uri)) continue;
        if (!vistas.add(t.uri)) continue;
        pool.add(t);
      }
    }
    pool.shuffle();
    return pool.take(30).toList();
  }
}
