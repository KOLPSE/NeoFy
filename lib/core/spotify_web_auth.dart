import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'app_config.dart';
import 'idiomas_spotify.dart';
import 'spotify_pathfinder.dart';
import 'traducciones_ui.dart';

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

/// Fabrica inyectable para pruebas de integracion sobre [WebviewWindow].
typedef WebviewFactory = Future<Webview> Function(CreateConfiguration config);

/// Login interactivo bajo demanda sobre `open.spotify.com` usando WebView
/// nativo del sistema (`WebKitGTK` en Linux / `WebView2` en Windows).
///
/// La ventana se destruye en cuanto captura la sesion para mantener 0 MB de RAM
/// de navegador en reposo.
class SpotifyWebAuth {
  SpotifyWebAuth({this.idiomaPreferido = kIdiomaSistema});

  final String idiomaPreferido;

  String _texto(String original) =>
      buscarTraduccionUiFijada(
        codigoIdiomaDeLocale(localeSpotifyEfectivo(idiomaPreferido)),
        original,
      ) ?? original;

  static const String _loginUrl =
      'https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F';

  static const String _uaDesktop =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

  static const MethodChannel _webviewChannel = MethodChannel('webview_window');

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
  /// y la cookie `sp_dc` cuando esta disponible, y cierra el WebView inmediatamente.
  Future<SpotifyWebSession> capturarSesion({
    Duration timeout = const Duration(minutes: 5),
    http.Client? httpClient,
    SpotifyWebMetadata? metadata,
    WebviewFactory? webviewFactory,
    Future<List<dynamic>?> Function(Webview webview)? rawCookieReader,
    Duration pollInterval = const Duration(milliseconds: 500),
    Duration activeFetchCooldown = const Duration(seconds: 3),
  }) async {
    if (webviewFactory == null && !await WebviewWindow.isWebviewAvailable()) {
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
    final meta = metadata ?? SpotifyWebMetadata(carpeta: cacheDir);
    await meta.cargarCacheDiscoSiExiste();

    final config = CreateConfiguration(
      windowWidth: 960,
      windowHeight: 720,
      title: _texto('Iniciar sesión en Spotify · NeoFy'),
      userDataFolderWindows: webDataDir.path,
    );
    final webview = webviewFactory != null
        ? await webviewFactory(config)
        : await WebviewWindow.create(configuration: config);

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
              _texto('Se cerró la ventana antes de completar el inicio de sesión.'),
            ),
          );
        }
      }),
    );

    watchdog = Timer(timeout, () {
      if (!completer.isCompleted) {
        completer.completeError(
          SpotifyWebAuthException(_texto('Se agotó el tiempo esperando el login web.')),
        );
      }
      cerrarVentana();
    });

    try {
      webview.addScriptToExecuteOnDocumentCreated(_jsHookWebPlayer);
    } catch (_) {}
    webview.launch(_loginUrl);

    var verificandoTick = false;
    var ultimoFetchActivo = DateTime.fromMillisecondsSinceEpoch(0);
    var ultimoRefreshSpDc = DateTime.fromMillisecondsSinceEpoch(0);
    var ultimoHref = '';
    var necesitaRefrescoTotp = false;
    int? overrideServerSec;
    String? ultimoActiveTokProcesado;
    String? ultimoBearerRechazado;
    SpotifyWebSession? capturaPendienteSinSpDc;
    var ticksEsperandoSpDc = 0;
    const maxTicksEsperandoSpDc = 6;

    poller = Timer.periodic(pollInterval, (_) async {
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

        final href = mapa['href']?.toString() ?? '';
        if (href.isNotEmpty && href != ultimoHref) {
          ultimoHref = href;
          ultimoFetchActivo = DateTime.fromMillisecondsSinceEpoch(0);
        }

        final sessionRaw = mapa['session']?.toString();
        final fetchedRaw = mapa['fetched']?.toString();
        final hookedClientTok = mapa['clientToken']?.toString().trim();
        final appServerCfgRaw = mapa['appServerConfig']?.toString();
        final headerBearer = mapa['headerBearer']?.toString().trim();
        final headerAppVersion = mapa['headerAppVersion']?.toString().trim();
        final activeTokPending = mapa['activeTokPending'] == true;
        final activeTokStatus = (mapa['activeTokStatus'] as num?)?.toInt();
        final activeTokBody = mapa['activeTokBody']?.toString();

        String? clientVer = (headerAppVersion != null &&
                headerAppVersion.isNotEmpty)
            ? headerAppVersion
            : null;
        if (clientVer == null &&
            appServerCfgRaw != null &&
            appServerCfgRaw.isNotEmpty) {
          clientVer = decodeClientVersionFromBase64(appServerCfgRaw);
        }

        final spDc = await extraerSpDc(
          webview,
          rawCookieReader: rawCookieReader,
        );
        if (cerrado || completer.isCompleted) return;

        SpotifyWebSession? captura = capturaPendienteSinSpDc;
        if (captura == null && sessionRaw != null && sessionRaw.isNotEmpty) {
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
        if (captura == null &&
            activeTokStatus == 200 &&
            activeTokBody != null &&
            activeTokBody.isNotEmpty) {
          captura = parseSessionJson(
            activeTokBody,
            spDc: spDc,
            clientVersion: clientVer,
          );
        }

        // Respaldo 1: ejecutar fetch('/api/token?...', {credentials:'include'})
        // directamente desde open.spotify.com para usar cookies HttpOnly nativas
        // de WebView2 aunque getAllCookies() o el hook inicial fallaran.
        if (captura == null && !activeTokPending) {
          final firmaActive = '$activeTokStatus:${activeTokBody ?? ''}';
          if (activeTokStatus == 400 && firmaActive != ultimoActiveTokProcesado) {
            ultimoActiveTokProcesado = firmaActive;
            necesitaRefrescoTotp = true;
          }
          final ahora = DateTime.now();
          final tocaFetchActivo =
              necesitaRefrescoTotp ||
              ahora.difference(ultimoFetchActivo) >= activeFetchCooldown;
          if (tocaFetchActivo) {
            if (necesitaRefrescoTotp) {
              necesitaRefrescoTotp = false;
              try {
                await meta.refreshFromWeb(client, force: true);
                overrideServerSec = await meta.fetchServerTimeSeconds(client);
              } catch (_) {}
              if (cerrado || completer.isCompleted) return;
            }
            ultimoFetchActivo = DateTime.now();
            final uri = meta.buildApiTokenUri(
              overrideServerSec: overrideServerSec,
            );
            final rutaRelativa = '/api/token?${uri.query}';
            try {
              await webview.evaluateJavaScript(
                'window.__neofyFetchToken && window.__neofyFetchToken(${jsonEncode(rutaRelativa)});',
              );
            } catch (_) {}
            if (cerrado || completer.isCompleted) return;
          }
        }

        // Respaldo 2: si tenemos cookie sp_dc, solicitar /api/token en Dart.
        if (captura == null &&
            spDc != null &&
            spDc.isNotEmpty &&
            DateTime.now().difference(ultimoRefreshSpDc) >=
                activeFetchCooldown) {
          ultimoRefreshSpDc = DateTime.now();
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

        // Respaldo 3: hook capturo Bearer autenticado en Pathfinder/Web API;
        // con sp_dc se acepta directo, sin sp_dc se valida que no sea anonimo.
        if (captura == null &&
            headerBearer != null &&
            headerBearer.isNotEmpty) {
          if (spDc != null && spDc.isNotEmpty) {
            captura = SpotifyWebSession(
              accessToken: headerBearer,
              expiresAt: DateTime.now().add(const Duration(minutes: 50)),
              clientId: SpotifyWebMetadata.defaultClientId,
              clientToken: hookedClientTok,
              clientVersion: clientVer ?? meta.clientVersion,
              spDc: spDc,
            );
          } else if (headerBearer != ultimoBearerRechazado) {
            final verificado = await verificarTokenUsuarioWeb(
              client,
              headerBearer,
              clientToken: hookedClientTok,
              clientVersion: clientVer ?? meta.clientVersion,
              metadata: meta,
            );
            if (cerrado || completer.isCompleted) return;
            if (verificado != null) {
              captura = verificado;
            } else {
              ultimoBearerRechazado = headerBearer;
            }
          }
        }

        if (captura != null) {
          final tieneSpDc =
              (spDc != null && spDc.isNotEmpty) ||
              (captura.spDc != null && captura.spDc!.isNotEmpty);
          if (!tieneSpDc && ticksEsperandoSpDc < maxTicksEsperandoSpDc) {
            capturaPendienteSinSpDc = captura;
            ticksEsperandoSpDc++;
            return;
          }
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

  /// Extrae `sp_dc` tolerando fallos de [Webview.getAllCookies] en Windows WebView2
  /// (por cookies de terceros con campo `expires` fuera de rango en `cookie.dart`).
  static Future<String?> extraerSpDc(
    Webview webview, {
    Future<List<dynamic>?> Function(Webview webview)? rawCookieReader,
  }) async {
    try {
      final cookies = await webview.getAllCookies();
      final spDc = extraerSpDcDeRaw([
        for (final c in cookies)
          {'name': c.name, 'value': c.value, 'domain': c.domain},
      ]);
      if (spDc != null) return spDc;
    } catch (_) {}

    try {
      final raw = rawCookieReader != null
          ? await rawCookieReader(webview)
          : await _leerCookiesCrudasPorCanal(webview);
      return extraerSpDcDeRaw(raw);
    } catch (_) {
      return null;
    }
  }

  /// Extrae `sp_dc` de mapas crudos devueltos por el MethodChannel nativo sin
  /// convertir `expires` a `DateTime`.
  static String? extraerSpDcDeRaw(Iterable<dynamic>? rawCookies) {
    if (rawCookies == null) return null;
    for (final item in rawCookies) {
      if (item is! Map) continue;
      final name = _sinNulos(item['name']);
      final value = _sinNulos(item['value']);
      final domain = _sinNulos(item['domain']);
      if (name == 'sp_dc' &&
          value.isNotEmpty &&
          domain.contains('spotify.com')) {
        return value;
      }
    }
    return null;
  }

  /// En Windows el plugin incluye en cada texto el nulo final de la cadena C:
  /// el nombre llega como `sp_dc\u0000` y no coincide con `sp_dc`.
  static String _sinNulos(Object? texto) =>
      texto?.toString().replaceAll('\u0000', '') ?? '';

  /// Lee `sp_dc` del perfil web que ya guarda NeoFy, sin mostrar ventana ni
  /// cargar ninguna página. Sirve a las sesiones que se guardaron sin ella y
  /// que, al caducar el token, dejaban la biblioteca sin acceso.
  static Future<String?> recuperarSpDcGuardada({
    WebviewFactory? webviewFactory,
    Directory? perfil,
  }) async {
    // En Linux el WebView no guarda cookies en disco y no se puede crear oculto.
    if (webviewFactory == null && !Platform.isWindows) return null;
    Webview? webview;
    try {
      final dir = perfil ?? _webDataDir();
      if (!dir.existsSync()) return null;
      if (webviewFactory == null && !await WebviewWindow.isWebviewAvailable()) {
        return null;
      }
      final config = CreateConfiguration(
        userDataFolderWindows: dir.path,
        openHidden: true,
      );
      webview = await (webviewFactory != null
              ? webviewFactory(config)
              : WebviewWindow.create(configuration: config))
          .timeout(const Duration(seconds: 15));
      return await extraerSpDc(webview).timeout(const Duration(seconds: 5));
    } catch (_) {
      return null;
    } finally {
      try {
        webview?.close();
      } catch (_) {}
    }
  }

  static Future<List<dynamic>?> _leerCookiesCrudasPorCanal(
    Webview webview,
  ) async {
    final dynamic dyn = webview;
    final Object? viewId = dyn.viewId;
    if (viewId is! int) return null;
    return _webviewChannel.invokeListMethod<dynamic>('getAllCookies', {
      'viewId': viewId,
    });
  }

  /// Confirma que un `Bearer` interceptado corresponde a una cuenta autenticada
  /// real consultando `profileAttributes` en Pathfinder cuando `sp_dc` no esta.
  static Future<SpotifyWebSession?> verificarTokenUsuarioWeb(
    http.Client client,
    String bearer, {
    String? clientToken,
    String? clientVersion,
    SpotifyWebMetadata? metadata,
  }) async {
    final cleanBearer = bearer.trim();
    if (cleanBearer.isEmpty) return null;
    final meta = metadata ?? SpotifyWebMetadata(carpeta: cacheDir);
    var ct = clientToken?.trim();
    if (ct == null || ct.isEmpty) {
      try {
        final fetched = await meta.fetchClientToken(
          client,
          overrideClientVersion: clientVersion,
        );
        ct = fetched?.token;
      } catch (_) {}
    }
    final pathfinder = SpotifyPathfinderClient(
      client: client,
      getUserWebToken: ({bool forceRefresh = false}) async =>
          forceRefresh ? null : cleanBearer,
      getClientToken: () => ct,
      getClientTokenExpiresAt: () => null,
      saveClientToken: (tok, _) => ct = tok,
      getClientVersion: () => clientVersion ?? meta.clientVersion,
      metadata: meta,
      autoAnonymousForPublic: false,
    );
    try {
      final profile = await pathfinder.meProfile();
      final id = profile['id']?.toString().trim() ?? '';
      if (id.isEmpty) return null;
      return SpotifyWebSession(
        accessToken: cleanBearer,
        expiresAt: DateTime.now().add(const Duration(minutes: 50)),
        clientId: SpotifyWebMetadata.defaultClientId,
        clientToken: ct,
        clientVersion: clientVersion ?? meta.clientVersion,
      );
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static const String jsHookScript = _jsHookWebPlayer;

  @visibleForTesting
  static const String jsCapturaScript = _jsCapturaSesion;

  static const String _jsHookWebPlayer = r'''
(() => {
  if (!window.__neofyFetchToken) {
    window.__neofyFetchToken = function(url) {
      try {
        if (window.__neofyActiveTokPending) return;
        window.__neofyActiveTokPending = true;
        window.__neofyActiveTokRes = null;
        fetch(url, { credentials: 'include' })
          .then((r) => r.text().then((txt) => {
            window.__neofyActiveTokRes = { status: r.status || 0, body: txt || '' };
            window.__neofyActiveTokPending = false;
            try {
              const d = JSON.parse(txt);
              if (r.status === 200 && d && d.accessToken && d.isAnonymous === false) {
                window.__neofyTok = txt;
              }
            } catch (_) {}
          }))
          .catch((e) => {
            window.__neofyActiveTokRes = { status: 0, body: '', error: String(e || '') };
            window.__neofyActiveTokPending = false;
          });
      } catch (e) {
        window.__neofyActiveTokRes = { status: 0, body: '', error: String(e || '') };
        window.__neofyActiveTokPending = false;
      }
    };
  }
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

  static const String _jsCapturaSesion = r'''
(() => {
  try {
    const s = document.getElementById('session');
    const cfg = document.getElementById('appServerConfig');
    const h = window.__neofyHeaders || {};
    const active = window.__neofyActiveTokRes || null;
    return JSON.stringify({
      host: (window.location && window.location.hostname) || '',
      href: (window.location && window.location.href) || '',
      session: s ? s.textContent : '',
      appServerConfig: cfg ? cfg.textContent : '',
      fetched: window.__neofyTok || '',
      clientToken: window.__neofyClientTok || '',
      headerBearer: h.bearer || '',
      headerAppVersion: h.appVersion || '',
      activeTokPending: Boolean(window.__neofyActiveTokPending),
      activeTokStatus: active ? (active.status || 0) : null,
      activeTokBody: active ? (active.body || '') : ''
    });
  } catch (e) {
    return JSON.stringify({ host: '' });
  }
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
    final meta = metadata ?? SpotifyWebMetadata(carpeta: cacheDir);
    final headers = <String, String>{
      'Cookie': 'sp_dc=$cleanSpDc',
      'User-Agent': _uaDesktop,
      'Accept': 'application/json, text/html;q=0.9',
    };

    // 1. Camino moderno (Spotify Web Player 2026): GET /api/token con TOTP.
    // El `client-token` se obtiene bajo demanda en Pathfinder (o en WebView).
    // Solo `/api/token` autoriza cerrar sesion (401/403 o `isAnonymous: true`).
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

    // 2. Respaldo legacy: Spotify bloquea `/get_access_token` con 403 (54113) y
    // retiro `<script id="session">` de la portada. Si no devuelve una sesion
    // valida, nunca se interpreta como caducidad para no borrar `sp_dc`.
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
    }

    final page = await client
        .get(Uri.https('open.spotify.com', '/'), headers: headers)
        .timeout(const Duration(seconds: 10));
    if (page.statusCode == 200) {
      final parsed = parseSessionFromHtml(page.body, spDc: cleanSpDc);
      if (parsed != null) return parsed;
    }
    throw HttpException(
      'HTTP ${apiTok.statusCode} refrescando sesion web (sin respaldo valido)',
      uri: Uri.https('open.spotify.com', '/api/token'),
    );
  }
}
