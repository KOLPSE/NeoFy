import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_config.dart';
import '../core/auth.dart';
import '../core/comprobar_client_id.dart';
import '../core/settings.dart';
import '../core/temas.dart';
import 'movimiento.dart';
import 'texto_traducido.dart';

String _resumen(String id) => id.length <= 12
    ? id
    : '${id.substring(0, 6)}…${id.substring(id.length - 4)}';

@visibleForTesting
String resumenDeClientId(String id) => _resumen(id);

/// Qué se sabe del Client ID que hay en el campo.
enum EstadoClientId {
  vacio,
  escribiendo,
  formatoIncorrecto,
  comprobando,
  reconocido,
  desconocido,
  sinConexion,
}

/// Anchura desde la que la bienvenida pasa a dos columnas.
const double kAnchoDosColumnas = 900;

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.auth,
    required this.config,
    required this.onLoggedIn,
    this.comprobador = comprobarClientIdEnSpotify,
  });

  final SpotifyAuth auth;
  final AppConfig config;
  final Future<void> Function() onLoggedIn;

  /// Pregunta a Spotify si el Client ID existe (se sustituye en las pruebas).
  final ComprobadorClientId comprobador;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _busy = false;
  String? _error;

  final _clientIdCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  bool _guardando = false;
  late bool _pasosAbiertos;
  EstadoClientId _estado = EstadoClientId.vacio;
  int _comprobacion = 0;
  Timer? _copiadoTimer;
  bool _copiado = false;

  static const _redirect = 'http://127.0.0.1:$kRedirectPort/callback';

  static const _panel = 'https://developer.spotify.com/dashboard';

  @override
  void initState() {
    super.initState();
    _clientIdCtrl.text = widget.config.clientId;
    _pasosAbiertos = widget.config.clientId.isEmpty;
    _clientIdCtrl.addListener(_alEscribir);
    if (_pasosAbiertos) {
      _evaluar();
    }
  }

  @override
  void dispose() {
    _copiadoTimer?.cancel();
    _clientIdCtrl.removeListener(_alEscribir);
    _clientIdCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  String get _texto => _clientIdCtrl.text.trim();

  void _alEscribir() => _evaluar();

  /// Clasifica lo escrito y, si parece un Client ID, lo comprueba en Spotify.
  void _evaluar() {
    final texto = _texto;
    final id = ++_comprobacion;
    EstadoClientId nuevo;
    if (texto.isEmpty) {
      nuevo = EstadoClientId.vacio;
    } else if (esClientIdValido(texto)) {
      nuevo = EstadoClientId.comprobando;
    } else if (texto.length > 32 ||
        !RegExp(r'^[0-9a-fA-F]+$').hasMatch(texto)) {
      nuevo = EstadoClientId.formatoIncorrecto;
    } else {
      nuevo = EstadoClientId.escribiendo;
    }
    if (nuevo != _estado) {
      if (mounted) setState(() => _estado = nuevo);
    }
    if (nuevo != EstadoClientId.comprobando) return;
    unawaited(() async {
      final res = await widget.comprobador(texto);
      if (!mounted || id != _comprobacion) return;
      setState(() {
        _estado = switch (res) {
          ResultadoClientId.reconocido => EstadoClientId.reconocido,
          ResultadoClientId.desconocido => EstadoClientId.desconocido,
          ResultadoClientId.sinConexion => EstadoClientId.sinConexion,
        };
      });
    }());
  }

  bool get _puedeGuardar =>
      !_guardando &&
      (_estado == EstadoClientId.reconocido ||
          _estado == EstadoClientId.sinConexion);

  Future<void> _guardarClientId() async {
    if (!_puedeGuardar) return;
    final valor = _texto;
    setState(() => _guardando = true);
    final anterior = widget.config.clientId;
    // save() escribe lo que hay en config.clientId: se asigna antes y, si la
    // escritura falla, se restaura para no dejar en memoria un ID no guardado.
    widget.config.clientId = valor;
    try {
      await widget.config.save();
    } catch (_) {
      widget.config.clientId = anterior;
      if (!mounted) return;
      setState(() => _guardando = false);
      return;
    }
    if (!mounted) return;
    setState(() {
      _guardando = false;
      _pasosAbiertos = false;
      _error = null;
    });
  }

  Future<void> _olvidarClientId() async {
    widget.config.clientId = '';
    await widget.config.save();
    if (!mounted) return;
    _clientIdCtrl.clear();
    setState(() {
      _pasosAbiertos = true;
      _error = null;
    });
  }

  Future<void> _copiarRedirect() async {
    await Clipboard.setData(const ClipboardData(text: _redirect));
    if (!mounted) return;
    setState(() => _copiado = true);
    _copiadoTimer?.cancel();
    _copiadoTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copiado = false);
    });
  }

  Future<void> _pegar() async {
    final d = await Clipboard.getData('text/plain');
    final t = d?.text?.trim();
    if (t != null && t.isNotEmpty) _clientIdCtrl.text = t;
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.login();
      await widget.onLoggedIn();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loginWeb() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.loginWithWeb();
      await widget.onLoggedIn();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final configurada = widget.config.clientId.isNotEmpty;

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, caja) {
          final ancho = caja.maxWidth >= kAnchoDosColumnas;
          final margen = ancho ? 56.0 : (caja.maxWidth < 420 ? 16.0 : 28.0);
          final marca = _bloqueDeMarca(theme, grande: ancho);
          final gratis = _bloqueGratis(theme);
          final tarjeta = _tarjetaDeLaApp(theme, configurada);
          return Scrollbar(
            controller: _scrollCtrl,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _scrollCtrl,
              padding: EdgeInsets.symmetric(horizontal: margen, vertical: 32),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0, caja.maxHeight - 64),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: ancho ? 1040 : 540),
                    child: ancho
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                flex: 5,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    marca,
                                    const SizedBox(height: 40),
                                    gratis,
                                  ],
                                ),
                              ),
                              const SizedBox(width: 64),
                              Expanded(flex: 6, child: tarjeta),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              marca,
                              const SizedBox(height: 28),
                              tarjeta,
                              const SizedBox(height: 28),
                              gratis,
                            ],
                          ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _bloqueDeMarca(ThemeData theme, {required bool grande}) {
    final lado = grande ? 64.0 : 44.0;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Image.asset(
              'assets/neofy.png',
              width: lado,
              height: lado,
              cacheWidth: (lado * dpr).round(),
              cacheHeight: (lado * dpr).round(),
              excludeFromSemantics: true,
            ),
            SizedBox(width: grande ? 20 : 14),
            Expanded(
              child: ValueListenableBuilder<bool>(
                valueListenable: modoPreview,
                builder: (context, enPreview, _) => Text(
                  nombreVentanaNeoFy(preview: enPreview),
                  style: (grande
                          ? theme.textTheme.displaySmall
                          : theme.textTheme.headlineSmall)
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: grande ? 20 : 12),
        T(
          'Toda tu música de Spotify en un cliente nativo y optimizado para el día a día sin perder funciones por el camino',
          style: (grande ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium)
              ?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
        ),
      ],
    );
  }

  /// Camino corto para quien solo tiene Spotify Free: entra sin crear app.
  Widget _bloqueGratis(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        T('¿Solo tienes Spotify Free?', style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        T(
          'Con Spotify Premium se usa reproducción oficial directa; con Spotify '
          'Free, NeoFy conserva tu biblioteca y reproduce tus pistas.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: _busy ? null : _loginWeb,
          icon: const Icon(Icons.public, size: 18),
          label: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: T('Entrar con Spotify Free (sin Client ID)'),
          ),
        ),
      ],
    );
  }

  Widget _tarjetaDeLaApp(ThemeData theme, bool configurada) {
    final esquema = theme.colorScheme;
    final radio = EstiloNeoFy.de(context).radio + 4;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: esquema.surfaceContainerLow,
        borderRadius: BorderRadius.circular(radio),
        border: Border.all(color: esquema.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.key, size: 20, color: esquema.primary),
              const SizedBox(width: 10),
              Expanded(
                child: T('Tu app de Spotify', style: theme.textTheme.titleMedium),
              ),
              if (configurada && !_pasosAbiertos)
                TextButton(
                  onPressed: () => setState(() {
                    _pasosAbiertos = true;
                    _evaluar();
                  }),
                  child: T('Cambiar'),
                ),
            ],
          ),
          const SizedBox(height: 20),
          if (configurada && !_pasosAbiertos)
            _appLista(theme)
          else
            _pasos(theme, configurada),
        ],
      ),
    );
  }

  /// Client ID guardado: queda el botón de entrar como única acción principal.
  Widget _appLista(ThemeData theme) {
    final esquema = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.check_circle, size: 18, color: esquema.primary),
            const SizedBox(width: 10),
            Expanded(
              child: T(
                'Client ID guardado: ${_resumen(widget.config.clientId)}',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _busy ? null : _login,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.login),
          label: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: T(_busy ? 'Esperando al navegador…' : 'Iniciar sesión con Spotify'),
          ),
        ),
        const SizedBox(height: 10),
        T(
          'Solo la primera vez pide enlazar dos veces.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: esquema.onSurfaceVariant,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          SelectableText(
            _error!,
            style: theme.textTheme.bodySmall?.copyWith(color: esquema.error),
          ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.center,
          child: TextButton.icon(
            onPressed: _olvidarClientId,
            icon: const Icon(Icons.delete_outline, size: 16),
            label: T('Olvidar el Client ID guardado'),
          ),
        ),
      ],
    );
  }

  Widget _pasos(ThemeData theme, bool configurada) {
    final esquema = theme.colorScheme;
    final pasos = <_DatosPaso>[
      _DatosPaso(
        titulo: 'Crea una app en el panel de Spotify',
        detalle: 'Pulsa «Create app» y marca «Web API». El nombre y la descripción dan igual.',
        contenido: Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => launchUrl(
              Uri.parse(_panel),
              mode: LaunchMode.externalApplication,
            ),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: T('Abrir el panel'),
          ),
        ),
      ),
      _DatosPaso(
        titulo: 'Añade este Redirect URI',
        detalle: 'Pégalo tal cual, con 127.0.0.1: Spotify ya no acepta «localhost».',
        contenido: _cajaRedirect(theme),
      ),
      _DatosPaso(
        titulo: 'Copia el Client ID',
        detalle: 'Está en «Settings», arriba del todo. No copies el Client Secret.',
        contenido: _campoClientId(theme, configurada),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        T(
          'Para reproducir con tu cuenta Premium, Spotify pide una app propia. Se crea una sola vez.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: esquema.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 24),
        for (var i = 0; i < pasos.length; i++)
          _FilaPaso(
            numero: i + 1,
            datos: pasos[i],
            ultimo: i == pasos.length - 1,
          ),
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _puedeGuardar ? _guardarClientId : null,
            icon: _guardando
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check, size: 18),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: T('Guardar y continuar'),
            ),
          ),
        ),
        if (configurada) ...[
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              TextButton(
                onPressed: _guardando
                    ? null
                    : () => setState(() => _pasosAbiertos = false),
                child: T('Cancelar'),
              ),
              TextButton.icon(
                onPressed: _guardando ? null : _olvidarClientId,
                icon: const Icon(Icons.delete_outline, size: 16),
                label: T('Olvidar el Client ID guardado'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _cajaRedirect(ThemeData theme) {
    final esquema = theme.colorScheme;
    final radio = math.max(0.0, EstiloNeoFy.de(context).radio - 4);
    return Container(
      padding: const EdgeInsets.only(left: 14),
      decoration: BoxDecoration(
        color: esquema.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(radio),
        border: Border.all(color: esquema.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              _redirect,
              style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
            ),
          ),
          Tooltip(
            richMessage: WidgetSpan(
              child: T(_copiado ? 'Copiado' : 'Copiar'),
            ),
            child: IconButton(
              icon: Icon(
                _copiado ? Icons.check : Icons.copy,
                size: 16,
                color: _copiado ? esquema.primary : null,
              ),
              onPressed: _copiarRedirect,
            ),
          ),
        ],
      ),
    );
  }

  Widget _campoClientId(ThemeData theme, bool configurada) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReaccionFluida(
          error: true,
          cambio: switch (_estado) {
            EstadoClientId.formatoIncorrecto || EstadoClientId.desconocido => 1,
            _ => 0,
          },
          child: CampoTextoTraducido(
          controller: _clientIdCtrl,
          // En ventanas estrechas, enfocar el campo desplazaría la marca fuera de vista.
          autofocus: !configurada &&
              MediaQuery.sizeOf(context).width >= kAnchoDosColumnas,
          label: '',
          hint: 'Pega aquí tu Client ID',
          isDense: false,
          suffixIcon: Tooltip(
            richMessage: const WidgetSpan(child: T('Pegar')),
            child: IconButton(
              icon: const Icon(Icons.content_paste, size: 18),
              onPressed: _pegar,
            ),
          ),
          onSubmitted: (_) => _guardarClientId(),
        )),
        const SizedBox(height: 8),
        _EstadoDelCampo(estado: _estado, longitud: _texto.length),
      ],
    );
  }

}

class _DatosPaso {
  const _DatosPaso({
    required this.titulo,
    required this.detalle,
    required this.contenido,
  });

  final String titulo;
  final String detalle;
  final Widget contenido;
}

/// Un paso con su número y la línea que lo une con el siguiente.
class _FilaPaso extends StatelessWidget {
  const _FilaPaso({
    required this.numero,
    required this.datos,
    required this.ultimo,
  });

  final int numero;
  final _DatosPaso datos;
  final bool ultimo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final esquema = theme.colorScheme;
    const lado = 28.0;
    return Stack(
      children: [
        if (!ultimo)
          Positioned(
            left: lado / 2 - 1,
            top: lado + 6,
            bottom: 6,
            width: 2,
            child: ColoredBox(color: esquema.outlineVariant),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: lado,
              height: lado,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: esquema.primaryContainer,
              ),
              child: Text(
                '$numero',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: esquema.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: ultimo ? 0 : 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: T(datos.titulo, style: theme.textTheme.titleSmall),
                    ),
                    const SizedBox(height: 4),
                    T(
                      datos.detalle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: esquema.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    datos.contenido,
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Línea bajo el campo: dice si el Client ID vale, con su icono y color.
class _EstadoDelCampo extends StatelessWidget {
  const _EstadoDelCampo({required this.estado, required this.longitud});

  final EstadoClientId estado;
  final int longitud;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final esquema = theme.colorScheme;
    final (Widget? icono, String? mensaje, Color color) = switch (estado) {
      EstadoClientId.vacio || EstadoClientId.escribiendo => (
        null,
        null,
        esquema.onSurfaceVariant,
      ),
      EstadoClientId.formatoIncorrecto => (
        Icon(Icons.error, size: 16, color: esquema.error),
        'Un Client ID son 32 caracteres, solo números y letras de la A a la F. '
            'Revisa que lo hayas copiado entero.',
        esquema.error,
      ),
      EstadoClientId.comprobando => (
        const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        'Comprobando con Spotify…',
        esquema.onSurfaceVariant,
      ),
      EstadoClientId.reconocido => (
        Icon(Icons.check_circle, size: 16, color: esquema.primary),
        'Spotify reconoce esta app.',
        esquema.primary,
      ),
      EstadoClientId.desconocido => (
        Icon(Icons.error, size: 16, color: esquema.error),
        'Spotify no conoce este Client ID. Cópialo de nuevo desde tu app.',
        esquema.error,
      ),
      EstadoClientId.sinConexion => (
        Icon(Icons.info, size: 16, color: esquema.onSurfaceVariant),
        'No se pudo comprobar ahora. Puedes continuar: se verificará al iniciar sesión.',
        esquema.onSurfaceVariant,
      ),
    };

    final contador = estado == EstadoClientId.escribiendo ||
        estado == EstadoClientId.formatoIncorrecto && longitud <= 32;

    return AnimatedSize(
      duration: const Duration(milliseconds: 160),
      alignment: Alignment.topLeft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icono != null) ...[
            Padding(padding: const EdgeInsets.only(top: 2), child: icono),
            const SizedBox(width: 8),
          ],
          if (mensaje != null)
            Expanded(
              child: T(
                mensaje,
                style: theme.textTheme.bodySmall?.copyWith(color: color, height: 1.35),
              ),
            )
          else
            const Expanded(child: SizedBox.shrink()),
          if (contador || estado == EstadoClientId.escribiendo)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                '$longitud/32',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: esquema.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
