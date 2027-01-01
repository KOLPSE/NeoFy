import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'app_config.dart';

class ArtCache {
  static const int _maxBytes = 150 * 1024 * 1024;
  static const int _maxEnDisco = 500;

  static Directory get _dir {
    final d = Directory(p.join(cacheDir().path, 'art'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static final http.Client _http = http.Client();

  static final Map<String, Future<File?>> _inFlight = {};

  /// Al desplazarse por una lista se piden cientos a la vez. Sin este tope
  /// competían todas por la red y muchas agotaban el tiempo de espera.
  static const int _simultaneas = 8;
  static int _bajando = 0;
  static final Queue<Completer<void>> _enEspera = Queue();

  static Future<T> _conTurno<T>(Future<T> Function() tarea) async {
    if (_bajando >= _simultaneas) {
      final turno = Completer<void>();
      _enEspera.add(turno);
      await turno.future;
    } else {
      _bajando++;
    }
    try {
      return await tarea();
    } finally {
      if (_enEspera.isEmpty) {
        _bajando--;
      } else {
        _enEspera.removeFirst().complete();
      }
    }
  }

  static final LinkedHashSet<String> _enDisco = LinkedHashSet<String>();

  static void _recordarEnDisco(String url) {
    _enDisco.remove(url);
    _enDisco.add(url);
    while (_enDisco.length > _maxEnDisco) {
      _enDisco.remove(_enDisco.first);
    }
  }

  /// La limpieza borra las que llevan más tiempo sin usarse: hay que anotar el
  /// uso también cuando ya estaban en el disco. Basta con una vez por sesión.
  static final Set<String> _usadas = {};

  static void _anotarUso(String url, File f) {
    if (!_usadas.add(url)) return;
    unawaited(f.setLastModified(DateTime.now()).then((_) {}, onError: (_) {}));
  }

  static File _fileFor(String url) =>
      File(p.join(_dir.path, '${sha1.convert(url.codeUnits)}.img'));

  static Future<File?> file(String url) {
    final existing = _inFlight[url];
    if (existing != null) return existing;
    final future = _load(url).whenComplete(() {
      _inFlight.remove(url);
    });
    _inFlight[url] = future;
    return future;
  }

  static File? ficheroSiEstaEnDisco(String url) {
    final f = _fileFor(url);
    try {
      if (_enDisco.contains(url)) {
        if (f.existsSync()) {
          _anotarUso(url, f);
          return f;
        }
        _enDisco.remove(url);
        return null;
      }
      if (f.existsSync() && f.lengthSync() > 0) {
        _recordarEnDisco(url);
        _anotarUso(url, f);
        return f;
      }
    } catch (_) {}
    return null;
  }

  static Future<Uint8List?> bytes(String url) async {
    final f = await file(url);
    if (f == null) return null;
    try {
      final b = await f.readAsBytes();
      return b.isEmpty ? null : b;
    } catch (_) {
      return null;
    }
  }

  static int _tmpCounter = 0;

  static Future<File?> _load(String url) async {
    final f = _fileFor(url);
    try {
      if (await f.exists()) {
        if ((await f.stat()).size > 0) {
          _recordarEnDisco(url);
          _anotarUso(url, f);
          return f;
        }
        await f.delete().catchError((_) => f);
      }

      final res = await _conTurno(
        () => _http.get(Uri.parse(url)).timeout(const Duration(seconds: 15)),
      );
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;

      final tmp = File('${f.path}.${_tmpCounter++}.tmp');
      await tmp.writeAsBytes(res.bodyBytes, flush: true);
      await tmp.rename(f.path);
      _recordarEnDisco(url);

      return f;
    } catch (_) {
      return null;
    }
  }

  static Future<void> evict(String url) async {
    _enDisco.remove(url);
    _usadas.remove(url);
    try {
      await _fileFor(url).delete();
    } catch (_) {}
  }

  static Future<void> prune() async {
    try {
      final files = await _dir
          .list()
          .where((e) => e is File)
          .cast<File>()
          .toList();
      final stats = <File, FileStat>{};
      var total = 0;
      for (final f in files) {
        final s = await f.stat();
        stats[f] = s;
        total += s.size;
      }
      if (total <= _maxBytes) return;

      files.sort((a, b) => stats[a]!.modified.compareTo(stats[b]!.modified));
      for (final f in files) {
        if (total <= _maxBytes) break;
        // Puede haberse enseñado mientras se hacía la cuenta.
        if ((await f.stat()).modified.isAfter(stats[f]!.modified)) continue;
        total -= stats[f]!.size;
        await f.delete().catchError((_) => f);
      }
      _enDisco.clear();
    } catch (_) {
    }
  }
}
