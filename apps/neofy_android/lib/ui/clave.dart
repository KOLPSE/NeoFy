import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:neofy_core/comprobar_client_id.dart';

import '../core/auth.dart';
import '../core/idioma.dart';
import 'app.dart';
import 'menu.dart' show confirmar;
import 'tema.dart';

/// `1a2b…9f0e`: basta para reconocerlo.
String resumenDeClave(String id) => id.length < 12 ? id : '${id.substring(0, 4)}…${id.substring(id.length - 4)}';

/// Los pasos para usar la app de Spotify de cada uno. Al terminar entra con ella
/// y, si el movil aun no tenia sesion, tambien en la de musica.
class PaginaClave extends StatefulWidget {
  const PaginaClave({super.key, this.comprobador = comprobarClientIdEnSpotify});
  final ComprobadorClientId comprobador;

  @override
  State<PaginaClave> createState() => _PaginaClaveState();
}

class _PaginaClaveState extends State<PaginaClave> {
  late final TextEditingController _campo;
  ResultadoClientId? _resultado;
  bool _comprobando = false;
  bool _esperando = false;
  String? _error;

  String get _texto => _campo.text.trim();
  bool get _puede =>
      esClientIdValido(_texto) &&
      !_esperando &&
      (_resultado == ResultadoClientId.reconocido || _resultado == ResultadoClientId.sinConexion);

  @override
  void initState() {
    super.initState();
    _campo = TextEditingController(text: ServiciosScope.de(context).auth.clave?.clientId ?? '');
    if (_texto.isNotEmpty) _comprobar();
  }

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  Future<void> _comprobar() async {
    final id = _texto;
    setState(() {
      _resultado = null;
      _error = null;
      _comprobando = esClientIdValido(id);
    });
    if (!_comprobando) return;
    final r = await widget.comprobador(id);
    if (!mounted || id != _texto) return;
    setState(() {
      _resultado = r;
      _comprobando = false;
    });
  }

  Future<void> _entrar() async {
    final s = ServiciosScope.de(context);
    final musica = !s.motor.conCuenta;
    setState(() {
      _esperando = true;
      _error = null;
    });
    try {
      final token = await s.auth.iniciarSesion(clientId: _texto, musica: musica);
      if (token != null) await s.motor.conectar(token: token);
      if (mounted) Navigator.of(context).pop();
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } catch (e) {
      if (mounted) setState(() => _error = '${tr('No se pudo autorizar')}: $e');
    } finally {
      if (mounted) setState(() => _esperando = false);
    }
  }

  Future<void> _olvidar() async {
    final s = ServiciosScope.de(context);
    if (!await confirmar(context, tr('¿Dejar de usar tu API key en este móvil?'), tr('Dejar de usarla'))) return;
    await s.auth.clave?.olvidar();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final c = Theme.of(context).colorScheme;
    final activa = s.auth.clave?.activa ?? false;
    final gris = TextStyle(height: 1.4, color: c.onSurfaceVariant);
    return PopScope(
      onPopInvokedWithResult: (_, _) => s.auth.cancelar(),
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Tu API key de Spotify'))),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              Text(
                tr('NeoFy pregunta directamente a Spotify con tu propia app, sin compartir el límite de peticiones. Si ya la usas en el PC, pega aquí el mismo Client ID.'),
                style: gris,
              ),
              const SizedBox(height: 24),
              _Paso(
                1,
                'Crea una app en el panel de Spotify',
                'Pulsa «Create app» y marca «Web API». El nombre y la descripción dan igual.',
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: () => s.motor.abrirUrl('https://developer.spotify.com/dashboard'),
                    child: Text(tr('Abrir el panel')),
                  ),
                ),
              ),
              const _Paso(
                2,
                'Añade este Redirect URI',
                'Pégalo tal cual, con 127.0.0.1: Spotify ya no acepta «localhost».',
                _Retorno(),
              ),
              _Paso(
                3,
                'Copia el Client ID',
                'Está en «Settings», arriba del todo. No copies el Client Secret.',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _campo,
                      enabled: !_esperando,
                      autocorrect: false,
                      enableSuggestions: false,
                      onChanged: (_) => _comprobar(),
                      decoration: InputDecoration(
                        labelText: 'Client ID',
                        border: const OutlineInputBorder(),
                        suffixIcon: TextButton(
                          onPressed: _esperando
                              ? null
                              : () async {
                                  final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
                                  if (t == null || t.isEmpty || !mounted) return;
                                  _campo.text = t;
                                  await _comprobar();
                                },
                          child: Text(tr('Pegar')),
                        ),
                      ),
                    ),
                    if (_estado(c) case (final texto, final color)?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(tr(texto), style: TextStyle(fontSize: 13, height: 1.35, color: color)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _puede ? _entrar : null,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
                child: Text(tr(_esperando ? 'Esperando al navegador…' : 'Guardar y entrar')),
              ),
              if (_esperando) ...[
                const SizedBox(height: 8),
                Text(
                  tr('Si Spotify muestra «Invalid redirect URI», revisa el paso 2 en tu app.'),
                  textAlign: TextAlign.center,
                  style: gris.copyWith(fontSize: 13),
                ),
                TextButton(onPressed: s.auth.cancelar, child: Text(tr('Cancelar'))),
              ],
              if (_error case final e?) ...[
                const SizedBox(height: 16),
                SelectableText(e, style: TextStyle(color: c.error, height: 1.35)),
              ],
              if (activa && !_esperando) ...[
                const SizedBox(height: 8),
                TextButton(onPressed: _olvidar, child: Text(tr('Dejar de usarla'))),
              ],
            ],
          ),
        ),
      ),
    );
  }

  (String, Color)? _estado(ColorScheme c) {
    if (_comprobando) return ('Comprobando con Spotify…', c.onSurfaceVariant);
    if (_texto.length >= 32 && !esClientIdValido(_texto)) {
      return (
        'Un Client ID son 32 caracteres, solo números y letras de la A a la F. Revisa que lo hayas copiado entero.',
        c.error,
      );
    }
    return switch (_resultado) {
      ResultadoClientId.reconocido => ('Spotify reconoce esta app.', c.primary),
      ResultadoClientId.desconocido => (
        'Spotify no conoce este Client ID. Cópialo de nuevo desde tu app.',
        c.error,
      ),
      ResultadoClientId.sinConexion => (
        'No se pudo comprobar ahora. Puedes continuar: se verificará al iniciar sesión.',
        c.onSurfaceVariant,
      ),
      null => null,
    };
  }
}

class _Paso extends StatelessWidget {
  const _Paso(this.numero, this.titulo, this.detalle, this.contenido);
  final int numero;
  final String titulo;
  final String detalle;
  final Widget contenido;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('$numero. ${tr(titulo)}', style: t.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(tr(detalle), style: TextStyle(fontSize: 14, height: 1.4, color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          contenido,
        ],
      ),
    );
  }
}

class _Retorno extends StatelessWidget {
  const _Retorno();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.only(left: 14),
      decoration: BoxDecoration(color: c.surfaceContainerHigh, borderRadius: BorderRadius.circular(kRadio)),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(SpotifyAuth.redirectPropio, style: TextStyle(fontSize: 13, color: c.onSurface)),
          ),
          TextButton(
            onPressed: () async {
              final mensajero = ScaffoldMessenger.of(context);
              await Clipboard.setData(const ClipboardData(text: SpotifyAuth.redirectPropio));
              mensajero.showSnackBar(SnackBar(content: Text(tr('Copiado'))));
            },
            child: Text(tr('Copiar')),
          ),
        ],
      ),
    );
  }
}
