import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/artistas_favoritos_store.dart';
import '../core/followed_playlists_store.dart';
import '../core/idiomas_spotify.dart';
import '../core/liked_store.dart';
import '../core/metadata_sidecar.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/settings.dart';
import '../core/spotify_api.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'artist_favorite_button.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'home_screen.dart';
import 'menu_contextual.dart';
import 'playlist_follow_button.dart';
import 'podcasts_inicio.dart';
import 'controles_neofy.dart';
import 'texto_traducido.dart';
import 'track_tile.dart';

enum SearchFilter {
  todo('Todo'),
  artistas('Artistas'),
  canciones('Canciones'),
  albumes('Álbumes'),
  playlists('Playlists'),
  podcasts('Pódcasts'),
  masEscuchadas('Más escuchadas');

  const SearchFilter(this.label);
  final String label;
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.api,
    required this.player,
    required this.playlists,
    required this.likes,
    required this.followed,
    required this.favoritos,
    required this.sidecar,
    required this.localeEfectivo,
    this.settings,
    this.onAbrirPlaylist,
    this.onAbrirArtista,
    this.onAbrirAlbum,
    this.onAbrirAlbumDePista,
    this.onCambioSeguimiento,
    this.autofocus = true,
    this.busquedaGlobal,
    this.filtroInicial,
    this.onAbrirPodcast,
  });

  final SpotifyApi api;
  final PlayerController player;
  final List<Playlist> playlists;
  final LikedStore likes;
  final FollowedPlaylistsStore followed;
  final ArtistasFavoritosStore favoritos;

  /// De aquí salen los "éxitos del idioma" que se muestran con la caja
  /// vacía: la Web API en modo desarrollo no sirve las editoriales, así
  /// que el Top 50 del país se lee por librespot.
  final MetadataSidecar sidecar;

  /// Locale vigente (`es_ES`…); decide el Top 50 del país. Se compara en
  /// cada build para recargar la lista si el usuario cambia de idioma.
  final String localeEfectivo;
  final Settings? settings;

  final void Function(Playlist)? onAbrirPlaylist;
  final void Function(Artist)? onAbrirArtista;
  final void Function(Album)? onAbrirAlbum;
  final void Function(Track)? onAbrirAlbumDePista;
  final void Function(Playlist, bool)? onCambioSeguimiento;
  final bool autofocus;
  final TextEditingController? busquedaGlobal;
  final SearchFilter? filtroInicial;
  final ValueChanged<Podcast>? onAbrirPodcast;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final List<Track> _tracks = [];
  final List<Playlist> _playlists = [];
  final List<Artist> _artistas = [];
  final List<Album> _albumes = [];
  final List<Podcast> _podcasts = [];

  // La pantalla abre en "Más escuchadas": con la caja vacía enseña el
  // Top 50 del idioma, y al escribir salta sola a "Todo".
  SearchFilter _filter = SearchFilter.masEscuchadas;
  Timer? _debounce;
  String _query = '';
  bool _loading = false;
  bool _hasMore = false;
  String? _error;
  int _offset = 0;
  int _searchId = 0;

  List<Track>? _top50;
  String? _errorTop50;
  bool _cargandoTop50 = false;
  String _localeDelTop50 = '';

  @override
  void initState() {
    super.initState();
    _filter = widget.filtroInicial ?? SearchFilter.masEscuchadas;
    widget.busquedaGlobal?.addListener(_alCambiarBusquedaGlobal);
    widget.sidecar.addListener(_alCambiarSidecar);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.busquedaGlobal?.text.isNotEmpty ?? false) {
        _alCambiarBusquedaGlobal();
      }
      if (!_soloPodcasts) unawaited(_asegurarTop50());
    });
  }

  @override
  void didUpdateWidget(covariant SearchScreen viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.busquedaGlobal != widget.busquedaGlobal) {
      viejo.busquedaGlobal?.removeListener(_alCambiarBusquedaGlobal);
      widget.busquedaGlobal?.addListener(_alCambiarBusquedaGlobal);
    }
    if (viejo.sidecar != widget.sidecar) {
      viejo.sidecar.removeListener(_alCambiarSidecar);
      widget.sidecar.addListener(_alCambiarSidecar);
    }
    if (viejo.localeEfectivo != widget.localeEfectivo &&
        widget.localeEfectivo != _localeDelTop50) {
      _top50 = null;
      _asegurarTop50();
    }
  }

  @override
  void dispose() {
    widget.busquedaGlobal?.removeListener(_alCambiarBusquedaGlobal);
    widget.sidecar.removeListener(_alCambiarSidecar);
    _debounce?.cancel();
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// La sección Pódcasts usa esta misma pantalla, sin los demás filtros.
  bool get _soloPodcasts => widget.filtroInicial == SearchFilter.podcasts;
  final _claveCampo = GlobalKey();

  void _alCambiarSidecar() {
    // El sidecar se arranca en paralelo al login; cuando queda listo ya
    // se pueden pedir los éxitos.
    if (!widget.sidecar.ready || !mounted || _soloPodcasts) return;
    // Un Top 50 vacío vino del respaldo de la API: con el sidecar se reintenta.
    if (_top50 != null && _top50!.isEmpty) _top50 = null;
    if (_top50 == null) _asegurarTop50();
  }

  void _reiniciarResultados() {
    _searchId++;
    _loading = false;
    _tracks.clear();
    _playlists.clear();
    _artistas.clear();
    _albumes.clear();
    _podcasts.clear();
    _offset = 0;
    _hasMore = _query.isNotEmpty;
    _error = null;
  }

  void _alCambiarBusquedaGlobal() => _onChanged(widget.busquedaGlobal!.text);

  void _onChanged(String value) {
    final q = value.trim();
    if (q == _query) return;
    // Al escribir se busca en todo; al vaciar la caja vuelve el Top 50.
    final filtro = q.isEmpty
        ? widget.filtroInicial ?? SearchFilter.masEscuchadas
        : (_filter == SearchFilter.masEscuchadas && _query.isEmpty
              ? SearchFilter.todo
              : _filter);
    _debounce?.cancel();
    setState(() {
      _query = q;
      _filter = filtro;
      _reiniciarResultados();
    });
    if (q.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(_search());
    });
  }

  Future<void> _asegurarTop50() async {
    if (!mounted || _top50 != null || _cargandoTop50) return;
    setState(() {
      _cargandoTop50 = true;
      _errorTop50 = null;
    });
    final locale = widget.localeEfectivo;
    final conSidecar = widget.sidecar.puedeUsarse;
    // Free no arranca el sidecar de metadatos: el Top 50 sale de la API
    // (Pathfinder lo lee también sin cuenta).
    Future<ApiPage<Track>> pedir(String id) => conSidecar
        ? widget.sidecar.playlistItems(id, limit: 50)
        : widget.api.playlistItems(id, limit: 50);
    try {
      if (conSidecar && !await widget.sidecar.asegurarListo()) {
        if (mounted) setState(() => _cargandoTop50 = false);
        return;
      }
      ApiPage<Track> pagina;
      try {
        pagina = await pedir(playlistTop50ParaLocale(locale));
      } catch (_) {
        // Si la editorial del país falla (id retirado, región sin lista),
        // queda el global.
        pagina = await pedir(kTop50Global);
      }
      if (!mounted) return;
      setState(() {
        _top50 = pagina.items;
        _localeDelTop50 = locale;
      });
    } catch (e) {
      if (!mounted) return;
      // Sin sidecar un fallo no es accionable para la persona: se queda la
      // pantalla de búsqueda normal en vez de un error técnico.
      if (conSidecar) {
        setState(() => _errorTop50 = '$e');
      } else {
        setState(() {
          _top50 = const [];
          _localeDelTop50 = locale;
        });
      }
    } finally {
      if (mounted) setState(() => _cargandoTop50 = false);
    }
  }

  void _cambiarFiltro(SearchFilter nuevo) {
    if (_filter == nuevo) return;
    _debounce?.cancel();
    setState(() {
      _filter = nuevo;
      _reiniciarResultados();
    });
    if (_query.isNotEmpty) {
      unawaited(_search());
    }
  }

  void _seleccionarBusquedaReciente(String texto) {
    final g = widget.busquedaGlobal;
    if (g != null) {
      g.text = texto;
      g.selection = TextSelection.collapsed(offset: texto.length);
    } else {
      _controller.text = texto;
      _controller.selection = TextSelection.collapsed(offset: texto.length);
      _onChanged(texto);
    }
  }

  void _registrarHistorialActual() {
    if (!mounted || !EstiloNeoFy.de(context).esExperimental) return;
    final q = _query.trim();
    if (q.length >= 2) {
      unawaited(widget.settings?.registrarBusquedaReciente(q));
    }
  }

  Future<void> _search() async {
    if (_loading || _query.isEmpty) return;
    final experimental = EstiloNeoFy.de(context).esExperimental;
    setState(() => _loading = true);
    final currentId = ++_searchId;

    final List<String> types;
    switch (_filter) {
      case SearchFilter.todo:
        if (experimental) {
          types = widget.onAbrirPodcast == null
              ? const ['artist', 'track', 'album', 'playlist']
              : const ['artist', 'track', 'album', 'playlist', 'show'];
        } else {
          types = widget.onAbrirPodcast == null
              ? const ['artist', 'track', 'playlist']
              : const ['artist', 'track', 'playlist', 'show'];
        }
      case SearchFilter.artistas:
        types = const ['artist'];
      case SearchFilter.canciones:
      case SearchFilter.masEscuchadas:
        types = const ['track'];
      case SearchFilter.albumes:
        types = const ['album'];
      case SearchFilter.playlists:
        types = const ['playlist'];
      case SearchFilter.podcasts:
        types = const ['show'];
    }

    try {
      final res = await widget.api.search(
        _query,
        types: types,
        limit: 10,
        offset: _offset,
      );
      if (!mounted || currentId != _searchId) return;

      final primerLote = _offset == 0;
      setState(() {
        switch (_filter) {
          case SearchFilter.todo:
            _artistas.addAll(res.artists.items);
            _tracks.addAll(res.tracks.items);
            _albumes.addAll(res.albums.items);
            _playlists.addAll(res.playlists.items);
            _podcasts.addAll(res.podcasts.items);
            _offset += max(
              max(res.artists.rawCount, res.tracks.rawCount),
              max(
                max(res.playlists.rawCount, res.podcasts.rawCount),
                res.albums.rawCount,
              ),
            );
            _hasMore =
                res.artists.hasMore ||
                res.tracks.hasMore ||
                res.albums.hasMore ||
                res.playlists.hasMore ||
                res.podcasts.hasMore;
          case SearchFilter.artistas:
            _artistas.addAll(res.artists.items);
            _offset += res.artists.rawCount;
            _hasMore = res.artists.hasMore;
          case SearchFilter.canciones:
            _tracks.addAll(res.tracks.items);
            _offset += res.tracks.rawCount;
            _hasMore = res.tracks.hasMore;
          case SearchFilter.albumes:
            _albumes.addAll(res.albums.items);
            _offset += res.albums.rawCount;
            _hasMore = res.albums.hasMore;
          case SearchFilter.playlists:
            _playlists.addAll(res.playlists.items);
            _offset += res.playlists.rawCount;
            _hasMore = res.playlists.hasMore;
          case SearchFilter.podcasts:
            _podcasts.addAll(res.podcasts.items);
            _offset += res.podcasts.rawCount;
            _hasMore = res.podcasts.hasMore;
          case SearchFilter.masEscuchadas:
            _tracks.addAll(res.tracks.items);
            // Pathfinder no da popularidad (todo 0): se respeta el orden de
            // Spotify en vez de reordenar al azar.
            if (_tracks.any((t) => t.popularity > 0)) {
              _tracks.sort((a, b) => b.popularity.compareTo(a.popularity));
            }
            _offset += res.tracks.rawCount;
            _hasMore = res.tracks.hasMore;
        }
        _error = null;
      });
      if (experimental && primerLote && !_vacio) {
        _registrarHistorialActual();
      }
    } catch (e) {
      if (mounted && currentId == _searchId) {
        setState(() => _error = '$e');
      }
    } finally {
      if (mounted && currentId == _searchId) {
        setState(() => _loading = false);
      }
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    unawaited(() async {
      final t = await traducirTexto(context, message);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t), duration: const Duration(seconds: 2)),
      );
    }());
  }

  Future<void> _addToPlaylist(Track track) async {
    final pl = await pickPlaylist(context, widget.playlists);
    if (pl == null) return;
    try {
      await widget.api.addToPlaylist(pl.id, [track.uri]);
      _toast('Añadida a ${pl.name}');
    } catch (e) {
      _toast('No se pudo añadir: $e');
    }
  }

  bool get _vacio =>
      _tracks.isEmpty &&
      _playlists.isEmpty &&
      _artistas.isEmpty &&
      _albumes.isEmpty &&
      _podcasts.isEmpty;

  int _calcularTotalItems() {
    final boton = _hasMore ? 1 : 0;
    switch (_filter) {
      case SearchFilter.canciones:
      case SearchFilter.masEscuchadas:
        return _tracks.length + boton;
      case SearchFilter.albumes:
        return _albumes.length + boton;
      case SearchFilter.playlists:
        return _playlists.length + boton;
      case SearchFilter.artistas:
        return _artistas.length + boton;
      case SearchFilter.podcasts:
        return _podcasts.length + boton;
      case SearchFilter.todo:
        final headAr = _artistas.isNotEmpty ? 1 : 0;
        final headPl = _playlists.isNotEmpty ? 1 : 0;
        final headTr = _tracks.isNotEmpty ? 1 : 0;
        return headAr +
            _artistas.length +
            headPl +
            _playlists.length +
            headTr +
            _tracks.length +
            (_podcasts.isEmpty ? 0 : _podcasts.length + 1) +
            boton;
    }
  }

  Widget _construirItem(BuildContext context, int i, String? currentUri) {
    switch (_filter) {
      case SearchFilter.canciones:
        if (i >= _tracks.length) return _botonCargarMas();
        return _tileTrack(_tracks[i], i, currentUri);
      case SearchFilter.masEscuchadas:
        if (i >= _tracks.length) return _botonCargarMas();
        return _tileTrack(_tracks[i], i, currentUri, orden: i + 1);
      case SearchFilter.albumes:
        if (i >= _albumes.length) return _botonCargarMas();
        return _tileAlbum(_albumes[i]);
      case SearchFilter.playlists:
        if (i >= _playlists.length) return _botonCargarMas();
        return _tilePlaylist(_playlists[i]);
      case SearchFilter.artistas:
        if (i >= _artistas.length) return _botonCargarMas();
        return _tileArtista(_artistas[i]);
      case SearchFilter.podcasts:
        if (i >= _podcasts.length) return _botonCargarMas();
        return _tilePodcast(_podcasts[i]);
      case SearchFilter.todo:
        return _construirItemTodo(context, i, currentUri);
    }
  }

  Widget _construirItemTodo(BuildContext context, int i, String? currentUri) {
    var idx = i;
    if (_artistas.isNotEmpty) {
      if (idx == 0) return const _HeaderSeccion('Artistas');
      idx -= 1;
      if (idx < _artistas.length) {
        return _tileArtista(_artistas[idx]);
      }
      idx -= _artistas.length;
    }

    if (_playlists.isNotEmpty) {
      if (idx == 0) return const _HeaderSeccion('Playlists');
      idx -= 1;
      if (idx < _playlists.length) {
        return _tilePlaylist(_playlists[idx]);
      }
      idx -= _playlists.length;
    }

    if (_tracks.isNotEmpty) {
      if (idx == 0) return const _HeaderSeccion('Canciones');
      idx -= 1;
      if (idx < _tracks.length) {
        return _tileTrack(_tracks[idx], idx, currentUri);
      }
      idx -= _tracks.length;
    }

    if (_podcasts.isNotEmpty) {
      if (idx == 0) return const _HeaderSeccion('Pódcasts');
      if (idx <= _podcasts.length) return _tilePodcast(_podcasts[idx - 1]);
    }
    return _botonCargarMas();
  }

  Widget _tilePodcast(Podcast podcast) => ListTile(
    leading: ArtImage(url: podcast.art, size: 44),
    title: Text(podcast.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      podcast.publisher,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => widget.onAbrirPodcast?.call(podcast),
  );

  Widget _tileTrack(Track t, int indice, String? currentUri, {int? orden}) {
    return TrackTile(
      track: t,
      likes: widget.likes,
      leadingNumber: orden,
      isCurrent: currentUri != null && currentUri == t.uri,
      isPlaying: widget.player.state.isPlaying,
      actions: TrackActions(
        onPlay: () => widget.player.playLista([
          for (final r in _tracks) r.uri,
        ], desde: indice),
        onPause: () => unawaited(widget.player.togglePlay()),
        onQueue: () async {
          await widget.player.addToQueue(t.uri);
          _toast('Añadida a la cola');
        },
        onAddToPlaylist: () => _addToPlaylist(t),
        onIrAlbum: widget.onAbrirAlbumDePista != null && t.album.isNotEmpty
            ? () => widget.onAbrirAlbumDePista!(t)
            : null,
        onIrArtista: widget.onAbrirArtista != null &&
                t.listaDeArtistas.isNotEmpty
            ? () => widget.onAbrirArtista!(t.listaDeArtistas.first.comoArtista)
            : null,
        onArtistaTap: widget.onAbrirArtista,
      ),
    );
  }

  Widget _tilePlaylist(Playlist pl) {
    return RegionContextual(
      opciones: () => accionesContextualesDePlaylist(
        context,
        playlist: pl,
        onPlay: pl.uri.isNotEmpty
            ? () => widget.player.playContext(pl.uri)
            : null,
        onAbrir: () => widget.onAbrirPlaylist?.call(pl),
      ),
      child: PlaylistSearchTile(
      playlist: pl,
      onTap: () => widget.onAbrirPlaylist?.call(pl),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlaylistFollowButton(
            followed: widget.followed,
            playlist: pl,
            esPropia:
                pl.ownerId.isNotEmpty &&
                pl.ownerId == widget.player.currentUserId,
            size: 18,
            onCambio: widget.onCambioSeguimiento,
          ),
          Icon(
            Icons.chevron_right,
            size: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    ),
    );
  }

  Widget _tileAlbum(Album a) {
    return RegionContextual(
      opciones: () => accionesContextualesDeAlbum(
        context,
        album: a,
        onPlay: a.uri.isNotEmpty
            ? () => widget.player.playContext(a.uri)
            : null,
        onAbrir: () {
          _registrarHistorialActual();
          widget.onAbrirAlbum?.call(a);
        },
        onAbrirArtista: widget.onAbrirArtista != null &&
                a.listaDeArtistas.isNotEmpty
            ? () => widget.onAbrirArtista!(a.listaDeArtistas.first.comoArtista)
            : null,
      ),
      child: ListTile(
        dense: true,
        onTap: () {
          _registrarHistorialActual();
          if (widget.onAbrirAlbum != null) {
            widget.onAbrirAlbum!(a);
          } else if (a.uri.isNotEmpty) {
            unawaited(widget.player.playContext(a.uri));
          }
        },
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 8),
            ArtImage(url: a.art, size: 40),
          ],
        ),
        title: Text(
          a.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: T(
          a.anio != null ? 'Álbum · ${a.artists} · ${a.anio}' : 'Álbum · ${a.artists}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: Icon(
          Icons.chevron_right,
          size: 18,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _tileArtista(Artist a) {
    return RegionContextual(
      opciones: () => accionesContextualesDeArtista(
        context,
        artist: a,
        onAbrir: () => widget.onAbrirArtista?.call(a),
        seguido: widget.favoritos.esFavorito(a.id),
        onToggleSeguir: () => unawaited(widget.favoritos.toggle(a)),
      ),
      child: ArtistSearchTile(
      artista: a,
      onTap: () => widget.onAbrirArtista?.call(a),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ArtistFavoriteButton(
            favoritos: widget.favoritos,
            artista: a,
            compacto: true,
          ),
          Icon(
            Icons.chevron_right,
            size: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    ),
    );
  }

  Widget _botonCargarMas() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Center(
        child: _loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : TextButton(onPressed: _search, child: T('Ver más resultados')),
      ),
    );
  }

  /// Con la caja vacía y "Más escuchadas" activo: el Top 50 del país del
  /// idioma, por el sidecar o, en Free, por la API web.
  Widget _cuerpoTop50(ThemeData theme) {
    if (_errorTop50 != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                _errorTop50!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: _asegurarTop50, child: T('Reintentar')),
          ],
        ),
      );
    }
    final top = _top50;
    if (top == null) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (top.isEmpty) {
      return Center(
        child: T(
          'Escribe para buscar en NeoFy.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([widget.player.currentUri, widget.player]),
      builder: (context, _) {
        final currentUri = widget.player.currentUri.value;
        final sonando = widget.player.state.isPlaying;
        return ListView.builder(
          addAutomaticKeepAlives: false,
          controller: _scroll,
          itemCount: top.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return const _HeaderSeccion('Lo más escuchado en tu idioma');
            }
            final t = top[i - 1];
            return TrackTile(
              track: t,
              likes: widget.likes,
              leadingNumber: i,
              isCurrent: currentUri != null && currentUri == t.uri,
              isPlaying: sonando,
              actions: TrackActions(
                onPlay: () => widget.player.playLista([
                  for (final r in top) r.uri,
                ], desde: i - 1),
                onPause: () => unawaited(widget.player.togglePlay()),
                onQueue: () async {
                  await widget.player.addToQueue(t.uri);
                  _toast('Añadida a la cola');
                },
                onAddToPlaylist: () => _addToPlaylist(t),
                onIrAlbum: widget.onAbrirAlbumDePista != null &&
                        t.album.isNotEmpty
                    ? () => widget.onAbrirAlbumDePista!(t)
                    : null,
                onIrArtista: widget.onAbrirArtista != null &&
                        t.listaDeArtistas.isNotEmpty
                    ? () => widget.onAbrirArtista!(
                          t.listaDeArtistas.first.comoArtista,
                        )
                    : null,
                onArtistaTap: widget.onAbrirArtista,
              ),
            );
          },
        );
      },
    );
  }

  Widget _cuerpoTodoExperimental(BuildContext context, String? currentUri) {
    final tema = Theme.of(context);
    final q = _query.toLowerCase();

    // Elegir Resultado principal priorizando coincidencia exacta/prefijo.
    Widget? principal;
    final art = _artistas.firstOrNull;
    final trk = _tracks.firstOrNull;
    final alb = _albumes.firstOrNull;
    final pl = _playlists.firstOrNull;
    bool empieza(String nombre) => nombre.toLowerCase().startsWith(q);

    if (art != null && (empieza(art.name) || (trk == null && alb == null))) {
      principal = _TarjetaResultadoPrincipal(
        titulo: art.name,
        subtitulo: 'Artista',
        urlFoto: art.artGrande ?? art.art,
        redonda: true,
        onTap: () {
          _registrarHistorialActual();
          widget.onAbrirArtista?.call(art);
        },
        onPlay: art.uri.isNotEmpty
            ? () => unawaited(widget.player.playContext(art.uri))
            : null,
      );
    } else if (alb != null && empieza(alb.name)) {
      principal = _TarjetaResultadoPrincipal(
        titulo: alb.name,
        subtitulo: 'Álbum · ${alb.artists}',
        urlFoto: alb.art,
        onTap: () {
          _registrarHistorialActual();
          widget.onAbrirAlbum?.call(alb);
        },
        onPlay: alb.uri.isNotEmpty
            ? () => unawaited(widget.player.playContext(alb.uri))
            : null,
      );
    } else if (trk != null) {
      principal = _TarjetaResultadoPrincipal(
        titulo: trk.name,
        subtitulo: 'Canción · ${trk.artists}',
        urlFoto: trk.artMedium ?? trk.artSmall,
        onTap: () {
          _registrarHistorialActual();
          unawaited(widget.player.playLista([
            for (final r in _tracks) r.uri,
          ], desde: 0));
        },
        onPlay: () => unawaited(widget.player.playLista([
          for (final r in _tracks) r.uri,
        ], desde: 0)),
      );
    } else if (art != null) {
      principal = _TarjetaResultadoPrincipal(
        titulo: art.name,
        subtitulo: 'Artista',
        urlFoto: art.artGrande ?? art.art,
        redonda: true,
        onTap: () => widget.onAbrirArtista?.call(art),
        onPlay: art.uri.isNotEmpty
            ? () => unawaited(widget.player.playContext(art.uri))
            : null,
      );
    } else if (pl != null) {
      principal = _TarjetaResultadoPrincipal(
        titulo: pl.name,
        subtitulo: 'Playlist · ${pl.owner}',
        urlFoto: pl.art,
        onTap: () => widget.onAbrirPlaylist?.call(pl),
        onPlay: pl.uri.isNotEmpty
            ? () => unawaited(widget.player.playContext(pl.uri))
            : null,
      );
    }

    final topCanciones = _tracks.take(4).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final anchoHero = constraints.maxWidth >= 700;
        final bloquePrincipal = principal == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: T(
                      'Resultado principal',
                      style: tema.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  principal,
                ],
              );
        final bloqueCanciones = topCanciones.isEmpty
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: T(
                      'Canciones',
                      style: tema.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  for (var i = 0; i < topCanciones.length; i++)
                    _tileTrack(topCanciones[i], i, currentUri),
                ],
              );

        return ListView(
          controller: _scroll,
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            if (bloquePrincipal != null || bloqueCanciones != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: anchoHero &&
                        bloquePrincipal != null &&
                        bloqueCanciones != null
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 4, child: bloquePrincipal),
                          const SizedBox(width: 20),
                          Expanded(flex: 6, child: bloqueCanciones),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ?bloquePrincipal,
                          if (bloquePrincipal != null &&
                              bloqueCanciones != null)
                            const SizedBox(height: 16),
                          ?bloqueCanciones,
                        ],
                      ),
              ),
            if (_artistas.isNotEmpty) ...[
              const _HeaderSeccion('Artistas'),
              TiraDeArtistas(
                artistas: _artistas,
                onAbrir: (a) {
                  _registrarHistorialActual();
                  widget.onAbrirArtista?.call(a);
                },
                onPlayArtist: (a) => unawaited(widget.player.playContext(a.uri)),
              ),
            ],
            if (_albumes.isNotEmpty) ...[
              const _HeaderSeccion('Álbumes'),
              TiraDeAlbumes(
                albumes: _albumes,
                onAbrir: (a) {
                  _registrarHistorialActual();
                  if (widget.onAbrirAlbum != null) {
                    widget.onAbrirAlbum!(a);
                  } else if (a.uri.isNotEmpty) {
                    unawaited(widget.player.playContext(a.uri));
                  }
                },
                onPlayAlbum: (a) => unawaited(widget.player.playContext(a.uri)),
                onAbrirArtista: widget.onAbrirArtista,
              ),
            ],
            if (_playlists.isNotEmpty) ...[
              const _HeaderSeccion('Playlists'),
              TiraDePlaylists(
                playlists: _playlists,
                onAbrir: (pl) {
                  _registrarHistorialActual();
                  widget.onAbrirPlaylist?.call(pl);
                },
                onPlayPlaylist: (pl) =>
                    unawaited(widget.player.playContext(pl.uri)),
              ),
            ],
            if (_podcasts.isNotEmpty) ...[
              const _HeaderSeccion('Pódcasts'),
              for (final pod in _podcasts) _tilePodcast(pod),
            ],
            if (_hasMore) _botonCargarMas(),
          ],
        );
      },
    );
  }

  static const List<({String titulo, String consulta, Color color, IconData icono})>
      _categoriasExplorar = [
    (titulo: 'Música', consulta: 'Música', color: Color(0xFFDC148C), icono: Icons.music_note_rounded),
    (titulo: 'Pódcasts', consulta: 'Pódcasts', color: Color(0xFF006450), icono: Icons.podcasts_rounded),
    (titulo: 'Éxitos', consulta: 'Éxitos', color: Color(0xFF8D67AB), icono: Icons.trending_up_rounded),
    (titulo: 'Lo último', consulta: 'Lo último', color: Color(0xFFE8115B), icono: Icons.new_releases_rounded),
    (titulo: 'Pop', consulta: 'Pop', color: Color(0xFF148A08), icono: Icons.star_rounded),
    (titulo: 'Latina', consulta: 'Latina', color: Color(0xFFE13300), icono: Icons.local_fire_department_rounded),
    (titulo: 'Hip Hop', consulta: 'Hip Hop', color: Color(0xFFBC5900), icono: Icons.graphic_eq_rounded),
    (titulo: 'Rock', consulta: 'Rock', color: Color(0xFF006450), icono: Icons.album_rounded),
    (titulo: 'Electrónica', consulta: 'Electrónica', color: Color(0xFF1E3264), icono: Icons.equalizer_rounded),
    (titulo: 'Indie', consulta: 'Indie', color: Color(0xFFE91429), icono: Icons.headphones_rounded),
    (titulo: 'Chill', consulta: 'Chill', color: Color(0xFF477D95), icono: Icons.nightlight_round),
    (titulo: 'Acústico', consulta: 'Acústico', color: Color(0xFF8C1932), icono: Icons.audiotrack_rounded),
    (titulo: 'Entrenamiento', consulta: 'Entrenamiento', color: Color(0xFF777777), icono: Icons.fitness_center_rounded),
    (titulo: 'Concentración', consulta: 'Concentración', color: Color(0xFF503750), icono: Icons.spa_rounded),
    (titulo: 'Jazz', consulta: 'Jazz', color: Color(0xFF1E3264), icono: Icons.piano_rounded),
    (titulo: 'Clásica', consulta: 'Clásica', color: Color(0xFF7D4B32), icono: Icons.music_video_rounded),
  ];

  Widget _tarjetaExplorar(
    ({String titulo, String consulta, Color color, IconData icono}) cat,
  ) {
    return Material(
      color: cat.color,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: WidgetStateMouseCursor.clickable,
        onTap: () => _seleccionarBusquedaReciente(cat.consulta),
        child: Stack(
          children: [
            Positioned(
              right: -12,
              bottom: -10,
              child: Transform.rotate(
                angle: 0.42,
                child: Icon(
                  cat.icono,
                  size: 68,
                  color: Colors.white.withValues(alpha: 0.22),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: T(
                cat.titulo,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cuerpoVacioExperimental(ThemeData theme) {
    final categorias = [
      for (final c in _categoriasExplorar)
        if (widget.onAbrirPodcast != null || c.titulo != 'Pódcasts') c,
    ];
    final recientes = widget.settings?.busquedasRecientes ?? const [];
    final tieneTop = _filter == SearchFilter.masEscuchadas &&
        (_top50 != null || _cargandoTop50 || _errorTop50 != null);
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (recientes.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: T(
                    'Búsquedas recientes',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      unawaited(widget.settings?.limpiarBusquedasRecientes()),
                  child: const T('Borrar todo'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final q in recientes)
                  InputChip(
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: const StadiumBorder(),
                    avatar: const Icon(Icons.history, size: 16),
                    label: Text(q),
                    onPressed: () => _seleccionarBusquedaReciente(q),
                    onDeleted: () =>
                        unawaited(widget.settings?.quitarBusquedaReciente(q)),
                    deleteButtonTooltipMessage: 'Quitar búsqueda',
                  ),
              ],
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: T(
            'Explorar todo',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: GridView.builder(
            key: const ValueKey('rejilla-explorar-todo'),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: categorias.length,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 210,
              mainAxisExtent: 108,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
            ),
            itemBuilder: (_, i) => _tarjetaExplorar(categorias[i]),
          ),
        ),
      ],
    );

    if (tieneTop && (_top50?.isNotEmpty ?? false)) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            SizedBox(height: 420, child: _cuerpoTop50(theme)),
          ],
        ),
      );
    }
    return SingleChildScrollView(child: header);
  }

  Widget _cuerpoResultados(ThemeData theme) {
    final experimental = EstiloNeoFy.de(context).esExperimental;
    if (_query.isEmpty) {
      if (experimental) {
        final settings = widget.settings;
        if (settings == null) return _cuerpoVacioExperimental(theme);
        return ListenableBuilder(
          listenable: settings,
          builder: (context, _) => _cuerpoVacioExperimental(theme),
        );
      }
      if (_filter == SearchFilter.masEscuchadas) return _cuerpoTop50(theme);
      return Center(
        child: T(
          'Escribe para buscar en NeoFy.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    if (_vacio) {
      return Center(
        child: T(
          _loading ? 'Buscando…' : 'Sin resultados.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ValueListenableBuilder<String?>(
      valueListenable: widget.player.currentUri,
      builder: (context, currentUri, _) {
        if (experimental && _filter == SearchFilter.todo) {
          return _cuerpoTodoExperimental(context, currentUri);
        }
        final total = _calcularTotalItems();
        return ListView.builder(
          addAutomaticKeepAlives: false,
          controller: _scroll,
          itemCount: total,
          itemBuilder: (context, i) => _construirItem(context, i, currentUri),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final sinAnimar =
        modoRendimiento.value || MediaQuery.disableAnimationsOf(context);

    final campo = widget.busquedaGlobal != null
        ? const SizedBox(height: 12)
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              key: _claveCampo,
              controller: _controller,
              autofocus: widget.autofocus && !_soloPodcasts,
              onChanged: _onChanged,
              decoration: InputDecoration(
                hintText: textoFijoVisible(
                  context,
                  _soloPodcasts
                      ? 'Buscar pódcasts'
                      : 'Buscar artistas, canciones, playlists…',
                ),
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: _controller.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _controller.clear();
                          _onChanged('');
                        },
                      ),
              ),
            ),
          );
    if (_soloPodcasts && _query.isEmpty && widget.onAbrirPodcast != null) {
      return ListView(
        children: [
          PodcastsInicio(
            api: widget.api,
            player: widget.player,
            onAbrir: widget.onAbrirPodcast!,
          ),
          campo,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        campo,
        if (!_soloPodcasts)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final filter in SearchFilter.values)
                if ((filter != SearchFilter.podcasts ||
                        widget.onAbrirPodcast != null) &&
                    (filter != SearchFilter.albumes || experimental))
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FiltroNeoFy(
                      forma: experimental ? const StadiumBorder() : null,
                      etiqueta: filter.label,
                      seleccionado: _filter == filter,
                      onSelected: (selected) {
                        if (selected && _filter != filter) {
                          _cambiarFiltro(filter);
                        }
                      },
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              _error!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        Expanded(
          child: !experimental || sinAnimar
              ? _cuerpoResultados(theme)
              : TweenAnimationBuilder<double>(
                  key: ValueKey('search-${_filter.name}-${_query.isEmpty}'),
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 190),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, (1 - t) * 6),
                      child: child,
                    ),
                  ),
                  child: _cuerpoResultados(theme),
                ),
        ),
      ],
    );
  }
}

class _HeaderSeccion extends StatelessWidget {
  const _HeaderSeccion(this.titulo);

  final String titulo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: T(
        titulo,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _TarjetaResultadoPrincipal extends StatefulWidget {
  const _TarjetaResultadoPrincipal({
    required this.titulo,
    required this.subtitulo,
    required this.urlFoto,
    required this.onTap,
    this.onPlay,
    this.redonda = false,
  });

  final String titulo;
  final String subtitulo;
  final String? urlFoto;
  final VoidCallback onTap;
  final VoidCallback? onPlay;
  final bool redonda;

  @override
  State<_TarjetaResultadoPrincipal> createState() =>
      _TarjetaResultadoPrincipalState();
}

class _TarjetaResultadoPrincipalState extends State<_TarjetaResultadoPrincipal> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final sinAnimar =
        modoRendimiento.value || MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: _hovered
            ? colores.surfaceContainerHighest
            : colores.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ArtImage(
                      url: widget.urlFoto,
                      size: 88,
                      radius: widget.redonda ? 44 : 8,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      widget.titulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tema.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    T(
                      widget.subtitulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tema.textTheme.bodyMedium?.copyWith(
                        color: colores.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onPlay != null)
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: AnimatedOpacity(
                    opacity: _hovered ? 1 : 0,
                    duration: sinAnimar
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    child: IgnorePointer(
                      ignoring: !_hovered,
                      child: Material(
                        color: colores.primary,
                        shape: const CircleBorder(),
                        elevation: modoRendimiento.value ? 0 : 4,
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          mouseCursor: WidgetStateMouseCursor.clickable,
                          onTap: widget.onPlay,
                          customBorder: const CircleBorder(),
                          child: SizedBox.square(
                            dimension: 44,
                            child: Icon(
                              Icons.play_arrow_rounded,
                              size: 26,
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
        ),
      ),
    );
  }
}
