import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'despensa.dart';
import 'red.dart';

/// Portadas ya vistas, en la cache del movil. La direccion de una portada nunca
/// cambia de contenido, asi que no se vuelve a preguntar por ella.
class Portadas {
  Portadas._();

  static const _topeBytes = 80 << 20;
  static const _maxArchivo = 5 << 20;
  static const _simultaneas = 3;
  static final _espera = Queue<Completer<void>>();
  static int _activas = 0;
  static int _generacion = 0;

  /// Sin carpeta (pruebas) las portadas vienen siempre de la red.
  static Directory? _carpeta;
  static http.Client? _http;
  static final _bajando = <String, Future<File>>{};

  static void abrir(Directory carpeta, {http.Client? cliente}) {
    _generacion++;
    _carpeta = carpeta;
    _http = cliente ?? crearCliente();
    unawaited(recortarCarpeta(carpeta, bytes: _topeBytes));
  }

  @visibleForTesting
  static void cerrar() {
    _generacion++;
    _carpeta = null;
    _http?.close();
    _http = null;
  }

  static Future<void> vaciar() async {
    _generacion++;
    try {
      await _carpeta?.delete(recursive: true);
    } on FileSystemException {
      // No habia ninguna.
    }
  }

  static ImageProvider de(String url) => _carpeta == null ? NetworkImage(url) : _PortadaGuardada(url);

  static Future<File> archivo(String url) async {
    final f = File(p.join(_carpeta!.path, huella(url)));
    if (await f.exists()) {
      final tam = await f.length();
      if (tam > 0 && tam <= _maxArchivo) return f;
      await f.delete();
    }
    return _bajando[url] ??= _bajar(url, f).whenComplete(() {
      // Con llaves: devolver lo quitado seria esperarse a si misma.
      _bajando.remove(url);
    });
  }

  static Future<File> _bajar(String url, File destino) async {
    // Inicio pide varias secciones a la vez. Limitar también entre hosts
    // y escribir por bloques evita tener todas las carátulas en RAM.
    final gen = _generacion;
    if (_activas >= _simultaneas) {
      final turno = Completer<void>();
      _espera.add(turno);
      await turno.future;
    } else {
      _activas++;
    }
    final tmp = File('${destino.path}.tmp');
    try {
      if (gen != _generacion) throw const FileSystemException();
      const plazo = Duration(seconds: 20);
      final uri = Uri.parse(url);
      final res = await _http!.send(http.Request('GET', uri)).timeout(plazo);
      if (res.statusCode != 200 || (res.contentLength ?? 0) > _maxArchivo) {
        await res.stream.listen(null).cancel();
        throw NetworkImageLoadException(statusCode: res.statusCode, uri: uri);
      }
      await destino.parent.create(recursive: true);
      var bytes = 0;
      final salida = await tmp.open(mode: FileMode.write);
      try {
        await for (final parte in res.stream.timeout(plazo)) {
          bytes += parte.length;
          if (gen != _generacion || bytes > _maxArchivo) throw const FileSystemException();
          await salida.writeFrom(parte);
        }
      } finally {
        await salida.close();
      }
      if (bytes == 0 || gen != _generacion) throw const FileSystemException();
      return await tmp.rename(destino.path);
    } finally {
      if (_espera.isNotEmpty) {
        _espera.removeFirst().complete();
      } else {
        _activas--;
      }
      try {
        if (await tmp.exists()) await tmp.delete();
      } on FileSystemException {
        // La limpieza de la caché puede adelantarse.
      }
    }
  }
}

@immutable
class _PortadaGuardada extends ImageProvider<_PortadaGuardada> {
  const _PortadaGuardada(this.url);
  final String url;

  @override
  Future<_PortadaGuardada> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_PortadaGuardada key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _abrir(decode), scale: 1, debugLabel: url);

  Future<ui.Codec> _abrir(ImageDecoderCallback decode) async {
    File? f;
    try {
      f = await Portadas.archivo(url);
      return await decode(await ui.ImmutableBuffer.fromFilePath(f.path));
    } catch (_) {
      // Archivo dañado: la proxima vez se baja de nuevo.
      if (f != null) unawaited(f.delete().then<void>((_) {}, onError: (_) {}));
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is _PortadaGuardada && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
