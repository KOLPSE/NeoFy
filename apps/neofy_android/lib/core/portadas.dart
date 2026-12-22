import 'dart:async';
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

  /// Sin carpeta (pruebas) las portadas vienen siempre de la red.
  static Directory? _carpeta;
  static http.Client? _http;
  static final _bajando = <String, Future<File>>{};

  static void abrir(Directory carpeta, {http.Client? cliente}) {
    _carpeta = carpeta;
    _http = cliente ?? crearCliente();
    unawaited(recortarCarpeta(carpeta, bytes: _topeBytes));
  }

  @visibleForTesting
  static void cerrar() => _carpeta = null;

  static Future<void> vaciar() async {
    try {
      await _carpeta?.delete(recursive: true);
    } on FileSystemException {
      // No habia ninguna.
    }
  }

  static ImageProvider de(String url) => _carpeta == null ? NetworkImage(url) : _PortadaGuardada(url);

  static Future<File> archivo(String url) async {
    final f = File(p.join(_carpeta!.path, huella(url)));
    if (await f.exists()) return f;
    return _bajando[url] ??= _bajar(url, f).whenComplete(() {
      // Con llaves: devolver lo quitado seria esperarse a si misma.
      _bajando.remove(url);
    });
  }

  static Future<File> _bajar(String url, File destino) async {
    final res = await _http!.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw NetworkImageLoadException(statusCode: res.statusCode, uri: Uri.parse(url));
    }
    await destino.parent.create(recursive: true);
    final tmp = File('${destino.path}.tmp');
    await tmp.writeAsBytes(res.bodyBytes);
    return tmp.rename(destino.path);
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
