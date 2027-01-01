import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/ui/now_playing_bar.dart' show formatMs;

void main() {
  group('pickImage', () {
    final images = [
      {'url': 'big', 'width': 640, 'height': 640},
      {'url': 'medium', 'width': 300, 'height': 300},
      {'url': 'small', 'width': 64, 'height': 64},
    ];

    test('elige la más pequeña que llegue al tamaño pedido', () {
      expect(pickImage(images, 64), 'small');
      expect(pickImage(images, 300), 'medium');
      expect(pickImage(images, 640), 'big');
    });

    test('para tamaños intermedios sube al siguiente escalón', () {
      expect(pickImage(images, 65), 'medium');
      expect(pickImage(images, 301), 'big');
    });

    test('si ninguna llega al tamaño pedido, cae en la primera', () {
      expect(pickImage(images, 2000), 'big');
    });

    test('tolera listas vacías o nulas', () {
      expect(pickImage(null, 64), isNull);
      expect(pickImage([], 64), isNull);
    });
  });

  group('idDeSpotify', () {
    test('deja el id suelto y recorta la URI', () {
      expect(idDeSpotify('abc'), 'abc');
      expect(idDeSpotify('spotify:artist:abc'), 'abc');
      expect(idDeSpotify('spotify:album:xyz'), 'xyz');
    });
  });

  group('SearchResults', () {
    test('SearchResults vacío inicializa páginas vacías', () {
      const sr = SearchResults.empty();
      expect(sr.tracks.items, isEmpty);
      expect(sr.playlists.items, isEmpty);
      expect(sr.artists.items, isEmpty);
    });
  });

  group('elegirBiografia', () {
    const ingles =
        "Best known as the frontman of Spain's biggest power pop group, "
        'El Canto del Loco, singer/actor Dani Martín proved he could go it alone.';
    const espanol =
        'Dani Martín es un cantante y compositor español, conocido por ser '
        'la voz de El Canto del Loco y por su prolífica carrera en solitario.';

    test('en un PC en español elige la bio en español', () {
      expect(
        elegirBiografia([ingles, espanol], locale: 'es_ES'),
        espanol,
      );
    });

    test('en un PC en inglés elige la bio en inglés', () {
      expect(
        elegirBiografia([ingles, espanol], locale: 'en_US'),
        ingles,
      );
    });

    test('Artist.fromJson elige entre todas las biografías del sidecar', () {
      final a = Artist.fromJson({
        'id': 'x',
        'uri': 'spotify:artist:x',
        'name': 'Prueba',
        'biographies': [ingles, espanol],
        'biography': ingles,
      }, locale: 'es_ES');
      expect(a?.biografia, espanol);
    });
  });

  group('formatearBiografia', () {
    test('separa atribución Rovi y parte párrafos largos', () {
      const raw =
          'Spanish punk band Pignoise -- comprised of Alvaro. Their debut disc fell short. '
          'However, Pignoise third record produced hits. ~ Evan C. Gutierrez, Rovi';
      final bio = formatearBiografia(raw);
      expect(bio.atribucion, 'Evan C. Gutierrez, Rovi');
      expect(bio.parrafos.length, greaterThan(1));
      expect(bio.parrafos.first, contains('Pignoise'));
    });
  });

  group('Track.fromJson', () {
    test('junta los artistas y coge los dos tamaños de carátula y popularidad', () {
      final t = Track.fromJson({
        'id': '1',
        'uri': 'spotify:track:1',
        'name': 'Canción',
        'duration_ms': 185000,
        'popularity': 85,
        'artists': [
          {'name': 'Uno'},
          {'name': 'Dos'},
        ],
        'album': {
          'name': 'Álbum',
          'images': [
            {'url': 'big', 'width': 640},
            {'url': 'small', 'width': 64},
          ],
        },
      });

      expect(t, isNotNull);
      expect(t!.artists, 'Uno, Dos');
      expect(t.listaDeArtistas.map((a) => a.name), ['Uno', 'Dos']);
      expect(t.listaDeArtistas.every((a) => a.id.isEmpty), isTrue);
      expect(t.album, 'Álbum');
      expect(t.artSmall, 'small');
      expect(t.durationMs, 185000);
      expect(t.popularity, 85);
    });

    test('guarda id y uri de cada artista para abrir su página', () {
      final t = Track.fromJson({
        'name': 'Dúo',
        'artists': [
          {'id': 'a1', 'name': 'Uno', 'uri': 'spotify:artist:a1'},
          {'id': 'a2', 'name': 'Dos'},
        ],
      });

      expect(t, isNotNull);
      expect(t!.listaDeArtistas, hasLength(2));
      expect(t.listaDeArtistas[0].id, 'a1');
      expect(t.listaDeArtistas[0].sePuedeAbrir, isTrue);
      expect(t.listaDeArtistas[1].uri, 'spotify:artist:a2');
    });

    test('sobrevive a una respuesta incompleta', () {
      final t = Track.fromJson({'uri': 'spotify:track:x'});
      expect(t, isNotNull);
      expect(t!.name, 'Desconocido');
      expect(t.artists, '');
      expect(t.artSmall, isNull);
      expect(t.popularity, 0);
    });

    test('devuelve null si no hay objeto', () {
      expect(Track.fromJson(null), isNull);
    });
  });

  group('Playlist.fromJson', () {
    test('lee el recuento de la clave items', () {
      final pl = Playlist.fromJson({
        'id': 'abc',
        'uri': 'spotify:playlist:abc',
        'name': 'Synthwave',
        'owner': {'display_name': 'Kurate Music', 'id': 'kurate'},
        'items': {'total': 209},
        'images': [
          {'url': 'https://cdn/x.webp', 'width': null, 'height': null},
        ],
      });

      expect(pl.trackCount, 209);
      expect(pl.name, 'Synthwave');
      expect(pl.owner, 'Kurate Music');
      expect(pl.ownerId, 'kurate');
      expect(pl.art, 'https://cdn/x.webp');
    });

    test('acepta la clave tracks antigua', () {
      final pl = Playlist.fromJson({
        'name': 'Vieja',
        'tracks': {'total': 12},
      });
      expect(pl.trackCount, 12);
    });

    test('sin recuento se queda en 0 en vez de reventar', () {
      expect(Playlist.fromJson({'name': 'X'}).trackCount, 0);
    });
  });

  group('Artist.fromJson', () {
    test('coge la foto de 300 para el avatar y la más grande de banner', () {
      final a = Artist.fromJson({
        'id': 'a1',
        'uri': 'spotify:artist:a1',
        'name': 'Alguien',
        'popularity': 88,
        'followers': {'total': 20500000},
        'images': [
          {'url': 'big', 'width': 640},
          {'url': 'medium', 'width': 300},
          {'url': 'small', 'width': 160},
        ],
      });

      expect(a, isNotNull);
      expect(a!.name, 'Alguien');
      expect(a.uri, 'spotify:artist:a1');
      expect(a.art, 'medium');
      expect(a.artGrande, 'big');
      expect(a.followers, 20500000);
      expect(a.popularity, 88);
    });

    test('sin fotos no revienta', () {
      expect(Artist.fromJson({'name': 'X'})?.art, isNull);
      expect(Artist.fromJson(null), isNull);
    });
  });

  group('formatearCuenta', () {
    test('usa coma decimal y el sufijo del tramo', () {
      expect(formatearCuenta(39100000), '39,1 M');
      expect(formatearCuenta(20500000), '20,5 M');
      expect(formatearCuenta(10000000), '10 M');
      expect(formatearCuenta(15000), '15 mil');
      expect(formatearCuenta(6310), '6310');
    });
  });

  group('anioDeFecha', () {
    test('se queda con los cuatro dígitos', () {
      expect(anioDeFecha('2014-03-18'), '2014');
      expect(anioDeFecha('2026'), '2026');
      expect(anioDeFecha(''), isNull);
      expect(anioDeFecha(null), isNull);
    });
  });

  group('Album.fromJson', () {
    test('separa álbumes de singles por album_group y guarda el año', () {
      final album = Album.fromJson({
        'id': 'd1',
        'uri': 'spotify:album:d1',
        'name': 'Recess',
        'album_group': 'album',
        'release_date': '2014-03-14',
        'artists': [
          {'name': 'Skrillex'},
        ],
      });
      expect(album, isNotNull);
      expect(album!.anio, '2014');
      expect(album.esSingle, isFalse);
      expect(album.lineaSecundaria, '2014');

      final single = Album.fromJson({
        'id': 's1',
        'name': 'Bangarang',
        'album_group': 'single',
        'release_date': '2011',
      });
      expect(single!.esSingle, isTrue);
      expect(single.lineaSecundaria, 'Single · 2011');
    });
  });

  group('Track local', () {
    test('ida y vuelta conserva lo que hace falta para la lista', () {
      const original = Track(
        id: '1',
        uri: 'spotify:track:1',
        name: 'Canción',
        artists: 'Uno, Dos',
        listaDeArtistas: [
          ArtistaDePista(id: 'a1', uri: 'spotify:artist:a1', name: 'Uno'),
        ],
        album: 'Disco',
        artSmall: 's',
        artMedium: 'm',
        durationMs: 180000,
        isLocal: false,
        popularity: 40,
      );
      final vuelta = Track.desdeLocal(original.aLocal());
      expect(vuelta, isNotNull);
      expect(vuelta!.uri, original.uri);
      expect(vuelta.name, original.name);
      expect(vuelta.artists, original.artists);
      expect(vuelta.listaDeArtistas.single.id, 'a1');
      expect(vuelta.artSmall, 's');
      expect(vuelta.durationMs, 180000);
    });
  });

  group('Playback.fromJson', () {
    test('lee el dispositivo y el estado', () {
      final pb = Playback.fromJson({
        'is_playing': true,
        'progress_ms': 42000,
        'shuffle_state': true,
        'repeat_state': 'context',
        'device': {'id': 'dev1', 'name': 'NeoFy', 'volume_percent': 70},
        'item': {'uri': 'spotify:track:1', 'name': 'X', 'duration_ms': 1000},
      });

      expect(pb.isPlaying, isTrue);
      expect(pb.progressMs, 42000);
      expect(pb.deviceId, 'dev1');
      expect(pb.volumePercent, 70);
      expect(pb.shuffle, isTrue);
      expect(pb.repeat, 'context');
    });
  });

  group('Playback.copyWith', () {
    const base = Playback(
      track: null,
      isPlaying: true,
      progressMs: 1000,
      deviceId: 'dev',
      deviceName: 'NeoFy',
      volumePercent: 40,
      shuffle: true,
      repeat: 'context',
      contextUri: 'spotify:playlist:1',
    );

    test('cambia solo lo indicado y conserva el resto', () {
      final r = base.copyWith(volumePercent: 90);
      expect(r.volumePercent, 90);
      expect(r.deviceId, 'dev');
      expect(r.deviceName, 'NeoFy');
      expect(r.contextUri, 'spotify:playlist:1');
      expect(r.isPlaying, isTrue);
      expect(r.shuffle, isTrue);
      expect(r.repeat, 'context');
      expect(r.progressMs, 1000);
    });

    test('sin argumentos no cambia nada', () {
      final r = base.copyWith();
      expect(r.volumePercent, 40);
      expect(r.isPlaying, isTrue);
      expect(r.repeat, 'context');
    });

    test('permite bajar el volumen a cero', () {
      expect(base.copyWith(volumePercent: 0).volumePercent, 0);
    });
  });

  group('formatMs', () {
    test('formatea como m:ss', () {
      expect(formatMs(0), '0:00');
      expect(formatMs(9000), '0:09');
      expect(formatMs(65000), '1:05');
      expect(formatMs(185000), '3:05');
      expect(formatMs(3600000), '1:00:00');
    });
  });
}
