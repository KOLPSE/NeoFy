import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'app_config.dart';
import 'spotify_pathfinder.dart';

/// Credenciales temporales capturadas desde la sesion web de Spotify para
/// cuentas Free sin `Client ID` propio (o sesiones web vinculadas).
@immutable
class SpotifyWebSession {
  const SpotifyWebSession({
    required this.accessToken,
    required this.expiresAt,
    this.clientId,
    this.clientToken,
    this.clientVersion,
    this.spDc,
  });

  final String accessToken;
  final DateTime expiresAt;
  final String? clientId;
  final String? clientToken;
  final String? clientVersion;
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
    http.Client? httpClient,
    SpotifyWebMetadata? metadata,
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

    final ownClient = httpClient == null;
    final client = httpClient ?? http.Client();
    final meta = metadata ?? SpotifyWebMetadata();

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

    try {
      webview.addScriptToExecuteOnDocumentCreated(_jsHookWebPlayer);
    } catch (_) {}
    webview.launch(_loginUrl);

    var verificandoTick = false;
    var ticksEnOpenSinToken = 0;
    poller = Timer.periodic(const Duration(milliseconds: 700), (_) async {
      if (verificandoTick || cerrado || completer.isCompleted) return;
      verificandoTick = true;
      try {
        try {
          await webview.evaluateJavaScript(_jsHookWebPlayer);
        } catch (_) {}
        final raw = await webview.evaluateJavaScript(_jsCapturaSesion);
        if (cerrado || completer.isCompleted) return;
        final mapa = parseJsJsonResult(raw);
        if (mapa == null) return;

        final host = mapa['host']?.toString() ?? '';
        if (host != 'open.spotify.com') return;

        final sessionRaw = mapa['session']?.toString();
        final fetchedRaw = mapa['fetched']?.toString();
        final hookedClientTok = mapa['clientToken']?.toString().trim();
        final appServerCfgRaw = mapa['appServerConfig']?.toString();
        final headerBearer = mapa['headerBearer']?.toString().trim();
        final headerAppVersion = mapa['headerAppVersion']?.toString().trim();

        String? clientVer = (headerAppVersion != null &&
                headerAppVersion.isNotEmpty)
            ? headerAppVersion
            : null;
        if (clientVer == null &&
            appServerCfgRaw != null &&
            appServerCfgRaw.isNotEmpty) {
          clientVer = decodeClientVersionFromBase64(appServerCfgRaw);
        }

        final spDc = await _extraerSpDc(webview);
        if (cerrado || completer.isCompleted) return;

        SpotifyWebSession? captura;
        if (sessionRaw != null && sessionRaw.isNotEmpty) {
          captura = parseSessionJson(
            sessionRaw,
            spDc: spDc,
            clientVersion: clientVer,
          );
        }
        captura ??= fetchedRaw != null && fetchedRaw.isNotEmpty
            ? parseSessionJson(
                fetchedRaw,
                spDc: spDc,
                clientVersion: clientVer,
              )
            : null;

        // Respaldo: si Spotify 2026 ya puso sp_dc en cookies al redirigir a
        // open.spotify.com pero aun no interceptamos /api/token en JS, pedir
        // el token de usuario directamente usando sp_dc + TOTP en Dart.
        if (captura == null && spDc != null && spDc.isNotEmpty) {
          ticksEnOpenSinToken++;
          if (ticksEnOpenSinToken >= 2) {
            try {
              captura = await refreshWithSpDc(
                client,
                spDc,
                metadata: meta,
                overrideClientVersion: clientVer,
              );
              if (cerrado || completer.isCompleted) return;
            } catch (_) {}
          }
        }

        // Ultimo respaldo si el hook capturo Bearer de api-partner pero
        // not /api/token response body y hay sesion real (spDc presente o header).
        if (captura == null &&
            headerBearer != null &&
            headerBearer.isNotEmpty &&
            spDc != null &&
            spDc.isNotEmpty) {
          captura = SpotifyWebSession(
            accessToken: headerBearer,
            expiresAt: DateTime.now().add(const Duration(minutes: 50)),
            clientId: SpotifyWebMetadata.defaultClientId,
            clientVersion: clientVer ?? meta.clientVersion,
            spDc: spDc,
          );
        }

        if (captura != null) {
          var finalClientTok =
              (hookedClientTok != null && hookedClientTok.isNotEmpty)
                  ? hookedClientTok
                  : captura.clientToken;
          if (finalClientTok == null || finalClientTok.isEmpty) {
            if (cerrado || completer.isCompleted) return;
            try {
              final ct = await meta.fetchClientToken(
                client,
                overrideClientId: captura.clientId,
                overrideClientVersion: captura.clientVersion ?? clientVer,
              );
              if (cerrado || completer.isCompleted) return;
              finalClientTok = ct?.token;
            } catch (_) {}
          }
          if (cerrado || completer.isCompleted) return;
          final finalSession = SpotifyWebSession(
            accessToken: captura.accessToken,
            expiresAt: captura.expiresAt,
            clientId: captura.clientId ?? SpotifyWebMetadata.defaultClientId,
            clientToken: finalClientTok,
            clientVersion: captura.clientVersion ?? clientVer,
            spDc: spDc ?? captura.spDc,
          );
          if (!completer.isCompleted) {
            completer.complete(finalSession);
          }
          cerrarVentana();
          return;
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
      if (ownClient) client.close();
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

  static const String _jsHookWebPlayer = r'''
(() => {
  if (window.__neofyHooked) return;
  window.__neofyHooked = true;
  const checkTokenJson = (txt) => {
    try {
      const d = JSON.parse(txt);
      if (d && d.accessToken && d.isAnonymous === false) {
        window.__neofyTok = txt;
      }
    } catch (_) {}
  };
  const checkClientTokJson = (txt) => {
    try {
      const d = JSON.parse(txt);
      if (d && d.granted_token && d.granted_token.token) {
        window.__neofyClientTok = String(d.granted_token.token);
      }
    } catch (_) {}
  };
  const captureHeaderMap = (h) => {
    if (!h) return;
    window.__neofyHeaders = window.__neofyHeaders || {};
    const read = (k) => {
      try {
        if (typeof h.get === 'function') return h.get(k);
        for (const key of Object.keys(h)) {
          if (key.toLowerCase() === k) return h[key];
        }
      } catch (_) {}
      return null;
    };
    const auth = read('authorization');
    if (auth && auth.startsWith('Bearer ')) {
      window.__neofyHeaders.bearer = auth.slice(7).trim();
    }
    const ct = read('client-token');
    if (ct) window.__neofyClientTok = ct;
    const ver = read('spotify-app-version');
    if (ver) window.__neofyHeaders.appVersion = ver;
  };
  const origFetch = window.fetch;
  if (origFetch) {
    window.fetch = function(input, init) {
      try {
        const url = typeof input === 'string' ? input : (input && input.url) || '';
        if (init && init.headers) captureHeaderMap(init.headers);
        if (input && input.headers) captureHeaderMap(input.headers);
        const p = origFetch.apply(this, arguments);
        if (url.includes('/api/token') || url.includes('/get_access_token')) {
          p.then((r) => r && r.clone && r.clone().text().then(checkTokenJson).catch(() => {})).catch(() => {});
        } else if (url.includes('/v1/clienttoken')) {
          p.then((r) => r && r.clone && r.clone().text().then(checkClientTokJson).catch(() => {})).catch(() => {});
        }
        return p;
      } catch (_) {
        return origFetch.apply(this, arguments);
      }
    };
  }
  const origOpen = XMLHttpRequest.prototype.open;
  const origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
  const origSend = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function(method, url) {
    this.__neofyUrl = typeof url === 'string' ? url : String(url || '');
    return origOpen.apply(this, arguments);
  };
  XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
    try {
      const k = String(name || '').toLowerCase();
      window.__neofyHeaders = window.__neofyHeaders || {};
      if (k === 'authorization' && String(value).startsWith('Bearer ')) {
        window.__neofyHeaders.bearer = String(value).slice(7).trim();
      } else if (k === 'client-token' && value) {
        window.__neofyClientTok = String(value);
      } else if (k === 'spotify-app-version' && value) {
        window.__neofyHeaders.appVersion = String(value);
      }
    } catch (_) {}
    return origSetHeader.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function() {
    this.addEventListener('load', () => {
      try {
        const u = this.__neofyUrl || '';
        if (u.includes('/api/token') || u.includes('/get_access_token')) {
          checkTokenJson(this.responseText);
        } else if (u.includes('/v1/clienttoken')) {
          checkClientTokJson(this.responseText);
        }
      } catch (_) {}
    });
    return origSend.apply(this, arguments);
  };
})();
''';

  static const String _jsCapturaSesion = '''
(() => {
  const s = document.getElementById('session');
  const cfg = document.getElementById('appServerConfig');
  const h = window.__neofyHeaders || {};
  return JSON.stringify({
    host: window.location.hostname || '',
    session: s ? s.textContent : '',
    appServerConfig: cfg ? cfg.textContent : '',
    fetched: window.__neofyTok || '',
    clientToken: window.__neofyClientTok || '',
    headerBearer: h.bearer || '',
    headerAppVersion: h.appVersion || ''
  });
})()
''';

  static String? decodeClientVersionFromBase64(String b64) {
    try {
      final jsonStr = utf8.decode(base64.decode(base64.normalize(b64.trim())));
      final decoded = jsonDecode(jsonStr);
      if (decoded is Map) {
        final v = decoded['clientVersion']?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
    } catch (_) {}
    return null;
  }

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

  /// Parsea el JSON de `/api/token`, `#session` o `/get_access_token`
  /// validando que pertenezca a una cuenta real (`isAnonymous == false`).
  static SpotifyWebSession? parseSessionJson(
    String raw, {
    String? spDc,
    String? clientToken,
    String? clientVersion,
  }) {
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
        clientToken: clientToken,
        clientVersion: clientVersion,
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
    return parseSessionJson(
      m.group(1)!,
      spDc: spDc,
      clientVersion: SpotifyWebMetadata.extractClientVersionFromHtml(html),
    );
  }

  /// Refresca silenciosamente un token web usando la cookie `sp_dc` sin abrir
  /// ninguna ventana de navegador (protocolo `/api/token` + TOTP + `clienttoken`).
  ///
  /// Devuelve `null` si Spotify confirma sesion expirada/anonima (401/403 o
  /// `isAnonymous: true`) y relanza excepciones de red, timeout o errores 5xx/429
  /// para que el llamador pueda reintentar antes de invalidar la sesion.
  static Future<SpotifyWebSession?> refreshWithSpDc(
    http.Client client,
    String spDc, {
    SpotifyWebMetadata? metadata,
    String? overrideClientVersion,
  }) async {
    if (spDc.trim().isEmpty) return null;
    final cleanSpDc = spDc.trim();
    final meta = metadata ?? SpotifyWebMetadata();
    final headers = <String, String>{
      'Cookie': 'sp_dc=$cleanSpDc',
      'User-Agent': _uaDesktop,
      'Accept': 'application/json, text/html;q=0.9',
    };

    // 1. Camino moderno (Spotify Web Player 2026): GET /api/token con TOTP.
    // El `client-token` se obtiene bajo demanda en Pathfinder (o en WebView).
    final apiTok = await meta.requestApiToken(client, spDc: cleanSpDc);
    if (apiTok.statusCode == 200 && apiTok.json != null) {
      final j = apiTok.json!;
      if (j['isAnonymous'] == true) return null;
      final base = parseSessionJson(
        apiTok.rawBody,
        spDc: cleanSpDc,
        clientVersion: overrideClientVersion ?? meta.clientVersion,
      );
      if (base != null) {
        return SpotifyWebSession(
          accessToken: base.accessToken,
          expiresAt: base.expiresAt,
          clientId: base.clientId ?? SpotifyWebMetadata.defaultClientId,
          clientVersion: overrideClientVersion ?? meta.clientVersion,
          spDc: cleanSpDc,
        );
      }
    } else if (apiTok.statusCode == 401 || apiTok.statusCode == 403) {
      return null;
    } else if (apiTok.statusCode == 429 || apiTok.statusCode >= 500) {
      throw HttpException(
        'HTTP ${apiTok.statusCode} refrescando sesion web',
        uri: Uri.https('open.spotify.com', '/api/token'),
      );
    }

    // 2. Respaldo legacy (/get_access_token o #session en HTML si existe).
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
      final parsed = parseSessionJson(
        res.body,
        spDc: cleanSpDc,
        clientVersion: overrideClientVersion ?? meta.clientVersion,
      );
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
      return parseSessionFromHtml(page.body, spDc: cleanSpDc);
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
