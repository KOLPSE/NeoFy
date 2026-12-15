import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'app_config.dart';

/// Credenciales temporales capturadas desde la sesion web de Spotify para
/// cuentas Free sin `Client ID` propio.
@immutable
class SpotifyWebSession {
  const SpotifyWebSession({
    required this.accessToken,
    required this.expiresAt,
    this.clientId,
    this.clientToken,
    this.spDc,
  });

  final String accessToken;
  final DateTime expiresAt;
  final String? clientId;
  final String? clientToken;
  final String? spDc;
}

class SpotifyWebAuthException implements Exception {
  SpotifyWebAuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Login interactivo bajo demanda sobre `open.spotify.com` usando WebView
/// nativo del sistema (`WebKitGTK` en Linux / `WebView2` en Windows).
///
/// La ventana se destruye en cuanto captura la sesion para mantener 0 MB de RAM
/// de navegador en reposo.
class SpotifyWebAuth {
  static const String _loginUrl =
      'https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F';

  static const String _uaDesktop =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

  static Directory _webDataDir() =>
      Directory(p.join(cacheDir().path, 'webview_auth'));

  /// Elimina el perfil temporal del WebView (cookies y datos de sesion).
  static Future<void> limpiarCache() async {
    try {
      final dir = _webDataDir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// Abre la ventana de Spotify, captura el `accessToken` de usuario (no anonimo)
  /// y la cookie `sp_dc`, y cierra el WebView inmediatamente.
  Future<SpotifyWebSession> capturarSesion({
    Duration timeout = const Duration(minutes: 5),
  }) async {
    if (!await WebviewWindow.isWebviewAvailable()) {
      throw SpotifyWebAuthException(
        Platform.isWindows
            ? 'WebView2 no está disponible en este equipo. Usa un Client ID o instala Microsoft Edge WebView2.'
            : 'WebKitGTK no está disponible en el sistema. Usa un Client ID o instala webkit2gtk-4.1.',
      );
    }

    final webDataDir = _webDataDir();
    if (!webDataDir.existsSync()) {
      webDataDir.createSync(recursive: true);
    }

    final webview = await WebviewWindow.create(
      configuration: CreateConfiguration(
        windowWidth: 960,
        windowHeight: 720,
        title: 'Iniciar sesión en Spotify · NeoFy',
        userDataFolderWindows: webDataDir.path,
      ),
    );

    final completer = Completer<SpotifyWebSession>();
    var cerrado = false;
    Timer? poller;
    Timer? watchdog;

    void cerrarVentana() {
      if (cerrado) return;
      cerrado = true;
      poller?.cancel();
      watchdog?.cancel();
      try {
        webview.close();
      } catch (_) {}
    }

    unawaited(
      webview.onClose.whenComplete(() {
        cerrado = true;
        poller?.cancel();
        watchdog?.cancel();
        if (!completer.isCompleted) {
          completer.completeError(
            SpotifyWebAuthException(
              'Se cerró la ventana antes de completar el inicio de sesión.',
            ),
          );
        }
      }),
    );

    watchdog = Timer(timeout, () {
      if (!completer.isCompleted) {
        completer.completeError(
          SpotifyWebAuthException('Se agotó el tiempo esperando el login web.'),
        );
      }
      cerrarVentana();
    });

    webview.launch(_loginUrl);

    var verificandoTick = false;
    var ultimoFetchFallbackMs = 0;
    poller = Timer.periodic(const Duration(milliseconds: 700), (_) async {
      if (verificandoTick || cerrado || completer.isCompleted) return;
      verificandoTick = true;
      try {
        final raw = await webview.evaluateJavaScript(_jsCapturaSesion);
        if (cerrado || completer.isCompleted) return;
        final mapa = parseJsJsonResult(raw);
        if (mapa == null) return;

        final host = mapa['host']?.toString() ?? '';
        if (host != 'open.spotify.com') return;

        final sessionRaw = mapa['session']?.toString();
        final fetchedRaw = mapa['fetched']?.toString();

        SpotifyWebSession? captura;
        if (sessionRaw != null && sessionRaw.isNotEmpty) {
          captura = parseSessionJson(sessionRaw);
        }
        captura ??= fetchedRaw != null && fetchedRaw.isNotEmpty
            ? parseSessionJson(fetchedRaw)
            : null;

        if (captura != null) {
          final spDc = await _extraerSpDc(webview);
          final finalSession = SpotifyWebSession(
            accessToken: captura.accessToken,
            expiresAt: captura.expiresAt,
            clientId: captura.clientId,
            clientToken: captura.clientToken,
            spDc: spDc ?? captura.spDc,
          );
          if (!completer.isCompleted) {
            completer.complete(finalSession);
          }
          cerrarVentana();
          return;
        }

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - ultimoFetchFallbackMs >= 3000) {
          ultimoFetchFallbackMs = nowMs;
          await webview.evaluateJavaScript(_jsSolicitarToken);
        }
      } catch (_) {
      } finally {
        verificandoTick = false;
      }
    });

    try {
      return await completer.future;
    } finally {
      cerrarVentana();
    }
  }

  static Future<String?> _extraerSpDc(Webview webview) async {
    try {
      final cookies = await webview.getAllCookies();
      for (final c in cookies) {
        if (c.name == 'sp_dc' &&
            c.value.isNotEmpty &&
            c.domain.contains('spotify.com')) {
          return c.value;
        }
      }
    } catch (_) {}
    return null;
  }

  static const String _jsCapturaSesion = '''
(() => {
  const s = document.getElementById('session');
  return JSON.stringify({
    host: window.location.hostname || '',
    session: s ? s.textContent : '',
    fetched: window.__neofyTok || ''
  });
})()
''';

  static const String _jsSolicitarToken = '''
(() => {
  if (window.__neofyFetchInFlight) return;
  window.__neofyFetchInFlight = true;
  fetch('/get_access_token?reason=transport&productType=web-player', { credentials: 'include' })
    .then((r) => (r.ok ? r.text() : ''))
    .then((t) => { if (t) window.__neofyTok = t; })
    .catch(() => {})
    .finally(() => { window.__neofyFetchInFlight = false; });
})()
''';

  /// Desenvuelve resultados JSON doblemente serializados desde WebView.
  static Map<String, dynamic>? parseJsJsonResult(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw == 'null') return null;
    dynamic cur = raw;
    for (var i = 0; i < 2; i++) {
      if (cur is Map) return cur.cast<String, dynamic>();
      if (cur is String) {
        try {
          cur = jsonDecode(cur);
        } catch (_) {
          return null;
        }
      } else {
        return null;
      }
    }
    return cur is Map ? cur.cast<String, dynamic>() : null;
  }

  /// Parsea el JSON de `#session` o `/get_access_token` validando que pertenezca
  /// a una cuenta real (`isAnonymous == false`).
  static SpotifyWebSession? parseSessionJson(String raw, {String? spDc}) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if (decoded['isAnonymous'] == true) return null;
      final token = decoded['accessToken']?.toString().trim() ?? '';
      if (token.isEmpty) return null;
      final expMs =
          (decoded['accessTokenExpirationTimestampMs'] as num?)?.toInt();
      final expiresAt = expMs != null && expMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(expMs)
          : DateTime.now().add(const Duration(minutes: 55));
      if (expiresAt.isBefore(DateTime.now())) return null;
      return SpotifyWebSession(
        accessToken: token,
        expiresAt: expiresAt,
        clientId: decoded['clientId']?.toString(),
        spDc: spDc,
      );
    } catch (_) {
      return null;
    }
  }

  /// Extrae la sesion desde `<script id="session">` en el HTML de `open.spotify.com`.
  static SpotifyWebSession? parseSessionFromHtml(String html, {String? spDc}) {
    final m = RegExp(
      r'<script\s+id="session"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (m == null) return null;
    return parseSessionJson(m.group(1)!, spDc: spDc);
  }

  /// Refresca silenciosamente un token web usando la cookie `sp_dc` sin abrir
  /// ninguna ventana de navegador.
  ///
  /// Devuelve `null` si Spotify confirma sesion expirada/anonima (401/403 o
  /// `isAnonymous: true`) y relanza excepciones de red, timeout o errores 5xx/429
  /// para que el llamador pueda reintentar antes de invalidar la sesion.
  static Future<SpotifyWebSession?> refreshWithSpDc(
    http.Client client,
    String spDc,
  ) async {
    if (spDc.trim().isEmpty) return null;
    final headers = <String, String>{
      'Cookie': 'sp_dc=$spDc',
      'User-Agent': _uaDesktop,
      'Accept': 'application/json, text/html;q=0.9',
    };

    final res = await client
        .get(
          Uri.https('open.spotify.com', '/get_access_token', const {
            'reason': 'transport',
            'productType': 'web-player',
          }),
          headers: headers,
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 200) {
      final parsed = parseSessionJson(res.body, spDc: spDc);
      if (parsed != null) return parsed;
    } else if (res.statusCode == 401 || res.statusCode == 403) {
      return null;
    } else if (res.statusCode == 429 || res.statusCode >= 500) {
      throw HttpException(
        'HTTP ${res.statusCode} refrescando sesion web',
        uri: Uri.https('open.spotify.com', '/get_access_token'),
      );
    }

    final page = await client
        .get(Uri.https('open.spotify.com', '/'), headers: headers)
        .timeout(const Duration(seconds: 10));
    if (page.statusCode == 200) {
      return parseSessionFromHtml(page.body, spDc: spDc);
    }
    if (page.statusCode == 401 || page.statusCode == 403) {
      return null;
    }
    if (page.statusCode == 429 || page.statusCode >= 500) {
      throw HttpException(
        'HTTP ${page.statusCode} leyendo sesion web',
        uri: Uri.https('open.spotify.com', '/'),
      );
    }
    return null;
  }
}
