import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_config.dart';
import '../core/auth.dart';
import '../core/settings.dart';
import 'texto_traducido.dart';

String _resumen(String id) => id.length <= 12
    ? id
    : '${id.substring(0, 6)}…${id.substring(id.length - 4)}';

@visibleForTesting
String resumenDeClientId(String id) => _resumen(id);

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.auth,
    required this.config,
    required this.onLoggedIn,
  });

  final SpotifyAuth auth;
  final AppConfig config;
  final Future<void> Function() onLoggedIn;


  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _busy = false;
  String? _error;

  final _clientIdCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  String? _errorClientId;
  bool _guardando = false;
  late bool _pasosAbiertos;

  static const _redirect = 'http://127.0.0.1:$kRedirectPort/callback';

  static const _panel = 'https://developer.spotify.com/dashboard';

  @override
  void initState() {
    super.initState();
    _clientIdCtrl.text = widget.config.clientId;
    _pasosAbiertos = widget.config.clientId.isEmpty;
  }

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _guardarClientId() async {
    final valor = _clientIdCtrl.text.trim();
    if (!RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(valor)) {
      setState(() => _errorClientId =
          'Un Client ID son 32 caracteres hexadecimales. Revisa que lo hayas '
          'copiado entero y que no sea el Client Secret.');
      return;
    }
    setState(() {
      _errorClientId = null;
      _guardando = true;
    });
    widget.config.clientId = valor;
    await widget.config.save();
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
      _errorClientId = null;
      _pasosAbiertos = true;
      _error = null;
    });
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
      body: Scrollbar(
        controller: _scrollCtrl,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _scrollCtrl,
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Image.asset(
                        'assets/neofy.png',
                        width: 44,
                        height: 44,
                        cacheWidth:
                            (44 * MediaQuery.devicePixelRatioOf(context)).round(),
                        cacheHeight:
                            (44 * MediaQuery.devicePixelRatioOf(context)).round(),
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: ValueListenableBuilder<bool>(
                          valueListenable: modoPreview,
                          builder: (context, enPreview, _) => Text(
                            nombreVentanaNeoFy(preview: enPreview),
                            style: theme.textTheme.headlineSmall,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  T(
                    'Toda tu música de Spotify en un cliente nativo y optimizado para el día a día sin perder funciones por el camino',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 18),
                  _bloqueDeSesion(theme, configurada),
                  const SizedBox(height: 18),
                  _bloqueDeLaApp(theme, configurada),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bloqueDeLaApp(ThemeData theme, bool configurada) {
    return Card(
      color: theme.colorScheme.surfaceContainerHighest,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.key,
                    size: 18, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: T('Tu app de Spotify',
                      style: theme.textTheme.titleSmall),
                ),
                if (configurada && !_pasosAbiertos)
                  TextButton(
                    onPressed: () => setState(() => _pasosAbiertos = true),
                    child: T('Cambiar'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (configurada && !_pasosAbiertos)
              Row(
                children: [
                  Icon(Icons.check_circle,
                      size: 16, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: T(
                      'Client ID guardado: '
                      '${_resumen(widget.config.clientId)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              )
            else
              _pasos(theme, configurada),
          ],
        ),
      ),
    );
  }

  Widget _pasos(ThemeData theme, bool configurada) {
    Widget paso(int n, String titulo, Widget contenido) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Text('$n',
                    style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T(titulo, style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 6),
                    contenido,
                  ],
                ),
              ),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        T(
          'Por cómo funciona Spotify, cada usuario necesita crear su propia app y autorizarla: '
          'NeoFy no viene configurada. No te preocupes, es rápido y solo hay que hacerlo una vez.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        paso(
            1,
            'Crea una app en el panel de Spotify y marca «Web API».',
            OutlinedButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(_panel),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: T('Abrir el panel'),
            )),
        paso(
            2,
            'Pon este Redirect URI, exactamente así: 127.0.0.1.',
            Row(
              children: [
                Expanded(
                  child: SelectableText(_redirect,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(fontFamily: 'monospace')),
                ),
                IconButton(
                  tooltip: 'Copiar',
                  icon: const Icon(Icons.copy, size: 16),
                  onPressed: () =>
                      Clipboard.setData(const ClipboardData(text: _redirect)),
                ),
              ],
            )),
        paso(
            3,
            'Copia el Client ID de tu app y pégalo aquí.',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CampoTextoTraducido(
                  controller: _clientIdCtrl,
                  autofocus: !configurada,
                  label: '',
                  hint: '32 caracteres, letras y números',
                  errorText: _errorClientId,
                  suffixIcon: IconButton(
                    tooltip: 'Pegar',
                    icon: const Icon(Icons.content_paste, size: 18),
                    onPressed: () async {
                      final d = await Clipboard.getData('text/plain');
                      final t = d?.text?.trim();
                      if (t != null && t.isNotEmpty) _clientIdCtrl.text = t;
                    },
                  ),
                  onSubmitted: (_) => _guardarClientId(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: _guardando ? null : _guardarClientId,
                      icon: _guardando
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.check, size: 18),
                      label: T('Guardar y continuar'),
                    ),
                    if (configurada)
                      TextButton(
                        onPressed: _guardando
                            ? null
                            : () => setState(() => _pasosAbiertos = false),
                        child: T('Cancelar'),
                      ),
                  ],
                ),
                if (configurada) ...[
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: _guardando ? null : _olvidarClientId,
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: T('Olvidar el Client ID guardado'),
                  ),
                ],
              ],
            )),
      ],
    );
  }

  Widget _bloqueDeSesion(ThemeData theme, bool configurada) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.link, size: 18, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            T('Enlazar tu cuenta', style: theme.textTheme.titleSmall),
          ],
        ),
        const SizedBox(height: 8),
        T(
          configurada
              ? 'Solo la primera vez pide enlazar dos veces.'
              : 'Para cuentas Spotify Free puedes entrar directamente sin Client ID.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _busy || !configurada ? null : _login,
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.login),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: T(_busy
                  ? 'Esperando al navegador…'
                  : 'Iniciar sesión con Spotify'),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _loginWeb,
            icon: const Icon(Icons.public, size: 18),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: T('Entrar con Spotify Free (sin Client ID)'),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          SelectableText(
            _error!,
            style:
                theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
          ),
        ],
        const SizedBox(height: 12),
        T(
          'Con Spotify Premium se usa reproducción oficial directa; con Spotify '
          'Free, NeoFy conserva tu biblioteca y reproduce tus pistas.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
